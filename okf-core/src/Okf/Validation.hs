-- | OKF document validation profiles and errors.
module Okf.Validation
  ( ValidationError (..),
    ValidationProfile (..),
    validateDocument,
    optionalFamilyProblems,
    BundleValidationError (..),
    VersionGate (..),
    versionGate,
    gateDeclaresAtLeast,
    validateBundle,
    validateBundleLogs,
    validateLogs,
    LogStaleness (..),
    logStaleness,
    nearestEnclosingLogPath,
  )
where

import Data.Aeson.Key qualified as AesonKey
import Data.Aeson.KeyMap qualified as KeyMap
import Data.List qualified as List
import Data.Text qualified as Text
import Okf.Bundle
  ( BundleInventory,
    Concept,
    LogFile,
    bundleInventoryMember,
    conceptAttester,
    conceptComputation,
    conceptDocument,
    conceptExecutor,
    conceptIdOf,
    conceptResource,
    conceptSourcePath,
    logContent,
    logSourcePath,
  )
import Okf.ConceptId (ConceptId)
import Okf.Document
import Okf.Graph (danglingReferences, duplicateConceptIds)
import Okf.Index
  ( OkfVersion (..),
    VersionDeclaration (..),
    renderOkfVersion,
    supportedOkfVersion,
  )
import Okf.Log (Log (logDays), LogDay (logDate), LogValidationError, validateLog)
import Okf.Markdown (extractFootnoteLabels, footnoteLabelsUsed)
import Okf.Path (PathResolution (..), resolvePathReference)
import Okf.Prelude
import System.FilePath qualified as FilePath

-- | Validation modes supported by the initial OKF core library.
data ValidationProfile
  = PermissiveConformance
  | StrictAuthoring
  deriving stock (Generic, Eq, Show)

-- | A validation problem that can be rendered by callers.
data ValidationError
  = MissingRequiredField Text
  | FieldMustBeNonEmptyText Text
  | MissingRecommendedField Text
  | FieldMustBeListOfText Text
  | FamilyEntryMissing Text Int [Text]
  | -- | Neither the OKF v0.2 @generated@ family (§5.2) nor the legacy v0.1
    -- @timestamp@ it supersedes (§13.1) records when the content last changed.
    MissingGeneratedField
  | -- | @generated@ is present but carries no textual @by@ actor, which
    -- specification §5.2 marks REQUIRED within the mapping.
    GeneratedMustHaveActor
  | -- | A @sources@ entry omits the @resource@ that specification §5.1 marks
    -- REQUIRED within an entry. Carries the entry's zero-based index in the raw
    -- YAML list, which is the only way to name an entry that may have no @id@.
    SourceMissingResource Int
  | -- | Two @sources@ entries in one document share an @id@.
    DuplicateSourceId Text
  | -- | The body attributes a claim with a footnote label that names no
    -- @sources@ entry in the same document, so the attribution resolves to
    -- nothing. Specification §5.1 makes the label the join key into @sources@.
    FootnoteLabelNotInSources Text
  | -- | A @sources@ entry carries an @id@ that no footnote in the body cites.
    -- A lint rather than a defect: §5.1 says an @id@ SHOULD be present when the
    -- body cites the source, which implies an id exists in order to be cited,
    -- but never requires the citation.
    SourceIdNotCited Text
  | -- | A concept carries a superseded OKF v0.1 construct in a bundle whose
    -- root index declares OKF v0.2 or later. Carries the legacy field's name.
    -- Reading the legacy construct still works — see
    -- @docs\/adr\/7-okf-v0-1-legacy-fallback-policy.md@ — but a bundle that has
    -- said it targets v0.2 is describing an authoring mistake rather than
    -- exercising a compatibility path.
    LegacyFieldInDeclaredV2 Text
  | -- | A concept declaring @type: Attested Computation@ carries no @runtime@,
    -- which specification §10.2 marks REQUIRED for that type — it is "the single
    -- field that says how to run the computation, and so how the executor and
    -- attester interpret it and what @parameters@ mean", so without it a
    -- parameter has no binding semantics at all.
    --
    -- Strict-only. §11's conformance list has three items and none is a
    -- computation field, and §11 separately says a consumer "MUST NOT reject a
    -- bundle because of ... Unknown @type@ values". "REQUIRED for this type"
    -- binds the producer; it does not license a consumer to refuse. This is
    -- therefore an authoring lint, placed exactly where
    -- @docs\/adr\/7-okf-v0-1-legacy-fallback-policy.md@ places every other
    -- optional-family presence check.
    AttestedComputationMissingRuntime
  | -- | A concept declaring @type: Attested Computation@ offers no computation
    -- at all: no @computation@ path and no code block under @# Computation@.
    -- Specification §10.3 says the computation is provided in one of two ways,
    -- so a contract carrying neither promises a sanctioned computation and then
    -- does not carry one.
    --
    -- Strict-only, for the reason 'AttestedComputationMissingRuntime' gives.
    AttestedComputationHasNoComputation
  | -- | The concept offers both a @computation@ path and a body block.
    -- Specification §10.3 permits exactly one — "set @computation@ to a path
    -- (§6.2) and omit the body fence" — and two leaves a consumer with no way to
    -- know which one the producer sanctioned.
    --
    -- Strict-only, for the reason 'AttestedComputationMissingRuntime' gives.
    AttestedComputationHasBothComputations
  | -- | The @# Computation@ section holds more than one code block, where
    -- specification §10.3 says "a single fenced code block". Carries the count,
    -- so the diagnostic can say how many were found.
    --
    -- The section is bounded at the next heading of the same or a shallower
    -- level, so a code block under a later heading is not counted here; see
    -- 'Okf.Markdown.computationBlocks'.
    --
    -- Strict-only, for the reason 'AttestedComputationMissingRuntime' gives.
    AttestedComputationHasManyBlocks Int
  deriving stock (Generic, Eq, Show)

-- | A whole-bundle validation problem.
data BundleValidationError
  = -- | A per-document problem, tagged with which concept it came from.
    DocumentInvalid ConceptId ValidationError
  | -- | A source concept links to a target that is not present in the bundle.
    DanglingReference ConceptId ConceptId
  | -- | A path-valued frontmatter field (specification §6.2) names a bundle path
    -- that no file in the bundle matches. Carries the concept, the frontmatter
    -- field path as written (@resource@, or @executor.resource@), the resolved
    -- bundle-relative target, and — when the value was relative and the same text
    -- read as bundle-relative /would/ resolve — that alternative target.
    --
    -- The fourth field exists because specification §10.2's own worked example
    -- writes @executor.resource: references\/skills\/run-on-bq.md@ while §10.4
    -- puts computations under @computations\/@, so an author copying the
    -- specification writes a relative path that names
    -- @computations\/references\/...@ and is told about a path they did not
    -- write. §6.2 resolution is correct and unchanged; the diagnostic simply says
    -- what the author almost certainly meant. See
    -- @docs\/adr\/13-the-references-convention-and-non-markdown-files.md@.
    --
    -- Distinct from 'DanglingReference', which reports a Markdown link in a
    -- concept /body/ naming a missing /concept/. A frontmatter path may name a
    -- file that is not a concept at all — §6.3's @references\/attesters\/
    -- revenue.py@ — so it cannot be reported as a 'ConceptId' pair.
    --
    -- Like 'DanglingReference' this is an authoring-time lint that goes beyond
    -- conformance: §11 says a consumer MUST NOT reject a bundle over a broken
    -- cross-link, because §6.1 permits a link to knowledge not yet written.
    DanglingFrontmatterPath ConceptId Text FilePath (Maybe FilePath)
  | -- | The same concept ID was assembled more than once.
    DuplicateConceptId ConceptId
  | -- | A reserved log file does not match the required log structure.
    LogInvalid FilePath LogValidationError
  | -- | The bundle root's @index.md@ carries an @okf_version@ whose value is
    -- not of the form @\<major\>.\<minor\>@ (specification §12).
    BundleVersionUnparseable Text
  | -- | The bundle declares a version with a major okf does not know. Per §12
    -- the bundle is still read, best effort, with no version-specific checks.
    BundleVersionNotUnderstood Text
  deriving stock (Generic, Eq, Show)

-- | What a bundle's declared version implies for validation.
--
-- This is the one place in okf that answers that question. Every OKF v0.1
-- compatibility tolerance is applied unconditionally where it is read — that is
-- the policy of @docs\/adr\/7-okf-v0-1-legacy-fallback-policy.md@ — and a
-- family that wants to know whether the bundle has opted into a later version's
-- rules asks 'gateDeclaresAtLeast' here rather than testing the declaration
-- itself. Scattering version tests is what this type exists to prevent.
data VersionGate = VersionGate
  { gateDeclaration :: !VersionDeclaration,
    -- | The version okf reads the bundle as, after §12's best-effort rules.
    -- 'Nothing' means no version-specific rule applies.
    gateEffective :: !(Maybe OkfVersion),
    -- | The declared version okf could not make sense of, if any.
    gateNotUnderstood :: !(Maybe Text)
  }
  deriving stock (Generic, Eq, Show)

-- | Apply specification §12's rules for reading a declared version.
--
-- §12 defines a minor bump as backward-compatible additions and a major bump as
-- possibly breaking, and asks consumers that do not understand a declared
-- version to "attempt best-effort consumption rather than refusing the bundle".
-- Three cases follow:
--
-- * A version okf understands is read as itself.
--
-- * A known major with a higher minor — @0.3@ today — is read as the highest
--   version okf understands within that major. The additions okf has never
--   heard of are, by §12's definition of a minor bump, additions it can ignore.
--
-- * An unknown major — @1.0@ — is read with no version-specific rules at all,
--   and reported once under 'StrictAuthoring'. §12 permits a major bump to
--   rename required fields and change reserved filenames, so okf genuinely
--   cannot know which of its rules still hold.
--
-- An absent or unparseable declaration also applies no version-specific rules.
-- An undeclared bundle is precisely the case the unconditional v0.1 fallbacks
-- exist to serve, and it is the shape of almost every bundle in existence.
versionGate :: VersionDeclaration -> VersionGate
versionGate declaration =
  case declaration of
    VersionDeclared version
      | okfVersionMajor version == okfVersionMajor supportedOkfVersion ->
          understood (Just (min version supportedOkfVersion))
      | otherwise ->
          VersionGate
            { gateDeclaration = declaration,
              gateEffective = Nothing,
              gateNotUnderstood = Just (renderOkfVersion version)
            }
    VersionUndeclared -> understood Nothing
    VersionUnparseable _ -> understood Nothing
  where
    understood effective =
      VersionGate
        { gateDeclaration = declaration,
          gateEffective = effective,
          gateNotUnderstood = Nothing
        }

-- | Whether the bundle has declared itself to target at least the given
-- version. This is how a check asks "may I hold this bundle to my rules?"; a
-- future v0.3 family asks the same question with a different argument.
gateDeclaresAtLeast :: OkfVersion -> VersionGate -> Bool
gateDeclaresAtLeast minimumVersion VersionGate {gateEffective} =
  maybe False (>= minimumVersion) gateEffective

-- | A concept whose generated date appears newer than its nearest covering log.
data LogStaleness = LogStaleness
  { staleConcept :: !ConceptId,
    staleConceptDate :: !Text,
    staleLogPath :: !(Maybe FilePath),
    staleLogDate :: !(Maybe Text)
  }
  deriving stock (Generic, Eq, Show)

-- | Validate a whole bundle: per-document checks under the given profile, plus
-- referential integrity (no links to missing concepts) and uniqueness of
-- concept IDs. An empty list means the bundle is valid under the profile.
--
-- The 'VersionDeclaration' is what the bundle root's @index.md@ says about the
-- version it targets, read with 'Okf.Index.readBundleVersion'. Pass
-- 'VersionUndeclared' for a bundle whose declaration is unknown or irrelevant:
-- that is the reading almost every bundle gets, and it applies no
-- version-specific rules. Everything the declaration implies is decided by
-- 'versionGate'.
--
-- The 'BundleInventory' is every file the bundle holds, read with
-- 'Okf.Bundle.walkBundleInventory'. It is what lets a path-valued frontmatter
-- field be resolved against a target that is not a concept — a @references\/@
-- script, a CSV — without giving validation a filesystem handle. A caller with
-- no directory to walk passes 'Okf.Bundle.bundleInventoryOfConcepts', which
-- reports the concepts' own paths and nothing else.
validateBundle :: ValidationProfile -> VersionDeclaration -> BundleInventory -> [Concept] -> [BundleValidationError]
validateBundle profile declaration inventory concepts =
  perDocument <> dangling <> frontmatterPaths <> duplicates <> versionErrors
  where
    gate = versionGate declaration
    frontmatterPaths = case profile of
      PermissiveConformance -> []
      StrictAuthoring -> danglingFrontmatterPaths inventory concepts
    perDocument =
      [ DocumentInvalid (conceptIdOf concept) err
      | concept <- concepts,
        err <-
          validateDocument profile (conceptDocument concept)
            <> legacyFieldsUnderDeclaredVersion profile gate (conceptDocument concept)
      ]
    dangling = uncurry DanglingReference <$> danglingReferences concepts
    duplicates = DuplicateConceptId <$> duplicateConceptIds concepts
    versionErrors = case profile of
      PermissiveConformance -> []
      StrictAuthoring ->
        [BundleVersionUnparseable rawVersion | VersionUnparseable rawVersion <- [declaration]]
          <> [BundleVersionNotUnderstood version | Just version <- [gateNotUnderstood gate]]

-- | Strict-mode check that a path-valued frontmatter field names a file the
-- bundle actually holds (specification §6.2).
--
-- Strict-mode only, and deliberately not gated on the bundle declaring
-- @okf_version: "0.2"@. Every other version-sensitive check asks
-- 'gateDeclaresAtLeast' rather than testing the declaration, and this one is the
-- exception worth naming: neither @resource@ nor the §6.2 path grammar is a v0.2
-- addition, so a dangling @resource@ is just as wrong in an undeclared bundle,
-- which is the shape of almost every bundle in existence.
--
-- Only 'DanglingInBundle' is reported. The three other unresolved outcomes are
-- passed over on purpose, and it is not an oversight:
--
-- * 'UnresolvableEscape' and 'UnresolvableMalformed' would fire on correct
--   documents. §4.1 defines @resource@ as "a URI that uniquely identifies the
--   underlying asset", and a producer writing a bare @analytics.tables.orders@
--   is writing a legitimate §4.1 value that carries no scheme and so classifies
--   as a bundle path. Only the dangling case is safe to report, because it means
--   the value looks exactly like a bundle path and there is simply no such file.
--
-- * 'ResolvedExternal' is resolved: okf has no network access and never fetches.
danglingFrontmatterPaths :: BundleInventory -> [Concept] -> [BundleValidationError]
danglingFrontmatterPaths inventory concepts =
  [ DanglingFrontmatterPath
      (conceptIdOf concept)
      fieldName
      target
      (bundleRelativeAlternative existsInBundle (conceptIdOf concept) rawValue target)
  | concept <- concepts,
    (fieldName, rawValue) <- pathValuedFields concept,
    DanglingInBundle target <-
      [resolvePathReference existsInBundle (conceptIdOf concept) rawValue]
  ]
  where
    existsInBundle = flip bundleInventoryMember inventory

-- | For a relative value that resolved to nothing, the bundle-relative target
-- the same text /would/ have named had it been written with a leading @\/@ —
-- when that target is a file the bundle actually holds.
--
-- Specification §10.2's worked example writes
-- @executor.resource: references\/skills\/run-on-bq.md@ and §10.4 puts
-- computations under @computations\/@, so a bundle assembled from the
-- specification's own text names @computations\/references\/skills\/run-on-bq.md@
-- and is told about a path nobody wrote. §6.2 defines exactly three forms and
-- resolution is unchanged; this only lets the diagnostic name the spelling that
-- works.
--
-- Silent in three cases, each on purpose. A value already written with a leading
-- @\/@ was read from the bundle root already, so there is no alternative reading
-- to offer. A concept at the bundle root resolves both readings to the same path,
-- so the hint would suggest exactly what was just rejected. And a root-anchored
-- reading that also names nothing is no more use to the author than the original.
bundleRelativeAlternative :: (FilePath -> Bool) -> ConceptId -> Text -> FilePath -> Maybe FilePath
bundleRelativeAlternative exists sourceConcept rawValue target
  | "/" `Text.isPrefixOf` Text.strip rawValue = Nothing
  | otherwise = case resolvePathReference exists sourceConcept ("/" <> Text.strip rawValue) of
      ResolvedInBundle alternative | alternative /= target -> Just alternative
      _ -> Nothing

-- | The path-valued frontmatter fields okf resolves without being asked, paired
-- with the field name a diagnostic names so the author knows which line to fix.
--
-- Specification §6.2 names five path-valued fields. Two of them are absent here
-- for different reasons, and both are decisions rather than gaps.
--
-- @sources[].resource@ is excluded because §5.1 sanctions a value that is not a
-- path: an entry's resource names "either a concrete artifact a consumer can
-- follow ... or a population or scope descriptor it cannot", and
-- 'Okf.Document.sourceResource' says in as many words never to treat it as one.
-- @examples\/ddd-ordering@ carries such a descriptor today, and a check
-- reporting every unresolvable bundle path would report that correct bundle as
-- broken. A team whose corpus does use followable paths there opts in by writing
-- a profile: @path@ on a @NestedFieldRule@ reaches @sources.resource@ already.
--
-- @computation@, @executor.resource@, and @attester.resource@ are here, and
-- unlike @sources[].resource@ nothing in §10 sanctions a non-path value for
-- them: §10.2 defines @computation@ as "a path (§6.2) to a file holding the
-- computation" and both @resource@ members as naming code or run instructions "a
-- runner ... follows", which a scope descriptor is not. Their whole purpose is
-- to be followed, and §6.3 puts the files they name inside the bundle under
-- @references\/@, so a value naming nothing is exactly the authoring mistake
-- this check exists to catch. A target that is not Markdown — §6.3's own
-- @references\/attesters\/revenue.py@ — resolves like any other, because the
-- 'BundleInventory' records every file rather than only the concepts.
--
-- The nested field names are written with a dot, as @executor.resource@, so the
-- diagnostic names the line an author must fix rather than the mapping holding
-- it.
pathValuedFields :: Concept -> [(Text, Text)]
pathValuedFields concept =
  [("resource", value) | Just value <- [conceptResource concept]]
    <> [("computation", value) | Just value <- [conceptComputation concept]]
    <> [("executor.resource", value) | Just executor <- [conceptExecutor concept], Just value <- [executorResource executor]]
    <> [("attester.resource", value) | Just attester <- [conceptAttester concept], Just value <- [attesterResource attester]]

-- | Strict-mode check that a bundle which has declared OKF v0.2 carries no
-- superseded v0.1 construct.
--
-- okf reads a v0.1 @timestamp@ whenever @generated@ is absent, always and
-- silently; @docs\/adr\/7-okf-v0-1-legacy-fallback-policy.md@ fixes that as the
-- policy and this check does not change it. What it adds is the other half of
-- the answer that ADR left open. A bundle that has explicitly said
-- @okf_version: "0.2"@ and still carries @timestamp@ is not exercising a
-- compatibility path; it is describing a document nobody finished migrating,
-- and only the declaration makes that distinction possible.
--
-- Strict-mode only, and silent for an undeclared bundle.
legacyFieldsUnderDeclaredVersion :: ValidationProfile -> VersionGate -> OKFDocument -> [ValidationError]
legacyFieldsUnderDeclaredVersion PermissiveConformance _ _ = []
legacyFieldsUnderDeclaredVersion StrictAuthoring gate OKFDocument {frontmatter}
  | not (gateDeclaresAtLeast (OkfVersion {okfVersionMajor = 0, okfVersionMinor = 2}) gate) = []
  | isJust (frontmatterLookup "timestamp" frontmatter),
    isNothing (frontmatterLookup "generated" frontmatter) =
      [LegacyFieldInDeclaredV2 "timestamp"]
  | otherwise = []

-- | Validate all parsed @log.md@ files discovered in a bundle.
validateBundleLogs :: [LogFile] -> [BundleValidationError]
validateBundleLogs = validateLogs

-- | Validate all parsed @log.md@ files discovered in a bundle.
validateLogs :: [LogFile] -> [BundleValidationError]
validateLogs logFiles =
  [ LogInvalid (logSourcePath logFile) err
  | logFile <- logFiles,
    err <- validateLog (logContent logFile)
  ]

-- | Find concepts whose generated date is newer than their nearest enclosing log.
logStaleness :: [Concept] -> [LogFile] -> [LogStaleness]
logStaleness concepts logs =
  [ staleness
  | concept <- concepts,
    Just conceptDate <- [conceptGeneratedDate concept],
    let nearest = nearestEnclosingLog (conceptSourcePath concept) logs,
    Just staleness <- [staleIfNeeded concept conceptDate nearest]
  ]

-- | Validate a parsed document under the requested profile.
validateDocument :: ValidationProfile -> OKFDocument -> [ValidationError]
validateDocument profile document =
  requireNonEmptyText MissingRequiredField "type" document
    <> case profile of
      PermissiveConformance -> []
      StrictAuthoring ->
        foldMap (requireNonEmptyText MissingRecommendedField `flip` document) ["title", "description"]
          <> optionalListOfText "tags" document
          <> requireGenerated document
          <> checkSources document
          <> checkFootnoteAttribution document
          <> requireComputationRuntime document
          <> requireOneComputation document

-- | Strict-mode check on the OKF v0.2 attested computation contract
-- (specification §10.2).
--
-- Fires only on a concept whose @type@ is exactly
-- 'Okf.Document.attestedComputationType', and reports only the one field §10.2
-- marks REQUIRED. Everything else the contract can get wrong — a @parameters@
-- entry with no @type@, an @executor@ with no @resource@, an @attester@ naming a
-- file nobody wrote — is a house convention a profile already expresses, with
-- @objectFields@ reaching inside @executor@ and a @TypeRule@ scoping it to this
-- type. Adding those here would be inventing a taxonomy the specification
-- declines to fix, which is the mistake
-- @docs\/plans\/47-enforce-the-profile-declared-okfversion-and-ship-a-v0-2-reference-profile.md@
-- made and withdrew.
--
-- A whitespace-only @runtime@ counts as absent: it names no runtime, and §10.2's
-- whole point is that the value is what gives @parameters@ their meaning.
requireComputationRuntime :: OKFDocument -> [ValidationError]
requireComputationRuntime OKFDocument {frontmatter}
  | frontmatterLookup "type" frontmatter /= Just (String attestedComputationType) = []
  | maybe True (Text.null . Text.strip) (readRuntime frontmatter) =
      [AttestedComputationMissingRuntime]
  | otherwise = []

-- | Strict-mode check on specification §10.3's exactly-one rule.
--
-- §10.3 provides the computation "in one of two ways" — inline, as a code block
-- in the body under @# Computation@, or by file, by setting @computation@ to a
-- path and omitting the body block. Neither and both are equally wrong, and so
-- is one @# Computation@ section holding two blocks.
--
-- Fires only on a concept whose @type@ is exactly
-- 'Okf.Document.attestedComputationType', like every other check on this
-- contract. Strict-only for the reason
-- @docs\/adr\/7-okf-v0-1-legacy-fallback-policy.md@ gives: §11's conformance
-- list does not reach a computation field, and §11 separately forbids rejecting
-- a bundle over an unknown @type@ value, so "the format requires this" binds the
-- producer rather than licensing a consumer to refuse.
--
-- At most one diagnostic per document, ambiguity first. A document with a
-- @computation@ key and two body blocks has one thing to fix, not two, and the
-- ambiguity is the more serious half.
requireOneComputation :: OKFDocument -> [ValidationError]
requireOneComputation document@OKFDocument {frontmatter}
  | frontmatterLookup "type" frontmatter /= Just (String attestedComputationType) = []
  | not (null files) && not (null inlines) = [AttestedComputationHasBothComputations]
  | length inlines > 1 = [AttestedComputationHasManyBlocks (length inlines)]
  | null files && null inlines = [AttestedComputationHasNoComputation]
  | otherwise = []
  where
    (files, inlines) = List.partition isFile (readComputationSources document)
    isFile = \case
      ComputationFile _ -> True
      ComputationInline _ -> False

-- | Strict-mode checks on the OKF v0.2 @sources@ family (specification §5.1).
--
-- Both diagnostics fire only when @sources@ is present, and only under
-- 'StrictAuthoring': §11 forbids rejecting a bundle for a missing optional
-- family, and @sources@ is optional.
--
-- Note this inspects the __raw YAML list__ rather than 'readSources' output.
-- 'readSources' has already dropped entries without a @resource@, so the parsed
-- list cannot report them, and an index into it would not match the index a
-- person sees in the file.
--
-- No check resolves a @resource@ or reports it as dangling. §5.1 permits a
-- resource to name "a population or scope descriptor" a consumer cannot follow,
-- such as @all queries in BigQuery project X@.
checkSources :: OKFDocument -> [ValidationError]
checkSources OKFDocument {frontmatter} =
  [ SourceMissingResource entryIndex
  | (entryIndex, Object entry) <- zip [0 ..] (listFieldValues "sources" frontmatter),
    isNothing (nonEmptyEntryText "resource" entry)
  ]
    <> map DuplicateSourceId duplicateIds
  where
    ids = [entryId | Object entry <- listFieldValues "sources" frontmatter, Just entryId <- [nonEmptyEntryText "id" entry]]
    duplicateIds = [entryId | entryId <- List.nub ids, length (filter (== entryId) ids) > 1]

-- | Report ignored optional family members without making a bundle
-- nonconformant.
optionalFamilyProblems :: OKFDocument -> [ValidationError]
optionalFamilyProblems document@OKFDocument {frontmatter} =
  optionalListOfText "tags" document
    <> [GeneratedMustHaveActor | isJust (optionalFieldValue "generated" frontmatter), isNothing (readGenerated frontmatter)]
    <> requiredMembers "verified" ["by", "at"] document
    <> requiredMembers "parameters" ["name", "type"] document
    <> requiredMembers "sources" ["resource"] document

requiredMembers :: Text -> [Text] -> OKFDocument -> [ValidationError]
requiredMembers family required OKFDocument {frontmatter} =
  [ FamilyEntryMissing family entryIndex missing
  | (entryIndex, entry) <- zip [0 ..] (listFieldValues family frontmatter),
    let missing = case entry of
          Object members -> filter (isNothing . flip nonEmptyEntryText members) required
          _ -> required,
    not (null missing)
  ]

nonEmptyEntryText :: Text -> KeyMap.KeyMap Value -> Maybe Text
nonEmptyEntryText key members =
  case KeyMap.lookup (AesonKey.fromText key) members of
    Just (String value) | not (Text.null (Text.strip value)) -> Just value
    _ -> Nothing

-- | Strict-mode checks joining the body's footnote labels to @sources@ entry
-- ids (specification §5.1's per-claim attribution).
--
-- §5.1: "The footnote label is the join key into @sources@; consumers resolve
-- attribution through the matching entry, not by parsing the footnote prose."
-- Labels are keyed rather than positional because agents rewrite these documents
-- constantly and a positional index misattributes silently the moment the list
-- is reordered. The join is therefore worth checking in both directions, at two
-- different severities.
--
-- Each direction is gated on the other side having opted into per-claim
-- attribution, and the two gates are the same rule seen from opposite ends.
--
-- Labels are checked only when the document has a @sources@ key. Markdown
-- footnotes are legal prose used for ordinary purposes, and a document that has
-- not opted into structured provenance is making no attribution claim;
-- reporting every footnote in such a body would make the check hostile.
--
-- Ids are checked only when the body cites at least one footnote label. §5.1
-- asks for an @id@ "when the body cites the source", so an id in a body that
-- cites nothing is simply not being used for per-claim attribution — the same
-- reason an entry with no @id@ at all is never reported. Without this gate every
-- @sources@ document that uses no footnotes, which is the common shape, would
-- emit one lint per entry.
--
-- The join is document-local, matching §5.1. Ids are not required to be unique
-- across a bundle, so a label naming an id in some other document means nothing.
-- Within one document 'DuplicateSourceId' already guarantees "the matching
-- entry" is well defined.
--
-- Both diagnostics are strict-mode only, per §11's rule that a consumer must not
-- reject a bundle over optional frontmatter.
checkFootnoteAttribution :: OKFDocument -> [ValidationError]
checkFootnoteAttribution OKFDocument {frontmatter, body} =
  case optionalFieldValue "sources" frontmatter of
    Nothing -> []
    Just _ ->
      let entryIds = sourceIds
          labels = footnoteLabelsUsed (extractFootnoteLabels body)
       in [FootnoteLabelNotInSources label | label <- labels, label `notElem` entryIds]
            <> [ SourceIdNotCited entryId
               | not (null labels),
                 entryId <- entryIds,
                 entryId `notElem` labels
               ]
  where
    -- Read ids from the raw YAML list rather than 'readSources', for the same
    -- reason 'checkSources' does: 'readSources' drops entries with no
    -- @resource@, and an id the author wrote should still join even when the
    -- entry holding it is separately malformed.
    sourceIds =
      List.nub
        [ Text.strip rawId
        | Object entry <- listFieldValues "sources" frontmatter,
          Just rawId <- [nonEmptyEntryText "id" entry]
        ]

-- | Strict-mode check for the OKF v0.2 @generated@ family (specification §5.2).
--
-- A document satisfies "when was this last changed" with either @generated@
-- carrying a @by@ actor or, falling back per §13.1, a non-empty legacy v0.1
-- @timestamp@. Reading the legacy key is deliberately silent: a warning on
-- every v0.1 document would make the tool unusable against existing bundles.
-- See @docs\/adr\/7-okf-v0-1-legacy-fallback-policy.md@.
--
-- Both diagnostics are strict-mode only. Specification §11 forbids rejecting a
-- bundle for a missing optional frontmatter field, and @generated@ is optional.
requireGenerated :: OKFDocument -> [ValidationError]
requireGenerated document@OKFDocument {frontmatter} =
  case optionalFieldValue "generated" frontmatter of
    Nothing
      | hasLegacyTimestamp -> []
      | otherwise -> [MissingGeneratedField]
    Just _
      | isJust (readGenerated frontmatter) -> []
      | otherwise -> [GeneratedMustHaveActor]
  where
    hasLegacyTimestamp =
      null (requireNonEmptyText MissingRecommendedField "timestamp" document)

requireNonEmptyText :: (Text -> ValidationError) -> Text -> OKFDocument -> [ValidationError]
requireNonEmptyText missing key OKFDocument {frontmatter} =
  case frontmatterLookup key frontmatter of
    Nothing -> [missing key]
    Just (String value)
      | Text.null (Text.strip value) -> [FieldMustBeNonEmptyText key]
      | otherwise -> []
    Just _ -> [FieldMustBeNonEmptyText key]

optionalListOfText :: Text -> OKFDocument -> [ValidationError]
optionalListOfText key OKFDocument {frontmatter} =
  [FieldMustBeListOfText key | any (not . isString) (listFieldValues key frontmatter)]
  where
    isString (String _) = True
    isString _ = False

-- | The @YYYY-MM-DD@ date a concept's content last changed, read from the OKF
-- v0.2 @generated.at@ (specification §5.2) in preference to the legacy v0.1
-- @timestamp@ it supersedes (§13.1). When both are present @generated.at@ wins.
--
-- An ISO 8601 datetime carries the date in its first ten characters, so
-- anything shorter is not a usable date and yields 'Nothing'.
conceptGeneratedDate :: Concept -> Maybe Text
conceptGeneratedDate concept =
  datePrefix (generatedAt =<< readGenerated conceptFrontmatter)
    <|> datePrefix (legacyTimestamp conceptFrontmatter)
  where
    conceptFrontmatter = frontmatter (conceptDocument concept)
    legacyTimestamp frontmatterValue =
      case frontmatterLookup "timestamp" frontmatterValue of
        Just (String timestamp) -> Just timestamp
        _ -> Nothing
    datePrefix = \case
      Just value | Text.length value >= 10 -> Just (Text.take 10 value)
      _ -> Nothing

staleIfNeeded :: Concept -> Text -> Maybe LogFile -> Maybe LogStaleness
staleIfNeeded concept conceptDate nearest =
  case nearest of
    Nothing ->
      Just
        LogStaleness
          { staleConcept = conceptIdOf concept,
            staleConceptDate = conceptDate,
            staleLogPath = Nothing,
            staleLogDate = Nothing
          }
    Just logFile ->
      let newest = newestLogDate (logContent logFile)
       in if maybe True (conceptDate >) newest
            then
              Just
                LogStaleness
                  { staleConcept = conceptIdOf concept,
                    staleConceptDate = conceptDate,
                    staleLogPath = Just (logSourcePath logFile),
                    staleLogDate = newest
                  }
            else Nothing

newestLogDate :: Log -> Maybe Text
newestLogDate logFile =
  case logDate <$> logDays logFile of
    [] -> Nothing
    dates -> Just (maximum dates)

nearestEnclosingLog :: FilePath -> [LogFile] -> Maybe LogFile
nearestEnclosingLog conceptPath logs =
  case nearestEnclosingLogPath conceptPath (logSourcePath <$> logs) of
    Nothing -> Nothing
    Just path -> List.find ((== path) . logSourcePath) logs

-- | Pick the closest @log.md@ path whose directory contains the concept path.
nearestEnclosingLogPath :: FilePath -> [FilePath] -> Maybe FilePath
nearestEnclosingLogPath conceptPath logPaths =
  case candidates of
    [] -> Nothing
    _ -> Just (snd (List.maximumBy compareDepth candidates))
  where
    conceptDirectory = pathSegments (FilePath.takeDirectory conceptPath)
    candidates =
      [ (scope, logPath)
      | logPath <- logPaths,
        let scope = pathSegments (FilePath.takeDirectory logPath),
        scope `List.isPrefixOf` conceptDirectory
      ]
    compareDepth left right = compare (length (fst left)) (length (fst right))

pathSegments :: FilePath -> [FilePath]
pathSegments path =
  case FilePath.splitDirectories (FilePath.normalise path) of
    ["."] -> []
    segments -> filter (`notElem` [".", ""]) segments
