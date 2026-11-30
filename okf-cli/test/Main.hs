module Main (main) where

import Baikai.Interactive (CodexApprovalPolicy (..), CodexSandboxMode (..), InteractiveSafety (..), interactiveLaunchRequest)
import Baikai.Kit.Config (KitScope (..))
import Baikai.Kit.Install (InstallOptions (..), OverwritePolicy (..), defaultInstallOptions)
import Baikai.Kit.Manifest qualified as Manifest
import Baikai.Kit.Visibility (KitVisibility (..))
import Baikai.Provider.Claude.Interactive (claudeInteractiveCommand, defaultClaudeInteractiveConfig)
import Baikai.Provider.OpenAI.Interactive (codexInteractiveCommand, defaultCodexInteractiveConfig)
import Control.Concurrent (forkIO, newEmptyMVar, putMVar, takeMVar, threadDelay)
import Control.Exception (AsyncException (UserInterrupt), bracket, finally, throwTo, try)
import Control.Lens ((&), (.~), (^.))
import Control.Monad (forM, unless)
import Data.Aeson (Value (..), toJSON)
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Bifunctor (first)
import Data.ByteString qualified as Bytes
import Data.Char (isControl)
import Data.Foldable (toList, traverse_)
import Data.Generics.Labels ()
import Data.List qualified as List
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text.Encoding
import Data.Text.IO qualified as Text.IO
import Data.Time.Calendar (fromGregorian)
import Data.Time.Clock (UTCTime (..))
import GHC.IO.Handle (hDuplicate, hDuplicateTo)
import Okf.Bundle (Concept, bundleInventoryOfConcepts, conceptAttester, conceptExecutor, conceptFromDocument, conceptIdOf, conceptParameters, conceptRuntime, conceptType, walkBundle, walkBundleInventory)
import Okf.Cli
import Okf.Cli.Agent.Config (AgentCommandName (..), AgentConfigSource (..), AgentField (..), AgentOverrides (..), ResolvedAgent (..), ResolvedField (..), agentSourceLabel, noAgentOverrides, parseOkfEffort, parseOkfProvider, renderAgentResolution, resolveAgent)
import Okf.Cli.Agent.Context qualified as Context
import Okf.Cli.Aliases (AliasCommand (..), expandAlias, isAliasCandidate, renderAliases, validateAliases)
import Okf.Cli.Assist (AssistInspection (..), AssistOptions (..), buildAgentCommand, buildSessionAgentCommand)
import Okf.Cli.BundleDiscovery (BundleDiscovery (..), bundleSearchRootsEnvVar, discoverAvailableBundles)
import Okf.Cli.CommandMetadata qualified as Metadata
import Okf.Cli.Config (AgentFieldSettings (..), AgentSettings (..), ConfigSource (..), KitSettings (..), OkfConfig (..), OkfEffort (..), OkfProvider (..), ProfileSettings (..), agentSharedDefaults, defaultOkfConfig, exampleConfigText, findConfigSource, loadAgentScopes, loadAliasesForExpansion, loadOkfConfig, okfConfigEnvVar, projectConfigPath, renderConfig)
import Okf.Cli.Fzf (Candidate (..), FzfConfig (..), FzfOpts (..), optsToArgs, parseSelectionIndex, renderCandidateLines, runFzf, shellQuote, withAnsi, withHeight, withNoSort, withPrompt)
import Okf.Cli.Fzf.Selector (ConceptOrder (..), conceptCandidates, conceptPreviewCommand, orderConcepts, parseBundleSearchRoots, profileCandidates, profilePreviewCommand)
import Okf.Cli.Help (HelpTopic (..), helpTopics, renderTopic)
import Okf.Cli.Kit (KitCommand (..), OutputFormat (..))
import Okf.Cli.Kit.Selector (kitCandidates)
import Okf.Cli.ProfileDiscovery (ProfileDiscovery (..), discoverAvailableProfiles, parseProfileSearchRoots, profileSearchRootsEnvVar)
import Okf.ConceptId (ConceptId, parseConceptId, renderConceptId)
import Okf.Document (Attester (..), Executor (..), Parameter (..), parseDocument)
import Okf.Index (OkfVersion (..), VersionDeclaration (..), parseOkfVersion, readBundleVersion, renderBundleIndexes)
import Okf.Profile (Cardinality (..), CompiledProfile, FieldCondition (..), FieldFormat (..), FieldPath (..), FieldPathSegment (..), FieldRule (..), FrontmatterRules (..), HandleReferenceRule (..), NestedFieldRule (..), NestedRules (..), PathReferenceRule (..), ProfileSpec (..), ProfileViolation (..), TypeRule (..), compileProfile, compiledProfileSpec, loadProfileFile, validateProfile, validateProfileVersion)
import Okf.Profile.Registry (ProfileSource (..), ProfileSourceLoadError (..), RegistryEntry (..), RegistryLoadError (..), RegistryRef (..), SourcedProfile (..), defaultRegistryReference)
import Okf.Profile.Sweep qualified as Sweep
import Okf.Query (ConceptFilter (..), ConceptPredicate (..), FieldSelector (..), SortDirection (..), SortKey (..), WhereCondition (..), filterConcepts, filterConceptsWhere, parseSortKey, parseWhereCondition, sortConcepts)
import Okf.Validation (ValidationProfile (..), validateBundle)
import Options.Applicative
import System.Directory (Permissions (..), canonicalizePath, copyFile, createDirectoryIfMissing, createFileLink, doesDirectoryExist, doesFileExist, getCurrentDirectory, getPermissions, getTemporaryDirectory, listDirectory, makeAbsolute, removeDirectoryRecursive, removeFile, setModificationTime, setPermissions, withCurrentDirectory)
import System.Environment (getArgs, getExecutablePath, lookupEnv, setEnv, unsetEnv, withArgs)
import System.Exit (ExitCode (..), exitFailure)
import System.FilePath (normalise, takeDirectory, takeFileName, (</>))
import System.IO (Handle, IOMode (..), hClose, hFlush, stderr, stdout, withFile)
import System.IO.Temp (createTempDirectory, withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import System.Timeout (timeout)

main :: IO ()
main = do
  arguments <- getArgs
  if "--select-1" `elem` arguments then fzfFixture arguments else runTests

fzfFixture :: [String] -> IO ()
fzfFixture arguments = do
  _ <- Text.IO.getContents
  case promptPath arguments of
    Just path -> writeFile path "ready"
    Nothing -> pure ()
  threadDelay 30000000
  where
    promptPath ("--prompt" : path : _) = Just path
    promptPath (_ : rest) = promptPath rest
    promptPath [] = Nothing

runTests :: IO ()
runTests = do
  nestedClosureCli <- testNestedClosureCli
  profileSweepCli <- testProfileSweepCli
  productDiscoveryCli <- testProductDiscoveryCli
  fzfCancellation <- testFzfCancellation
  bundleDiscoveryListing <- testBundleDiscoveryListing
  profileDiscoveryListing <- testProfileDiscoveryListing
  profilePickerExitCodes <- testProfilePickerExitCodes
  effectiveProfileSources <- testEffectiveProfileSources
  mixedBundle <- testMixedBundleValidation
  trustAndLifecycle <- testTrustAndLifecycle
  computationLocator <- testComputationLocator
  logAddWrites <- testLogAddWritesFile
  logAddPreserves <- testLogAddPreservesHistory
  logAddPreview <- testLogAddPreview
  aliasStartup <- testAliasStartup
  aliasConfiguration <- testAliasConfiguration
  configDefaults <- testConfigDefaults
  configProjectPrecedence <- testConfigProjectPrecedence
  configEnvPrecedence <- testConfigEnvPrecedence
  configLegacyWithoutProfiles <- testConfigLegacyWithoutProfiles
  configLegacyWithoutAgent <- testConfigLegacyWithoutAgent
  configLegacyProfilesWithAgent <- testConfigLegacyProfilesWithAgent
  configNormalizesRegistryList <- testConfigNormalizesRegistryList
  profileFlagSources <- testProfileFlagSources
  profileFlagPrecedence <- testProfileFlagSourcesBeatEnvironmentSources
  profileEnvironmentSources <- testProfileEnvironmentSources
  profileConfigOrigin <- testProfileConfigOrigin
  agentScopesLoadsBothFiles <- testAgentScopesLoadsBothFiles
  configInvalidDhall <- testConfigInvalidDhall
  assistCommandBuilder <- testAssistCommandBuilder
  assistModelOverride <- testAssistModelOverride
  assistCodexCommandBuilder <- testAssistCodexCommandBuilder
  assistKitVisibility <- testAssistKitVisibility
  generatedWhitespace <- testGeneratedWhitespace
  profileBootstrap <- testProfileBootstrap
  profileDocumentWrites <- testProfileDocumentWritesBundle
  profileDocumentDeclaresVersion <- testProfileDocumentDeclaresOkfVersion
  profileDocMatchesExample <- testProfileDocumentationMatchesCommittedExample
  profileDocConformsToMeta <- testProfileDocumentationConformsToMetaProfile
  referenceProfileCompiles <- testReferenceProfileCompiles
  shippedProfileRequiresVersion <- testShippedProfileRequiresBundleVersion
  referenceProfileAcceptsExample <- testReferenceProfileAcceptsDddOrdering
  exampleAttestedComputation <- testExampleAttestedComputationValidates
  computationsReportsFixtures <- testComputationsReportsFixtureBundle
  computationsReportsExample <- testComputationsReportsExampleBundle
  conceptsReportsFixtures <- testConceptsReportsFixtureBundle
  conceptsShowsFilteredColumns <- testConceptsShowsFilteredColumns
  conceptsReportJson <- testConceptReportJson
  conceptsWhereConditions <- testConceptsWhereConditions
  conceptsWhereJson <- testConceptsWhereJson
  conceptsPredicateDiagnostics <- testConceptsPredicateDiagnostics
  conceptsSortsRows <- testConceptsSortsRows
  conceptsSortsJson <- testConceptsSortsJson
  conceptsSortKeyDiagnostics <- testConceptsSortKeyDiagnostics
  conceptsReportsExample <- testConceptsReportsExampleBundle
  conceptsKeepsStatusDefaultOut <- testConceptsDoesNotApplyStatusDefault
  profileDocStrictWithTimestamp <- testProfileDocumentationStrictWithTimestamp
  conceptMenuOrdering <- testConceptMenuOrdering
  nonAsciiDiagnostics <- testNonAsciiValuesSurviveDiagnostics
  let results =
        [ mixedBundle,
          trustAndLifecycle,
          computationLocator,
          nestedClosureCli,
          profileSweepCli,
          productDiscoveryCli,
          fzfCancellation,
          testHelpWrapping,
          parseBundlesMatches ["bundles"] (BundlesOptions False),
          parseBundlesMatches ["bundles", "--json"] (BundlesOptions True),
          parseProfilesMatches ["profiles"] (ProfilesOptions False),
          parseProfilesMatches ["profiles", "--json"] (ProfilesOptions True),
          observedIdPrefixes sampleHandleConcepts == ["ADR", "RFC"],
          bundleListJson [("a", []), ("b", ["ADR", "RFC"])]
            == Aeson.toJSON
              [ Aeson.object ["path" Aeson..= ("a" :: FilePath)],
                Aeson.object
                  [ "path" Aeson..= ("b" :: FilePath),
                    "idPrefixes" Aeson..= (["ADR", "RFC"] :: [Text.Text])
                  ]
              ],
          parseCommandMatches
            ["validate"]
            (Validate (ValidateOptions Nothing False Nothing False False False)),
          parseCommandMatches
            ["index"]
            (Index (IndexOptions Nothing False Nothing)),
          parseCommandMatches
            ["log"]
            (Log (LogOptions Nothing False Nothing LogPreview)),
          parseCommandMatches
            ["log", "add", "-m", "Root update"]
            ( Log
                ( LogOptions
                    Nothing
                    False
                    Nothing
                    (LogAdd (LogAddOptions Nothing "Update" "Root update" Nothing False))
                )
            ),
          parseCommandMatches
            ["log", "add", "b", "-m", "Root update"]
            ( Log
                ( LogOptions
                    (Just "b")
                    False
                    Nothing
                    (LogAdd (LogAddOptions Nothing "Update" "Root update" Nothing False))
                )
            ),
          parseCommandMatches
            ["graph"]
            (GraphCommand (GraphOptions Nothing False)),
          parseCommandMatches
            ["trust"]
            (Trust (TrustOptions Nothing)),
          parseCommandMatches
            ["sources"]
            (Sources (SourcesOptions Nothing)),
          parseCommandMatches
            ["computations"]
            (Computations (ComputationsOptions Nothing)),
          parseCommandMatches
            ["concepts"]
            (Concepts (ConceptsOptions Nothing [] [] [] [] [] [] Nothing False False)),
          parseIdMatches
            ["id", "next", "ADR", "--profile", "p.dhall"]
            (IdOptions Nothing "p.dhall" (IdNext "ADR")),
          parseIdMatches
            ["id", "list", "--profile", "p.dhall"]
            (IdOptions Nothing "p.dhall" IdList),
          parseFails ["id", "next", "b", "ADR", "EXTRA", "--profile", "p.dhall"],
          parseSucceeds ["validate", "bundle"],
          parseSucceeds ["validate", "bundle", "--strict"],
          parseSucceeds ["validate", "bundle", "--profile", "p.dhall"],
          parseSucceeds ["validate", "bundle", "--pick-profile"],
          parseSucceeds ["validate", "bundle", "--profile", "p.dhall", "--profile-enforce"],
          parseSucceeds ["validate", "bundle", "--log-enforce"],
          parseValidateMatches
            ["validate", "b", "--profile", "p.dhall", "--profile-enforce"]
            ValidateOptions
              { bundlePath = Just "b",
                strictMode = False,
                profilePath = Just "p.dhall",
                pickProfile = False,
                profileEnforce = True,
                logEnforce = False
              },
          parseValidateMatches
            ["validate", "b"]
            ValidateOptions
              { bundlePath = Just "b",
                strictMode = False,
                profilePath = Nothing,
                pickProfile = False,
                profileEnforce = False,
                logEnforce = False
              },
          parseValidateMatches
            ["validate", "b", "--log-enforce"]
            ValidateOptions
              { bundlePath = Just "b",
                strictMode = False,
                profilePath = Nothing,
                pickProfile = False,
                profileEnforce = False,
                logEnforce = True
              },
          parseValidateMatches
            ["validate", "b", "--pick-profile"]
            ValidateOptions
              { bundlePath = Just "b",
                strictMode = False,
                profilePath = Nothing,
                pickProfile = True,
                profileEnforce = False,
                logEnforce = False
              },
          parseSucceeds ["index", "bundle", "--write"],
          parseSucceeds ["log", "bundle"],
          parseSucceeds ["log", "bundle", "--check-stale"],
          parseLogMatches
            ["log", "b", "--check-stale", "--since", "HEAD~1"]
            LogOptions
              { bundlePath = Just "b",
                checkStale = True,
                sinceRef = Just "HEAD~1",
                logSub = LogPreview
              },
          parseLogMatches
            ["log", "add", "b", "tables/users", "--kind", "Update", "-m", "Refreshed schema", "--date", "2026-06-23"]
            LogOptions
              { bundlePath = Just "b",
                checkStale = False,
                sinceRef = Nothing,
                logSub =
                  LogAdd
                    LogAddOptions
                      { conceptId = Just "tables/users",
                        kind = "Update",
                        message = "Refreshed schema",
                        date = Just "2026-06-23",
                        preview = False
                      }
              },
          parseSucceeds ["graph", "bundle", "--json"],
          parseShowMatches
            ["show", "bundle", "tables/orders"]
            ShowOptions
              { bundlePath = Just "bundle",
                conceptIdText = Just "tables/orders",
                profilePath = Nothing,
                computationOnly = False,
                conceptOrder = ByModifiedTime
              },
          parseShowMatches
            ["show", "b", "ADR-2", "--profile", "p.dhall"]
            ShowOptions
              { bundlePath = Just "b",
                conceptIdText = Just "ADR-2",
                profilePath = Just "p.dhall",
                computationOnly = False,
                conceptOrder = ByModifiedTime
              },
          parseShowMatches
            ["show"]
            ShowOptions
              { bundlePath = Nothing,
                conceptIdText = Nothing,
                profilePath = Nothing,
                computationOnly = False,
                conceptOrder = ByModifiedTime
              },
          parseShowMatches
            ["show", "bundle"]
            ShowOptions
              { bundlePath = Just "bundle",
                conceptIdText = Nothing,
                profilePath = Nothing,
                computationOnly = False,
                conceptOrder = ByModifiedTime
              },
          parseShowMatches
            ["show", "--profile", "p.dhall"]
            ShowOptions
              { bundlePath = Nothing,
                conceptIdText = Nothing,
                profilePath = Just "p.dhall",
                computationOnly = False,
                conceptOrder = ByModifiedTime
              },
          -- §10.3's two forms are both reachable through one flag, so a caller
          -- does not have to know which one the producer chose.
          parseShowMatches
            ["show", "bundle", "computations/revenue", "--computation"]
            ShowOptions
              { bundlePath = Just "bundle",
                conceptIdText = Just "computations/revenue",
                profilePath = Nothing,
                computationOnly = True,
                conceptOrder = ByModifiedTime
              },
          -- --sort takes the menu back to the order walkBundle returns, and a
          -- misspelled order fails the parse rather than falling back to the
          -- default, which would be invisible.
          parseShowMatches
            ["show", "bundle", "--sort", "id"]
            ShowOptions
              { bundlePath = Just "bundle",
                conceptIdText = Nothing,
                profilePath = Nothing,
                computationOnly = False,
                conceptOrder = ByConceptId
              },
          parseShowMatches
            ["show", "--sort", "modified"]
            ShowOptions
              { bundlePath = Nothing,
                conceptIdText = Nothing,
                profilePath = Nothing,
                computationOnly = False,
                conceptOrder = ByModifiedTime
              },
          parseFails ["show", "bundle", "--sort", "mtime"],
          parseIdMatches
            ["id", "next", "b", "ADR", "--profile", "p.dhall"]
            IdOptions
              { bundlePath = Just "b",
                profilePath = "p.dhall",
                idSub = IdNext "ADR"
              },
          parseIdMatches
            ["id", "list", "b", "--profile", "p.dhall"]
            IdOptions
              { bundlePath = Just "b",
                profilePath = "p.dhall",
                idSub = IdList
              },
          parseFails ["id", "next", "b", "ADR"],
          parseSucceeds ["completions", "bash"],
          parseSucceeds ["completions", "zsh"],
          parseSucceeds ["completions", "fish"],
          parseSucceeds ["config"],
          parseSucceeds ["config", "show"],
          parseSucceeds ["config", "path"],
          parseSucceeds ["config", "init"],
          parseSucceeds ["config", "init", "--global"],
          parseSucceeds ["kit"],
          parseSucceeds ["kit", "list"],
          parseSucceeds ["kit", "install", "demo-skill"],
          parseSucceeds ["kit", "install", "demo-skill", "--project"],
          parseSucceeds ["kit", "update"],
          parseSucceeds ["kit", "update", "demo-skill"],
          parseSucceeds ["kit", "update", "demo-skill", "--force"],
          parseSucceeds ["kit", "uninstall", "demo-skill"],
          parseSucceeds ["kit", "uninstall", "demo-skill", "--project"],
          parseSucceeds ["kit", "status"],
          parseSucceeds ["agent", "assist"],
          parseSucceeds ["assist"],
          parseSucceeds ["agent", "context", "--json"],
          parseFails ["agent", "assist", "--debug", "--print-command"],
          testContextRendering,
          List.sort builtinCommands == List.sort [Metadata.commandPath guide | guide <- Metadata.commandGuides, not (Text.any (== ' ') (Metadata.commandPath guide))],
          parseSucceeds ["assist", "Summarize this bundle"],
          parseSucceeds ["assist", "--print-command", "Summarize this bundle"],
          parseSucceeds ["assist", "--model", "claude-opus-4-5", "Summarize this bundle"],
          parseFails ["completions", "elvish"],
          parseSucceeds ["help"],
          parseSucceeds ["help", "okf"],
          parseSucceeds ["help", "format"],
          parseSucceeds ["help", "bundles"],
          parseSucceeds ["help", "concepts"],
          parseSucceeds ["help", "where"],
          any ((== "okf") . topicName) helpTopics,
          any ((== "bundles") . topicName) helpTopics,
          any ((== "concepts") . topicName) helpTopics,
          any ((== "where") . topicName) helpTopics,
          all (not . Text.null . topicContent) helpTopics,
          optsToArgs (withPrompt "bundle> " <> withHeight "40%" <> withNoSort)
            == ["--prompt", "bundle> ", "--height", "40%", "--no-sort"],
          optsToArgs mempty == [],
          fzfPrompt (withPrompt "first" <> withPrompt "second") == Just "second",
          fzfNoSort (withNoSort <> mempty) && fzfAnsi (mempty <> withAnsi),
          renderCandidateLines [Candidate "alpha" (), Candidate "beta" ()]
            == ["0\talpha", "1\tbeta"],
          renderCandidateLines [Candidate "two\nlines" ()] == ["0\ttwolines"],
          parseSelectionIndex "2\ttables/orders\tTable\n" == Just 2,
          parseSelectionIndex "" == Nothing,
          parseSelectionIndex "not-a-number\tx" == Nothing,
          shellQuote "plain" == "'plain'",
          shellQuote "it's" == "'it'\\''s'",
          parseBundleSearchRoots "/a:/b" == ["/a", "/b"],
          parseBundleSearchRoots "" == [],
          parseBundleSearchRoots " /a : : /b " == ["/a", "/b"],
          parseProfileSearchRoots " /a : : /b " == ["/a", "/b"],
          conceptPreviewCommand "/usr/local/bin/okf" "my bundle"
            == "'/usr/local/bin/okf' show 'my bundle' {2}",
          conceptPreviewCommand "/opt/o'kf/okf" "b"
            == "'/opt/o'\\''kf/okf' show 'b' {2}",
          profilePreviewCommand "/usr/local/bin/okf"
            == "'/usr/local/bin/okf' profile show --no-local --registry {2}",
          map candidateDisplay (profileCandidates [("p.dhall", samplePostgresqlProfile)])
            == ["p.dhall\tshinzui-postgresql\t0.1"],
          sampleConceptDisplays
            == ["tables/orders\tTable\tOrders", "x            \t     \t"],
          parseSucceeds ["profile"],
          parseSucceeds ["profile", "init", "--bundle", "d"],
          parseSucceeds ["profile", "init", "postgresql", "--bundle", "d", "--write"],
          parseSucceeds ["profile", "init", "--registry", "./r", "x", "--bundle", "d", "--date", "2026-09-19"],
          parseFails ["profile", "init"],
          parseSucceeds ["profile", "list"],
          parseSucceeds ["profile", "list", "--json"],
          parseSucceeds ["profile", "list", "--registry", "./r.dhall"],
          parseSucceeds ["profile", "show"],
          parseSucceeds ["profile", "show", "postgresql"],
          parseProfileMatches ["profile"] (ProfileList (ProfileListOptions [] False False False)),
          parseProfileMatches
            ["profile", "list", "--registry", "r", "--json"]
            (ProfileList (ProfileListOptions ["r"] False True False)),
          parseProfileMatches
            ["profile", "list", "--registry", "a", "--registry", "b"]
            (ProfileList (ProfileListOptions ["a", "b"] False False False)),
          parseProfileMatches
            ["profile", "list", "--no-local"]
            (ProfileList (ProfileListOptions [] True False False)),
          parseProfileMatches
            ["profile", "list", "--wide"]
            (ProfileList (ProfileListOptions [] False False True)),
          parseProfileMatches
            ["profile", "sources", "--registry", "r", "--no-local", "--json", "--check-latest"]
            (ProfileSources (ProfileSourcesOptions ["r"] True True True)),
          parseProfileMatches
            ["profile", "show", "x", "--registry", "r", "--json"]
            (ProfileShow (ProfileShowOptions ["r"] (Just "x") False True)),
          parseProfileMatches
            ["profile", "show"]
            (ProfileShow (ProfileShowOptions [] Nothing False False)),
          parseProfileMatches
            ["profile", "show", "x", "--no-local"]
            (ProfileShow (ProfileShowOptions [] (Just "x") True False)),
          parseSucceeds ["profile", "document"],
          parseSucceeds ["profile", "document", "acme"],
          parseSucceeds ["profile", "document", "--profile", "p.dhall"],
          parseSucceeds ["profile", "document", "--no-local", "acme"],
          parseSucceeds ["profile", "document", "--out", "docs/p", "--write"],
          parseSucceeds
            ["profile", "document", "--registry", "./r.dhall", "acme", "--out", "d", "--write", "--timestamp", "2026-07-31T00:00:00Z"],
          parseSucceeds
            ["profile", "document", "--registry", "a", "--registry", "b", "acme"],
          parseProfileMatches
            ["profile", "document", "--registry", "./r.dhall", "acme", "--out", "d", "--write", "--timestamp", "2026-07-31T00:00:00Z"]
            ( ProfileDocument
                ProfileDocumentOptions
                  { registryRefs = ["./r.dhall"],
                    export = Just "acme",
                    profilePath = Nothing,
                    noLocal = False,
                    outputPath = Just "d",
                    write = True,
                    timestamp = Just "2026-07-31T00:00:00Z",
                    generatedBy = Nothing,
                    generatedAt = Nothing,
                    okfVersion = Nothing
                  }
            ),
          -- The three provenance and version flags reach the options record.
          parseProfileMatches
            [ "profile",
              "document",
              "--profile",
              "p.dhall",
              "--out",
              "d",
              "--write",
              "--generated-by",
              "okf/0.5.0.0",
              "--generated-at",
              "2026-08-01T00:00:00Z",
              "--okf-version",
              "0.2"
            ]
            ( ProfileDocument
                ProfileDocumentOptions
                  { registryRefs = [],
                    export = Nothing,
                    profilePath = Just "p.dhall",
                    noLocal = False,
                    outputPath = Just "d",
                    write = True,
                    timestamp = Nothing,
                    generatedBy = Just "okf/0.5.0.0",
                    generatedAt = Just "2026-08-01T00:00:00Z",
                    okfVersion = Just "0.2"
                  }
            ),
          parseProfileMatches
            ["profile", "document"]
            ( ProfileDocument
                ProfileDocumentOptions
                  { registryRefs = [],
                    export = Nothing,
                    profilePath = Nothing,
                    noLocal = False,
                    outputPath = Nothing,
                    write = False,
                    timestamp = Nothing,
                    generatedBy = Nothing,
                    generatedAt = Nothing,
                    okfVersion = Nothing
                  }
            ),
          parseProfileMatches
            ["profile", "document", "--profile", "p.dhall"]
            ( ProfileDocument
                ProfileDocumentOptions
                  { registryRefs = [],
                    export = Nothing,
                    profilePath = Just "p.dhall",
                    noLocal = False,
                    outputPath = Nothing,
                    write = False,
                    timestamp = Nothing,
                    generatedBy = Nothing,
                    generatedAt = Nothing,
                    okfVersion = Nothing
                  }
            ),
          parseSucceeds ["trust", "bundle"],
          parseSucceeds ["sources", "bundle"],
          parseSucceeds ["computations", "bundle"],
          parseSucceeds ["computations"],
          parseSucceeds ["concepts", "bundle"],
          parseSucceeds ["concepts"],
          parseConceptsMatches
            ["concepts", "b"]
            ConceptsOptions
              { bundlePath = Just "b",
                conceptTypes = [],
                fieldFilters = [],
                presentFields = [],
                absentFields = [],
                showFields = [],
                sortKeys = [],
                profilePath = Nothing,
                json = False,
                current = False
              },
          parseConceptsMatches
            ["concepts", "b", "--json"]
            ConceptsOptions
              { bundlePath = Just "b",
                conceptTypes = [],
                fieldFilters = [],
                presentFields = [],
                absentFields = [],
                showFields = [],
                sortKeys = [],
                profilePath = Nothing,
                json = True,
                current = False
              },
          parseConceptsMatches
            ["concepts", "b", "--type", "Policy", "--where", "status=accepted", "--show", "requestId"]
            ConceptsOptions
              { bundlePath = Just "b",
                conceptTypes = ["Policy"],
                fieldFilters = [LegacyWhere (FieldEquals (TopLevelField "status") "accepted")],
                presentFields = [],
                absentFields = [],
                showFields = ["requestId"],
                sortKeys = [],
                profilePath = Nothing,
                json = False,
                current = False
              },
          parseConceptsMatches
            ["concepts", "b", "--has", "completedAt", "--missing", "reviews.outcome"]
            ConceptsOptions
              { bundlePath = Just "b",
                conceptTypes = [],
                fieldFilters = [],
                presentFields = [TopLevelField "completedAt"],
                absentFields = [NestedField "reviews" "outcome"],
                showFields = [],
                sortKeys = [],
                profilePath = Nothing,
                json = False,
                current = False
              },
          -- A filter is rejected before the bundle is walked: no '=' at all, and
          -- a key nesting deeper than one level.
          parseFails ["concepts", "b", "--where", "status"],
          parseFails ["concepts", "b", "--where", "a.b.c=x"],
          -- Inclusion, exclusion, and grouped expressions, each kept in flag
          -- order beside a legacy equality.
          parseConceptsMatches
            [ "concepts",
              "b",
              "--where",
              "status=accepted",
              "--where",
              "status!=completed",
              "--where",
              "status in [\"accepted\",\"proposed\"]",
              "--where",
              "status not in [\"completed\",\"rejected\"]",
              "--where",
              "(missing(status) or not (tags=\"archived\"))"
            ]
            ConceptsOptions
              { bundlePath = Just "b",
                conceptTypes = [],
                fieldFilters =
                  [ LegacyWhere (FieldEquals (TopLevelField "status") "accepted"),
                    PredicateWhere (PredicateNotEquals (TopLevelField "status") "completed"),
                    PredicateWhere (PredicateIn (TopLevelField "status") ("accepted" :| ["proposed"])),
                    PredicateWhere (PredicateNotIn (TopLevelField "status") ("completed" :| ["rejected"])),
                    PredicateWhere
                      ( PredicateOr
                          (PredicateAtom (FieldAbsent (TopLevelField "status")))
                          (PredicateNot (PredicateAtom (FieldEquals (TopLevelField "tags") "archived")))
                      )
                  ],
                presentFields = [],
                absentFields = [],
                showFields = [],
                sortKeys = [],
                profilePath = Nothing,
                json = False,
                current = False
              },
          -- Malformed extended input is rejected rather than read as equality.
          parseFails ["concepts", "b", "--where", "status in []"],
          parseFails ["concepts", "b", "--where", "status in [\"a\""],
          parseFails ["concepts", "b", "--where", "status not in accepted"],
          parseFails ["concepts", "b", "--where", "(status=\"accepted\" and)"],
          parseFails ["concepts", "b", "--where", "(status=accepted)"],
          parseFails ["concepts", "b", "--where", "(a=\"1\") or (b=\"2\")"],
          parseFails ["concepts", "b", "--has", "a.b.c"],
          -- Sort keys keep flag order and their own direction; anything but
          -- asc or desc after a colon is rejected rather than read as a key.
          parseConceptsMatches
            ["concepts", "b", "--sort", "priority:desc", "--sort", "requestId", "--sort", "title:asc"]
            ConceptsOptions
              { bundlePath = Just "b",
                conceptTypes = [],
                fieldFilters = [],
                presentFields = [],
                absentFields = [],
                showFields = [],
                sortKeys =
                  [ SortKey (TopLevelField "priority") Descending,
                    SortKey (TopLevelField "requestId") Ascending,
                    SortKey (TopLevelField "title") Ascending
                  ],
                profilePath = Nothing,
                json = False,
                current = False
              },
          parseSucceeds ["concepts", "b", "--sort", "reviews.outcome:desc"],
          parseFails ["concepts", "b", "--sort", "status:up"],
          parseFails ["concepts", "b", "--sort", "a.b.c"],
          parseFails ["concepts", "b", "--sort", ":desc"],
          renderRegistryTable CompactTable sampleRegistryEntries == sampleRegistryTable,
          renderRegistryTable WideTable sampleRegistryEntries == sampleRegistryWideTable,
          testRegistryTableCapsEveryTextField,
          testRegistryEnvironmentJson,
          testRegistryListJsonShape,
          testDescriptorSourceJsonShape,
          testProfileSourceResolutionRendering,
          testProfileSourcesJsonShape,
          testProfileReleaseTagParsing,
          testProfileDescriptorJsonShape,
          testAmbiguousSourcedProfile,
          renderProfileDetail "nested.decisions" sampleDecisionsProfile == sampleProfileDetail,
          renderProfileDetail "" samplePostgresqlProfile == sampleUndocumentedProfileDetail,
          renderProfileDetail "" sampleNestedProfile == sampleNestedProfileDetail,
          parseShowsInfo ["--version"],
          parseFails ["hello"],
          logAddWrites,
          logAddPreserves,
          logAddPreview,
          bundleDiscoveryListing,
          profileDiscoveryListing,
          profilePickerExitCodes,
          effectiveProfileSources,
          generatedWhitespace,
          profileBootstrap,
          profileDocumentWrites,
          profileDocumentDeclaresVersion,
          profileDocMatchesExample,
          profileDocConformsToMeta,
          referenceProfileCompiles,
          shippedProfileRequiresVersion,
          referenceProfileAcceptsExample,
          exampleAttestedComputation,
          computationsReportsFixtures,
          computationsReportsExample,
          conceptsReportsFixtures,
          conceptsShowsFilteredColumns,
          conceptsWhereConditions,
          conceptsWhereJson,
          conceptsPredicateDiagnostics,
          conceptsSortsRows,
          conceptsSortsJson,
          conceptsSortKeyDiagnostics,
          conceptsReportJson,
          conceptsReportsExample,
          conceptsKeepsStatusDefaultOut,
          profileDocStrictWithTimestamp,
          conceptMenuOrdering,
          nonAsciiDiagnostics,
          testNestedReferenceDiagnosticRendering,
          parseCommandMatches ["alias"] (Alias AliasList),
          parseCommandMatches ["alias", "list"] (Alias AliasList),
          parseFails ["alias", "unknown"],
          testBuiltinHelp,
          any (\topic -> topicName topic == "aliases" && "toMap" `Text.isInfixOf` topicContent topic) helpTopics,
          testAliasExpansion,
          aliasStartup,
          testAliasValidationAndRendering,
          aliasConfiguration,
          configDefaults,
          configProjectPrecedence,
          configEnvPrecedence,
          configLegacyWithoutProfiles,
          configLegacyWithoutAgent,
          configLegacyProfilesWithAgent,
          configNormalizesRegistryList,
          profileFlagSources,
          profileFlagPrecedence,
          profileEnvironmentSources,
          profileConfigOrigin,
          agentScopesLoadsBothFiles,
          configInvalidDhall,
          assistCommandBuilder,
          assistModelOverride,
          assistCodexCommandBuilder,
          assistKitVisibility,
          testKitCandidates,
          parseCommandMatches ["kit", "install"] (Kit (KitInstall Nothing UserScope defaultInstallOptions)),
          parseCommandMatches ["kit"] (Kit (KitList HumanOutput)),
          parseCommandMatches ["kit", "list", "--json"] (Kit (KitList JsonOutput)),
          parseCommandMatches ["kit", "status", "--json"] (Kit (KitStatus JsonOutput)),
          parseCommandMatches ["kit", "update", "author", "--force", "--json"] (Kit (KitUpdate (Just "author") OverwriteLocalEdits JsonOutput)),
          parseCommandMatches ["kit", "install", "author"] (Kit (KitInstall (Just "author") UserScope defaultInstallOptions)),
          parseCommandMatches ["kit", "install", "author", "--project", "--shared"] (Kit (KitInstall (Just "author") ProjectScope (InstallOptions (Just SharedVisibility) False))),
          parseCommandMatches ["kit", "install", "author", "--tool-only", "--accept-shared-codex"] (Kit (KitInstall (Just "author") UserScope (InstallOptions (Just ToolOnlyVisibility) True))),
          parseCommandMatches ["kit", "uninstall", "author", "--project"] (Kit (KitUninstall "author" ProjectScope)),
          testAssistEffortReachesEachVendor,
          testAssistUnconfiguredRendersNoFlags,
          testInteractivePolicyRefusals,
          testAgentFlagBeatsEverything,
          testAgentEnvBeatsBothScopes,
          testAgentCommandKeyBeatsDefaultKeyInScope,
          testAgentLocalDefaultBeatsGlobalCommandKey,
          testAgentGlobalCommandKeyBeatsGlobalDefaultKey,
          testAgentBuiltinDefaults,
          testAgentBlankValueFallsThrough,
          testAgentEffortParseError,
          testAgentEffortParsesEveryLevel,
          testAgentProviderParsing,
          testAgentResolutionFormatter
        ]
  unless (and results) exitFailure

-- | Two concepts whose ID and type widths differ, so the column padding in
-- 'conceptCandidates' is actually exercised: the ID column pads to the width of
-- @tables/orders@ and the type column to the width of @Table@. The second
-- concept has a null @type@ and no @title@, which project to empty text.
sampleConceptDisplays :: [Text.Text]
sampleConceptDisplays = map candidateDisplay (conceptCandidates [longConcept, shortConcept])
  where
    longConcept = buildConcept "tables/orders" "---\ntype: Table\ntitle: Orders\n---\n\n# Orders\n"
    shortConcept = buildConcept "x" "---\ntype:\n---\n\n# x\n"

-- | Multiple fields and concepts can contribute handle families. Invalid
-- spellings and duplicate valid values do not affect the result.
sampleHandleConcepts :: [Concept]
sampleHandleConcepts =
  [ buildConcept "decisions/one" "---\ntype: Decision\ndocId: ADR-2\nalias: RFC-9\nlegacy: ADR-007\n---\n\n# One\n",
    buildConcept "decisions/two" "---\ntype: Decision\ndocId: ADR-1\n---\n\n# Two\n"
  ]

-- | An in-memory concept from its identifier and document source, for tests
-- that need a concept without a bundle on disk to walk.
buildConcept :: Text.Text -> Text.Text -> Concept
buildConcept idText source =
  case (parseConceptId idText, parseDocument source) of
    (Right conceptId, Right document) -> conceptFromDocument conceptId document
    _ -> error ("sample concept did not parse: " <> Text.unpack idText)

parseSucceeds :: [String] -> Bool
parseSucceeds args =
  case execParserPure defaultPrefs parserInfo args of
    Success _ -> True
    _ -> False

parseCommandMatches :: [String] -> Command -> Bool
parseCommandMatches args expected =
  case execParserPure defaultPrefs parserInfo args of
    Success (Options actual) -> actual == expected
    _ -> False

parseBundlesMatches :: [String] -> BundlesOptions -> Bool
parseBundlesMatches args expected =
  case execParserPure defaultPrefs parserInfo args of
    Success (Options (Bundles opts)) -> opts == expected
    _ -> False

parseProfilesMatches :: [String] -> ProfilesOptions -> Bool
parseProfilesMatches args expected =
  case execParserPure defaultPrefs parserInfo args of
    Success (Options (Profiles opts)) -> opts == expected
    _ -> False

-- | Parse a @validate@ invocation and check it yields exactly the expected
-- 'ValidateOptions' (so the new @--profile@/@--profile-enforce@ flags map to the
-- right fields).
parseValidateMatches :: [String] -> ValidateOptions -> Bool
parseValidateMatches args expected =
  case execParserPure defaultPrefs parserInfo args of
    Success (Options (Validate opts)) -> opts == expected
    _ -> False

-- | Every profile diagnostic that quotes the offending frontmatter value must
-- quote it as the author wrote it. Six 'ProfileViolation' constructors carry a
-- raw 'Value' and print it; all six once turned Aeson's UTF-8 output into 'Text'
-- with a @Data.ByteString.Lazy.Char8@ unpack, which is a Latin-1 decode, so
-- @東京@ was reported as @æ±äº¬@ while the allowed values on the very same line
-- rendered correctly.
--
-- The check is on the rendered line rather than on the helper behind it, so a
-- future constructor that reintroduces the unpack is caught rather than only a
-- helper nobody calls. The exact-line assertion on 'ValueNotInVocabulary' pins
-- the wording and the placement of the value as well as its encoding.
--
-- 'samplePostgresqlProfile' is used for no reason beyond needing a
-- 'CompiledProfile' to pass: none of these six constructors consults it.
testNonAsciiValuesSurviveDiagnostics :: IO Bool
testNonAsciiValuesSurviveDiagnostics =
  case (compileProfile samplePostgresqlProfile, parseConceptId "places/tokyo") of
    (Left definitionErrors, _) ->
      reportFailure ("the sample profile does not compile: " <> show definitionErrors)
    (_, Left err) ->
      reportFailure ("places/tokyo is not a concept id: " <> show err)
    (Right compiled, Right cid) ->
      case nonAsciiDiagnosticLines compiled cid of
        [] -> reportFailure "no diagnostics were rendered at all"
        rendered@(vocabularyLine : _) -> do
          let mangled = filter (not . ("東京" `Text.isInfixOf`)) rendered
              vocabularyMatches = vocabularyLine == expectedVocabularyLine
          unless (null mangled) $ do
            putStrLn "profile diagnostics mangled a non-ASCII value:"
            traverse_ (Text.IO.putStrLn . ("  " <>)) mangled
          unless vocabularyMatches $
            putStrLn
              ( "the vocabulary diagnostic did not render as expected:\n  wanted: "
                  <> Text.unpack expectedVocabularyLine
                  <> "\n  got:    "
                  <> Text.unpack vocabularyLine
              )
          pure (null mangled && vocabularyMatches)
  where
    reportFailure message = putStrLn message >> pure False

-- | One rendered line per 'ProfileViolation' constructor that echoes a raw
-- frontmatter value, all carrying the same Japanese value. The vocabulary case
-- comes first because 'testNonAsciiValuesSurviveDiagnostics' also asserts it
-- whole.
nonAsciiDiagnosticLines :: CompiledProfile -> ConceptId -> [Text.Text]
nonAsciiDiagnosticLines compiled cid =
  [ render (ValueNotInVocabulary cid prefecture ["東京都", "京都府"] japanese),
    render (CardinalityMismatch cid prefecture List japanese),
    render (ValueFormatMismatch cid prefecture Uri japanese),
    render (TextOperandMismatch cid prefecture japanese),
    render (MalformedDocumentReference cid prefecture japanese),
    render (MalformedPathReference cid prefecture japanese),
    render (NestedElementNotRecord cid nestedElement (toJSON ["東京" :: Text.Text]))
  ]
  where
    render = renderProfileViolation compiled []
    japanese = String "東京"
    prefecture = FieldPath (FieldName "prefecture" :| [])
    nestedElement = FieldPath (FieldName "reviews" :| [ArrayIndex 0])

-- | The whole vocabulary diagnostic, exactly. Both halves of this line carry the
-- same characters, which is the point: before the fix the allowed values on the
-- left rendered correctly and the found value on the right did not.
expectedVocabularyLine :: Text.Text
expectedVocabularyLine =
  "places/tokyo: frontmatter value at prefecture must be one of [東京都, 京都府], found: \"東京\""

testNestedReferenceDiagnosticRendering :: Bool
testNestedReferenceDiagnosticRendering =
  case (compileProfile samplePostgresqlProfile, parseConceptId "requests/duplicate") of
    (Right compiled, Right cid) ->
      let referencePath = FieldPath (FieldName "dependencies" :| [ArrayIndex 0, FieldName "ref"])
          uniquePath = FieldPath (FieldName "acceptanceCriteria" :| [FieldName "id"])
          render = renderProfileViolation compiled []
       in [ render (LocalDocumentReferenceNotAllowed cid referencePath "IR-1"),
            render
              ( ExternalReferencePatternMismatch
                  cid
                  referencePath
                  "mori://namespace/project/okf/decisions/concepts/IR-1"
                  "mori://[^/]+/[^/]+/okf/improvement-requests/concepts/IR-[1-9][0-9]*"
              ),
            render (DuplicateNestedFieldValue cid uniquePath (String "AC-1") (0 :| [2]))
          ]
            == [ "requests/duplicate: local document reference at dependencies[0].ref is not allowed: IR-1",
                 "requests/duplicate: external reference at dependencies[0].ref does not match whole-value pattern mori://[^/]+/[^/]+/okf/improvement-requests/concepts/IR-[1-9][0-9]*: mori://namespace/project/okf/decisions/concepts/IR-1",
                 "requests/duplicate: duplicate value \"AC-1\" for acceptanceCriteria.id at element indices [0, 2]"
               ]
    _ -> False

-- | One root-level entry and one nested entry from differently sized source
-- labels, so every positional padder in 'renderRegistryTable' is exercised.
sampleRegistryEntries :: [SourcedProfile]
sampleRegistryEntries =
  [ SourcedProfile
      { source = sampleCatalogueSource,
        entry = RegistryEntry {export = "", spec = samplePostgresqlProfile}
      },
    SourcedProfile
      { source = sampleHouseSource,
        entry = RegistryEntry {export = "nested.decisions", spec = sampleDecisionsProfile}
      }
  ]

sampleCatalogueSource :: ProfileSource
sampleCatalogueSource = RegistrySource "catalogue" (RegistryExpression "catalogue")

sampleHouseSource :: ProfileSource
sampleHouseSource = RegistrySource "house" (RegistryExpression "house")

sampleResolvedSources :: [ResolvedProfileSource]
sampleResolvedSources =
  [ ResolvedProfileSource sampleCatalogueSource RegistryFlagOrigin,
    ResolvedProfileSource sampleHouseSource RegistryFlagOrigin
  ]

-- | Compact output pins the fixed budgets and the indented description line.
sampleRegistryTable :: [Text.Text]
sampleRegistryTable =
  [ Text.concat
      [ "SOURCE",
        Text.replicate 10 " ",
        "EXPORT",
        Text.replicate 24 " ",
        "NAME",
        Text.replicate 26 " ",
        "OKF  TYPES  ID FIELD"
      ],
    Text.concat
      [ "catalogue",
        Text.replicate 7 " ",
        "(root)",
        Text.replicate 24 " ",
        "shinzui-postgresql",
        Text.replicate 12 " ",
        "0.1",
        Text.replicate 6 " ",
        "1  -"
      ],
    "  -",
    Text.concat
      [ "house",
        Text.replicate 11 " ",
        "nested.decisions",
        Text.replicate 14 " ",
        "decisions",
        Text.replicate 21 " ",
        "0.1",
        Text.replicate 6 " ",
        "1  docId"
      ],
    "  How this team records architectural decisions."
  ]

sampleRegistryWideTable :: [Text.Text]
sampleRegistryWideTable =
  [ "SOURCE     EXPORT            NAME                OKF  TYPES  ID FIELD",
    "catalogue  (root)            shinzui-postgresql  0.1      1  -",
    "  -",
    "house      nested.decisions  decisions           0.1      1  docId",
    "  How this team records architectural decisions."
  ]

testRegistryTableCapsEveryTextField :: Bool
testRegistryTableCapsEveryTextField =
  case renderRegistryTable CompactTable [longEntry] of
    [_header, identity, description] ->
      maximum (map Text.length (renderRegistryTable CompactTable [longEntry])) <= 100
        && Text.last (Text.take 14 identity) == '…'
        && Text.last (Text.take 28 (Text.drop 16 identity)) == '…'
        && Text.last (Text.take 28 (Text.drop 46 identity)) == '…'
        && Text.last description == '…'
        && '\n' `notElem` Text.unpack description
        && longExport `Text.isInfixOf` Text.unlines (renderRegistryTable WideTable [longEntry])
        && longName `Text.isInfixOf` Text.unlines (renderRegistryTable WideTable [longEntry])
        && normalizedDescription `Text.isInfixOf` Text.unlines (renderRegistryTable WideTable [longEntry])
    _ -> False
  where
    longSourceText = Text.replicate 40 "source"
    longExport = Text.replicate 8 "nested.export."
    longName = Text.replicate 8 "long-profile-name-"
    longDescription = Text.replicate 10 "long description\nwith whitespace "
    normalizedDescription = Text.unwords (Text.words longDescription)
    longSource = RegistrySource longSourceText (RegistryExpression longSourceText)
    longSpec =
      sampleDecisionsProfile
        { name = longName,
          description = Just longDescription
        }
    longEntry = SourcedProfile longSource (RegistryEntry longExport longSpec)

testRegistryEnvironmentJson :: Bool
testRegistryEnvironmentJson =
  parseProfileRegistriesEnv
    "[\"https://example.test/package.dhall sha256:abc\",\"  \",\"./house\",\"./house\"]"
    == Right ["https://example.test/package.dhall sha256:abc", "./house"]
    && case parseProfileRegistriesEnv "[\"ok\", 1]" of
      Left _ -> True
      Right _ -> False

-- | JSON repeats the full source object on every profile and omits the legacy
-- singular key when more than one source is selected.
testRegistryListJsonShape :: Bool
testRegistryListJsonShape =
  registryListJson sampleResolvedSources sampleRegistryEntries
    == Aeson.object
      [ "sources"
          Aeson..= [sourceObject "catalogue", sourceObject "house"],
        "profiles"
          Aeson..= [ Aeson.object
                       [ "source" Aeson..= sourceObject "catalogue",
                         "export" Aeson..= ("" :: Text.Text),
                         "profile" Aeson..= samplePostgresqlProfile
                       ],
                     Aeson.object
                       [ "source" Aeson..= sourceObject "house",
                         "export" Aeson..= ("nested.decisions" :: Text.Text),
                         "profile" Aeson..= sampleDecisionsProfile
                       ]
                   ]
      ]
    && registryListJson (take 1 sampleResolvedSources) (take 1 sampleRegistryEntries)
      == Aeson.object
        [ "registry" Aeson..= ("catalogue" :: Text.Text),
          "sources" Aeson..= [sourceObject "catalogue"],
          "profiles"
            Aeson..= [ Aeson.object
                         [ "source" Aeson..= sourceObject "catalogue",
                           "export" Aeson..= ("" :: Text.Text),
                           "profile" Aeson..= samplePostgresqlProfile
                         ]
                     ]
        ]
  where
    sourceObject reference =
      Aeson.object
        [ "kind" Aeson..= ("registry" :: Text.Text),
          "label" Aeson..= (reference :: Text.Text),
          "reference" Aeson..= (reference :: Text.Text),
          "origin"
            Aeson..= Aeson.object
              [ "kind" Aeson..= ("flag" :: Text.Text),
                "name" Aeson..= ("--registry" :: Text.Text)
              ]
        ]

testDescriptorSourceJsonShape :: Bool
testDescriptorSourceJsonShape =
  registryListJson [resolved] [profile]
    == Aeson.object
      [ "sources" Aeson..= [sourceObject],
        "profiles"
          Aeson..= [ Aeson.object
                       [ "source" Aeson..= sourceObject,
                         "export" Aeson..= ("postgresql" :: Text.Text),
                         "profile" Aeson..= samplePostgresqlProfile
                       ]
                   ]
      ]
  where
    path = normalise "docs/profiles/postgresql.dhall"
    source = DescriptorSource path
    resolved = ResolvedProfileSource source (ProfileDiscoveryOrigin ["docs/profiles"])
    profile = SourcedProfile source (RegistryEntry "postgresql" samplePostgresqlProfile)
    sourceObject =
      Aeson.object
        [ "kind" Aeson..= ("descriptor" :: Text.Text),
          "label" Aeson..= ("local" :: Text.Text),
          "reference" Aeson..= path,
          "origin"
            Aeson..= Aeson.object
              [ "kind" Aeson..= ("discovery" :: Text.Text),
                "roots" Aeson..= (["docs/profiles"] :: [FilePath])
              ]
        ]

sampleProfileSourceResolutions :: [ProfileSourceResolution]
sampleProfileSourceResolutions =
  [ ProfileSourceResolution
      ( ResolvedProfileSource
          (RegistrySource defaultRegistryReference (RegistryExpression defaultRegistryReference))
          BuiltInRegistryOrigin
      )
      (ProfileSourceLoaded 10),
    ProfileSourceResolution
      (ResolvedProfileSource sampleHouseSource RegistriesEnvironmentOrigin)
      ( ProfileSourceFailed
          (RegistryProfileSourceLoadError sampleHouseSource RegistryImportFailure)
      )
  ]

testProfileSourceResolutionRendering :: Bool
testProfileSourceResolutionRendering =
  let rendered = renderProfileSourceResolution sampleProfileSourceResolutions FreshnessNotChecked
   in all
        (`Text.isInfixOf` rendered)
        [ "okf-profiles v0.25.0 (pinned)",
          "[built-in default]",
          "[env: OKF_PROFILE_REGISTRIES]",
          "failed (import-failure)",
          "Pinned catalogue: okf-profiles v0.25.0",
          "1. --registry flag (repeatable)",
          "lookup fails closed."
        ]

testProfileSourcesJsonShape :: Bool
testProfileSourcesJsonShape =
  profileSourcesJson sampleProfileSourceResolutions (FreshnessOutdated "v0.25.0" "v0.26.0")
    == Aeson.object
      [ "sources"
          Aeson..= [ Aeson.object
                       [ "kind" Aeson..= ("registry" :: Text.Text),
                         "label" Aeson..= ("okf-profiles" :: Text.Text),
                         "reference" Aeson..= defaultRegistryReference,
                         "origin" Aeson..= Aeson.object ["kind" Aeson..= ("built-in" :: Text.Text)],
                         "status" Aeson..= ("loaded" :: Text.Text),
                         "profileCount" Aeson..= (10 :: Int)
                       ],
                     Aeson.object
                       [ "kind" Aeson..= ("registry" :: Text.Text),
                         "label" Aeson..= ("house" :: Text.Text),
                         "reference" Aeson..= ("house" :: Text.Text),
                         "origin"
                           Aeson..= Aeson.object
                             [ "kind" Aeson..= ("environment" :: Text.Text),
                               "name" Aeson..= profileRegistriesEnvVar
                             ],
                         "status" Aeson..= ("failed" :: Text.Text),
                         "profileCount" Aeson..= (0 :: Int),
                         "error"
                           Aeson..= Aeson.object
                             [ "category" Aeson..= ("import-failure" :: Text.Text),
                               "message"
                                 Aeson..= ("one or more registry imports could not be resolved; check local paths and network access" :: Text.Text)
                             ]
                       ]
                   ],
        "pinnedVersion" Aeson..= Just ("v0.25.0" :: Text.Text),
        "freshness"
          Aeson..= Aeson.object
            [ "status" Aeson..= ("outdated" :: Text.Text),
              "pinnedVersion" Aeson..= ("v0.25.0" :: Text.Text),
              "latestVersion" Aeson..= ("v0.26.0" :: Text.Text),
              "refreshCommand" Aeson..= ("scripts/refresh-default-registry.sh v0.26.0" :: Text.Text)
            ],
        "precedence" Aeson..= profileSourcePrecedenceFixture
      ]

profileSourcePrecedenceFixture :: [Text.Text]
profileSourcePrecedenceFixture =
  [ "Precedence, highest first:",
    "  1. --registry flag (repeatable); the flag list replaces every other registry layer",
    "  2. OKF_PROFILE_REGISTRIES (JSON array)",
    "  3. OKF_PROFILE_REGISTRY (legacy single reference)",
    "  4. profiles.registries in the effective config file",
    "  5. built-in default when the decoded configuration has no profiles block",
    "Within a list, order is preserved and exact duplicates are dropped. Every source is",
    "enumerated; sources merge rather than replace. Local descriptors follow the winning",
    "registry list unless --no-local is passed. Survey commands report partial failure; named",
    "lookup fails closed."
  ]

testProfileReleaseTagParsing :: Bool
testProfileReleaseTagParsing =
  parseReleaseVersionTag "v0.10.0" == Just (ReleaseVersion 0 10 0)
    && parseReleaseVersionTag "v0.9.3" == Just (ReleaseVersion 0 9 3)
    && parseReleaseVersionTag "0.10.0" == Nothing
    && parseReleaseVersionTag "v0.10" == Nothing
    && pinnedRegistryTag defaultRegistryReference == Just "v0.25.0"
    && latestReleaseTag
      "aaa\trefs/tags/v0.9.3\nbbb\trefs/tags/not-a-version\nccc\trefs/tags/v0.10.0\n"
      == Just "v0.10.0"
    && latestReleaseTag "" == Nothing

testProfileDescriptorJsonShape :: Bool
testProfileDescriptorJsonShape =
  profileDescriptorJson "profile.dhall" sampleDecisionsProfile
    == Aeson.object
      [ "path" Aeson..= ("profile.dhall" :: FilePath),
        "name" Aeson..= ("decisions" :: Text.Text),
        "okfVersion" Aeson..= ("0.1" :: Text.Text),
        "description" Aeson..= ("How this team records architectural decisions." :: Text.Text)
      ]
    && profileDescriptorJson "postgresql.dhall" samplePostgresqlProfile
      == Aeson.object
        [ "path" Aeson..= ("postgresql.dhall" :: FilePath),
          "name" Aeson..= ("shinzui-postgresql" :: Text.Text),
          "okfVersion" Aeson..= ("0.1" :: Text.Text)
        ]

testAmbiguousSourcedProfile :: Bool
testAmbiguousSourcedProfile =
  case selectSourcedProfile collidingProfiles (Just "same") of
    Right _ -> False
    Left message ->
      all (`Text.isInfixOf` message) ["catalogue", "house", "exactly one intended --registry"]
  where
    collidingProfiles =
      [ SourcedProfile sampleCatalogueSource (RegistryEntry "same" samplePostgresqlProfile),
        SourcedProfile sampleHouseSource (RegistryEntry "same" sampleDecisionsProfile)
      ]

-- | A profile with no descriptions anywhere — the shape an okf 0.2.x descriptor
-- upgrades into.
samplePostgresqlProfile :: ProfileSpec
samplePostgresqlProfile =
  ProfileSpec
    { name = "shinzui-postgresql",
      description = Nothing,
      guidance = Nothing,
      okfVersion = "0.1",
      frontmatter =
        FrontmatterRules
          { membershipConstraints = [],
            uniqueValuesConstraints = [],
            presenceConstraints = [],
            timestampOrderConstraints = [],
            required = [undocumentedField "type", undocumentedField "title"],
            recommended = [],
            optional = []
          },
      allowUnknownTypes = False,
      allowUnknownFields = True,
      idField = Nothing,
      requireBundleVersion = Nothing,
      types =
        [ TypeRule
            { type_ = "PostgreSQL Table",
              description = Nothing,
              guidance = Nothing,
              frontmatter = FrontmatterRules {membershipConstraints = [], uniqueValuesConstraints = [], presenceConstraints = [], timestampOrderConstraints = [], required = [], recommended = [], optional = []},
              pathPattern = Just "schemas/*/tables/*",
              resourceScheme = Just "postgresql",
              requireSchemaSection = True,
              schemaColumns = ["Column", "Type"],
              idPrefix = Nothing
            }
        ]
    }

sampleDecisionsProfile :: ProfileSpec
sampleDecisionsProfile =
  ProfileSpec
    { name = "decisions",
      description = Just "How this team records architectural decisions.",
      guidance =
        Just
          "\nCapture the context and evidence for every decision.\n\nLink the implementation plan when one exists.\n",
      okfVersion = "0.1",
      frontmatter =
        FrontmatterRules
          { membershipConstraints = [],
            uniqueValuesConstraints = [],
            presenceConstraints = [],
            timestampOrderConstraints = [],
            required =
              [ FieldRule
                  { field = "type",
                    description = Just "The OKF concept type; must be a type rule below.",
                    allowedValues = [],
                    cardinality = Any,
                    format = Nothing,
                    elementFields = Nothing,
                    objectFields = Nothing,
                    reference = Nothing,
                    path = Nothing,
                    when = Nothing,
                    uniqueBy = Nothing
                  },
                undocumentedField "title"
              ],
            recommended = [],
            optional =
              [ FieldRule
                  { field = "originatingPlan",
                    description = Just "The plan that produced this decision, when one did.",
                    allowedValues = [],
                    cardinality = Scalar,
                    format = Nothing,
                    elementFields = Nothing,
                    objectFields = Nothing,
                    reference = Nothing,
                    path = Nothing,
                    when = Nothing,
                    uniqueBy = Nothing
                  }
              ]
          },
      allowUnknownTypes = False,
      allowUnknownFields = True,
      idField = Just "docId",
      requireBundleVersion = Nothing,
      types =
        [ TypeRule
            { type_ = "Decision Record",
              description = Just "One accepted decision, never edited after acceptance.",
              guidance = Just "Explain the trade-offs.\n\nRecord follow-up work.",
              frontmatter =
                FrontmatterRules
                  { membershipConstraints = [],
                    uniqueValuesConstraints = [],
                    presenceConstraints = [],
                    timestampOrderConstraints = [],
                    required = [FieldRule "owner" (Just "Person responsible for the decision.") [] Scalar (Just (DocumentHandle "USR")) Nothing Nothing Nothing Nothing Nothing Nothing],
                    recommended = [FieldRule "reviewer" Nothing ["Ari", "Bo"] List Nothing Nothing Nothing (Just (handleReferenceRule "ADR" ["mori"] False)) Nothing Nothing Nothing],
                    optional = [FieldRule "supersedes" Nothing [] Scalar Nothing Nothing Nothing (Just (handleReferenceRule "ADR" [] False)) Nothing Nothing Nothing]
                  },
              pathPattern = Just "decisions/*",
              resourceScheme = Nothing,
              requireSchemaSection = False,
              schemaColumns = [],
              idPrefix = Just "ADR"
            }
        ]
    }

undocumentedField :: Text.Text -> FieldRule
undocumentedField key = FieldRule {field = key, description = Nothing, allowedValues = [], cardinality = Any, format = Nothing, elementFields = Nothing, objectFields = Nothing, reference = Nothing, path = Nothing, when = Nothing, uniqueBy = Nothing}

handleReferenceRule :: Text.Text -> [Text.Text] -> Bool -> HandleReferenceRule
handleReferenceRule prefix schemes selfAllowed =
  HandleReferenceRule prefix schemes selfAllowed True Nothing

nestedFieldRule :: Text.Text -> Maybe Text.Text -> [Text.Text] -> Cardinality -> Maybe FieldFormat -> Maybe PathReferenceRule -> Maybe FieldCondition -> NestedFieldRule
nestedFieldRule key description allowedValues cardinality format path condition =
  NestedFieldRule key description allowedValues cardinality format path condition Nothing

sampleNestedProfile :: ProfileSpec
sampleNestedProfile =
  ProfileSpec
    { name = "nested",
      description = Nothing,
      guidance = Nothing,
      okfVersion = "0.1",
      frontmatter =
        FrontmatterRules
          { membershipConstraints = [],
            uniqueValuesConstraints = [],
            presenceConstraints = [],
            timestampOrderConstraints = [],
            required =
              [ FieldRule
                  "reviews"
                  Nothing
                  []
                  Any
                  Nothing
                  ( Just
                      NestedRules
                        { allowUnknownFields = True,
                          presenceConstraints = [],
                          timestampOrderConstraints = [],
                          required =
                            [ (nestedFieldRule "outcome" Nothing ["approved", "rejected"] Any Nothing Nothing (Just (FieldCondition "kind" ["model"])))
                                { reference =
                                    Just
                                      (HandleReferenceRule "IR" ["mori"] False False (Just "mori://[^/]+/IR-[1-9][0-9]*"))
                                }
                            ],
                          recommended = [nestedFieldRule "notes" Nothing [] Scalar Nothing Nothing Nothing],
                          optional = [nestedFieldRule "model" Nothing [] Scalar Nothing Nothing Nothing]
                        }
                  )
                  Nothing
                  Nothing
                  Nothing
                  Nothing
                  (Just "outcome"),
                -- The OKF v0.2 §10 executor, as a house convention would express
                -- it: a mapping-valued key whose members are constrained with
                -- `objectFields`, with a path policy on the member that names a
                -- file. This is the shape `okf profile show` rendered nowhere
                -- before, so it is asserted here rather than only in prose.
                FieldRule
                  "executor"
                  (Just "Run instructions and the receipt fields a run must return.")
                  []
                  Any
                  Nothing
                  Nothing
                  ( Just
                      NestedRules
                        { allowUnknownFields = True,
                          presenceConstraints = [],
                          timestampOrderConstraints = [],
                          required = [nestedFieldRule "resource" (Just "The skill a runner follows.") [] Scalar Nothing (Just (PathReferenceRule [] False)) Nothing],
                          recommended = [],
                          optional = [nestedFieldRule "receipt" Nothing [] List Nothing Nothing Nothing]
                        }
                  )
                  Nothing
                  Nothing
                  Nothing
                  Nothing
              ],
            recommended = [],
            optional = []
          },
      allowUnknownTypes = True,
      allowUnknownFields = True,
      idField = Nothing,
      requireBundleVersion = Nothing,
      types = []
    }

sampleNestedProfileDetail :: [Text.Text]
sampleNestedProfileDetail =
  [ "export: (root)",
    "name: nested",
    "description: (none)",
    "guidance: (none)",
    "okfVersion: 0.1",
    "requireBundleVersion: (none)",
    "allowUnknownTypes: true",
    "allowUnknownFields: true",
    "idField: (none)",
    "frontmatter.required:",
    "  - reviews: (none)",
    "    allowedValues: (any)",
    "    cardinality: any",
    "    format: (none)",
    "    reference: (none)",
    "    path: (none)",
    "    when: (none)",
    "    uniqueBy: outcome",
    "    objectFields: (none)",
    "    elementFields:",
    "      allowUnknownFields: true",
    "      required:",
    "        - outcome: (none)",
    "          allowedValues: approved, rejected",
    "          cardinality: any",
    "          format: (none)",
    "          reference: local-prefix(IR), external-uri-schemes([mori]), allow-self(false), allow-local(false), external-uri-pattern(mori://[^/]+/IR-[1-9][0-9]*)",
    "          path: (none)",
    "          when: kind in [model]",
    "      recommended:",
    "        - notes: (none)",
    "          allowedValues: (any)",
    "          cardinality: scalar",
    "          format: (none)",
    "          reference: (none)",
    "          path: (none)",
    "          when: (none)",
    "      optional:",
    "        - model: (none)",
    "          allowedValues: (any)",
    "          cardinality: scalar",
    "          format: (none)",
    "          reference: (none)",
    "          path: (none)",
    "          when: (none)",
    "      Presence constraints: none",
    "      Timestamp order constraints: none",
    "  - executor: Run instructions and the receipt fields a run must return.",
    "    allowedValues: (any)",
    "    cardinality: any",
    "    format: (none)",
    "    reference: (none)",
    "    path: (none)",
    "    when: (none)",
    "    uniqueBy: (none)",
    "    objectFields:",
    "      allowUnknownFields: true",
    "      required:",
    "        - resource: The skill a runner follows.",
    "          allowedValues: (any)",
    "          cardinality: scalar",
    "          format: (none)",
    "          reference: (none)",
    "          path: external-uri-schemes([]), allow-self(false)",
    "          when: (none)",
    "      recommended: (none)",
    "      optional:",
    "        - receipt: (none)",
    "          allowedValues: (any)",
    "          cardinality: list",
    "          format: (none)",
    "          reference: (none)",
    "          path: (none)",
    "          when: (none)",
    "      Presence constraints: none",
    "      Timestamp order constraints: none",
    "    elementFields: (none)",
    "frontmatter.recommended: (none)",
    "frontmatter.optional: (none)",
    "Presence constraints: none",
    "Timestamp order constraints: none",
    "Membership constraints (text operands): none",
    "Unique values constraints (text operands): none"
  ]

-- | Every optional field prints, as @(none)@ when absent, so the shape does not
-- shift between profiles. A non-empty frontmatter list becomes a headed block,
-- one key per line, since per-field prose cannot share a comma-joined line.
sampleProfileDetail :: [Text.Text]
sampleProfileDetail =
  [ "export: nested.decisions",
    "name: decisions",
    "description: How this team records architectural decisions.",
    "guidance:",
    "  Capture the context and evidence for every decision.",
    "  ",
    "  Link the implementation plan when one exists.",
    "okfVersion: 0.1",
    "requireBundleVersion: (none)",
    "allowUnknownTypes: false",
    "allowUnknownFields: true",
    "idField: docId",
    "frontmatter.required:",
    "  - type: The OKF concept type; must be a type rule below.",
    "    allowedValues: (any)",
    "    cardinality: any",
    "    format: (none)",
    "    reference: (none)",
    "    path: (none)",
    "    when: (none)",
    "    uniqueBy: (none)",
    "    objectFields: (none)",
    "    elementFields: (none)",
    "  - title: (none)",
    "    allowedValues: (any)",
    "    cardinality: any",
    "    format: (none)",
    "    reference: (none)",
    "    path: (none)",
    "    when: (none)",
    "    uniqueBy: (none)",
    "    objectFields: (none)",
    "    elementFields: (none)",
    "frontmatter.recommended: (none)",
    "frontmatter.optional:",
    "  - originatingPlan: The plan that produced this decision, when one did.",
    "    allowedValues: (any)",
    "    cardinality: scalar",
    "    format: (none)",
    "    reference: (none)",
    "    path: (none)",
    "    when: (none)",
    "    uniqueBy: (none)",
    "    objectFields: (none)",
    "    elementFields: (none)",
    "Presence constraints: none",
    "Timestamp order constraints: none",
    "Membership constraints (text operands): none",
    "Unique values constraints (text operands): none",
    "",
    "type: Decision Record",
    "  description: One accepted decision, never edited after acceptance.",
    "  guidance:",
    "    Explain the trade-offs.",
    "    ",
    "    Record follow-up work.",
    "  frontmatter.required:",
    "    - owner: Person responsible for the decision.",
    "      allowedValues: (any)",
    "      cardinality: scalar",
    "      format: document-handle(USR)",
    "      reference: (none)",
    "      path: (none)",
    "      when: (none)",
    "      uniqueBy: (none)",
    "      objectFields: (none)",
    "      elementFields: (none)",
    "  frontmatter.recommended:",
    "    - reviewer: (none)",
    "      allowedValues: Ari, Bo",
    "      cardinality: list",
    "      format: (none)",
    "      reference: local-prefix(ADR), external-uri-schemes([mori]), allow-self(false), allow-local(true), external-uri-pattern((none))",
    "      path: (none)",
    "      when: (none)",
    "      uniqueBy: (none)",
    "      objectFields: (none)",
    "      elementFields: (none)",
    "  frontmatter.optional:",
    "    - supersedes: (none)",
    "      allowedValues: (any)",
    "      cardinality: scalar",
    "      format: (none)",
    "      reference: local-prefix(ADR), external-uri-schemes([]), allow-self(false), allow-local(true), external-uri-pattern((none))",
    "      path: (none)",
    "      when: (none)",
    "      uniqueBy: (none)",
    "      objectFields: (none)",
    "      elementFields: (none)",
    "  Presence constraints: none",
    "  Timestamp order constraints: none",
    "  Membership constraints (text operands): none",
    "  Unique values constraints (text operands): none",
    "  pathPattern: decisions/*",
    "  resourceScheme: (none)",
    "  requireSchemaSection: false",
    "  schemaColumns: (none)",
    "  idPrefix: ADR"
  ]

-- | A profile carrying no descriptions at all still prints every line, so the
-- output shape does not shift between an okf 0.2.x descriptor and a documented
-- one.
sampleUndocumentedProfileDetail :: [Text.Text]
sampleUndocumentedProfileDetail =
  [ "export: (root)",
    "name: shinzui-postgresql",
    "description: (none)",
    "guidance: (none)",
    "okfVersion: 0.1",
    "requireBundleVersion: (none)",
    "allowUnknownTypes: false",
    "allowUnknownFields: true",
    "idField: (none)",
    "frontmatter.required:",
    "  - type: (none)",
    "    allowedValues: (any)",
    "    cardinality: any",
    "    format: (none)",
    "    reference: (none)",
    "    path: (none)",
    "    when: (none)",
    "    uniqueBy: (none)",
    "    objectFields: (none)",
    "    elementFields: (none)",
    "  - title: (none)",
    "    allowedValues: (any)",
    "    cardinality: any",
    "    format: (none)",
    "    reference: (none)",
    "    path: (none)",
    "    when: (none)",
    "    uniqueBy: (none)",
    "    objectFields: (none)",
    "    elementFields: (none)",
    "frontmatter.recommended: (none)",
    "frontmatter.optional: (none)",
    "Presence constraints: none",
    "Timestamp order constraints: none",
    "Membership constraints (text operands): none",
    "Unique values constraints (text operands): none",
    "",
    "type: PostgreSQL Table",
    "  description: (none)",
    "  guidance: (none)",
    "  frontmatter.required: (none)",
    "  frontmatter.recommended: (none)",
    "  frontmatter.optional: (none)",
    "  Presence constraints: none",
    "  Timestamp order constraints: none",
    "  Membership constraints (text operands): none",
    "  Unique values constraints (text operands): none",
    "  pathPattern: schemas/*/tables/*",
    "  resourceScheme: postgresql",
    "  requireSchemaSection: true",
    "  schemaColumns: Column, Type",
    "  idPrefix: (none)"
  ]

parseProfileMatches :: [String] -> ProfileCommand -> Bool
parseProfileMatches args expected =
  case execParserPure defaultPrefs parserInfo args of
    Success (Options (Profile profileCommand)) -> profileCommand == expected
    _ -> False

parseLogMatches :: [String] -> LogOptions -> Bool
parseLogMatches args expected =
  case execParserPure defaultPrefs parserInfo args of
    Success (Options (Log opts)) -> opts == expected
    _ -> False

parseIdMatches :: [String] -> IdOptions -> Bool
parseIdMatches args expected =
  case execParserPure defaultPrefs parserInfo args of
    Success (Options (Id opts)) -> opts == expected
    _ -> False

parseConceptsMatches :: [String] -> ConceptsOptions -> Bool
parseConceptsMatches args expected =
  case execParserPure defaultPrefs parserInfo args of
    Success (Options (Concepts opts)) -> opts == expected
    _ -> False

parseShowMatches :: [String] -> ShowOptions -> Bool
parseShowMatches args expected =
  case execParserPure defaultPrefs parserInfo args of
    Success (Options (ShowConcept opts)) -> opts == expected
    _ -> False

-- | A repository-relative path, resolved whether the test runs from the package
-- directory (what @cabal test@ does) or from the repository root, and 'Nothing'
-- when neither exists.
repositoryPath :: FilePath -> IO (Maybe FilePath)
repositoryPath relative = findExisting [relative, ".." </> relative]
  where
    findExisting [] = pure Nothing
    findExisting (candidate : rest) = do
      isFile <- doesFileExist candidate
      isDirectory <- doesDirectoryExist candidate
      if isFile || isDirectory then pure (Just candidate) else findExisting rest

-- | Run a test that asserts against artifacts committed to this repository —
-- @docs\/profiles@, @examples\/@, and @okf-core@'s fixtures. None of those can
-- ship inside @okf-cli@'s sdist, because cabal refuses to package a path outside
-- the package tree, so a build from the Hackage tarball (which is what nixpkgs
-- does, with tests enabled by default) has no repository tree to read. There the
-- test reports SKIP and passes rather than failing on a missing file. Inside the
-- repository every one of them runs, which is where they are meant to catch
-- drift.
withRepositoryPath :: String -> FilePath -> (FilePath -> IO Bool) -> IO Bool
withRepositoryPath name relative body = do
  resolved <- repositoryPath relative
  case resolved of
    Nothing -> skipWithoutRepository name
    Just path -> body path

-- | 'withRepositoryPath' for a test that needs two repository artifacts.
withRepositoryPath2 ::
  String -> FilePath -> FilePath -> (FilePath -> FilePath -> IO Bool) -> IO Bool
withRepositoryPath2 name firstRelative secondRelative body = do
  resolvedFirst <- repositoryPath firstRelative
  resolvedSecond <- repositoryPath secondRelative
  case (resolvedFirst, resolvedSecond) of
    (Just firstPath, Just secondPath) -> body firstPath secondPath
    _ -> skipWithoutRepository name

skipWithoutRepository :: String -> IO Bool
skipWithoutRepository name = do
  putStrLn ("SKIP " <> name <> ": requires the okf repository tree")
  pure True

-- | Every @.md@ file under a bundle, as (bundle-relative path, contents), sorted
-- so two trees compare deterministically.
readMarkdownTree :: FilePath -> IO [(FilePath, Text.Text)]
readMarkdownTree root = List.sortOn fst <$> go ""
  where
    go relative = do
      entries <- listDirectory (root </> relative)
      fmap concat . mapM (visit relative) $ entries
    visit relative entry = do
      let relativeEntry = if null relative then entry else relative </> entry
      isDirectory <- doesDirectoryExist (root </> relativeEntry)
      if isDirectory
        then go relativeEntry
        else
          if ".md" `List.isSuffixOf` entry
            then do
              contents <- Text.IO.readFile (root </> relativeEntry)
              pure [(relativeEntry, contents)]
            else pure []

-- | Options that regenerate the committed example into @destination@. Kept in
-- one place so the drift test and the strict test cannot disagree about them.
-- | The last argument is the OKF version to declare in the generated bundle's
-- root index, or 'Nothing' to declare none. The provenance flags are left unset
-- so every caller exercises the default @generated.by@.
exampleDocumentOptions ::
  FilePath ->
  FilePath ->
  Maybe Text.Text ->
  Maybe Text.Text ->
  ProfileDocumentOptions
exampleDocumentOptions descriptor destination stamp version =
  ProfileDocumentOptions
    { registryRefs = [],
      export = Nothing,
      profilePath = Just descriptor,
      noLocal = False,
      outputPath = Just destination,
      write = True,
      timestamp = stamp,
      generatedBy = Nothing,
      generatedAt = Nothing,
      okfVersion = version
    }

-- | The committed @examples/postgresql-profile@ must be exactly what the
-- generator produces today. A failure means either the generator changed or the
-- example is stale; the message names the files so the reader knows which.
testProfileDocumentationMatchesCommittedExample :: IO Bool
testProfileDocumentationMatchesCommittedExample =
  withRepositoryPath2
    "generated documentation matches examples/postgresql-profile"
    ("docs" </> "profiles" </> "postgresql.dhall")
    ("examples" </> "postgresql-profile")
    $ \descriptor committedRoot -> do
      committed <- readMarkdownTree committedRoot
      temporaryDirectory <- getTemporaryDirectory
      scratch <- createTempDirectory temporaryDirectory "okf-cli-profile-doc-drift"
      bracket (pure scratch) removeDirectoryRecursive $ \root -> do
        let destination = root </> "regenerated"
        runCommand (Profile (ProfileDocument (exampleDocumentOptions descriptor destination Nothing (Just "0.2"))))
        regenerated <- readMarkdownTree destination
        let changed = [path | (path, content) <- committed, lookup path regenerated /= Just content]
            added = [path | (path, _) <- regenerated, path `notElem` map fst committed]
            differing = changed <> added
        unless (null differing) $
          putStrLn
            ( "examples/postgresql-profile is stale or the generator changed; differing files: "
                <> unwords differing
                <> "\nregenerate with: okf profile document --profile docs/profiles/postgresql.dhall --out examples/postgresql-profile --write --okf-version 0.2"
            )
        pure (null differing)

-- | The committed example must satisfy the meta-profile with deviations
-- enforced. An empty violation list is exactly what @--profile-enforce@ turns
-- into exit code 0, so asserting on the list is stronger than shelling out.
testProfileDocumentationConformsToMetaProfile :: IO Bool
testProfileDocumentationConformsToMetaProfile =
  withRepositoryPath2
    "examples/postgresql-profile conforms to the meta-profile"
    ("docs" </> "profiles" </> "profile-documentation.dhall")
    ("examples" </> "postgresql-profile")
    $ \metaProfilePath committedRoot -> do
      loaded <- loadProfileFile metaProfilePath
      walked <- walkBundle committedRoot
      -- Read the declaration out of the committed bundle rather than
      -- constructing it, so this also proves the committed root index really
      -- carries `okf_version: "0.2"`. Validating against the declared version
      -- is what makes the legacy-`timestamp` lint reachable: the committed
      -- example passing means it carries no retired key.
      declaredVersion <- readBundleVersion committedRoot
      case (loaded, walked, declaredVersion) of
        (Left err, _, _) -> reportFailure ("failed to load the meta-profile: " <> Text.unpack err)
        (_, Left bundleError, _) -> reportFailure ("failed to walk the committed example: " <> show bundleError)
        (_, _, Left bundleError) -> reportFailure ("failed to read the committed example's version: " <> show bundleError)
        (_, _, Right VersionUndeclared) -> reportFailure "the committed example declares no okf_version; regenerate it with --okf-version 0.2"
        (Right spec, Right concepts, Right declared) ->
          case compileProfile spec of
            Left definitionErrors -> reportFailure ("meta-profile does not compile: " <> show definitionErrors)
            Right compiled -> do
              let profileViolations = validateProfile PermissiveConformance compiled concepts
                  structuralErrors = validateBundle PermissiveConformance declared (bundleInventoryOfConcepts concepts) concepts
              unless (null profileViolations) $
                putStrLn ("committed example deviates from the meta-profile: " <> show profileViolations)
              unless (null structuralErrors) $
                putStrLn ("committed example is not structurally valid: " <> show structuralErrors)
              pure (null profileViolations && null structuralErrors)
  where
    reportFailure message = putStrLn message >> pure False

-- | The shipped PostgreSQL profile requires its bundles to declare v0.2, and the
-- shipped sample bundle satisfies it.
--
-- Asserted against the shipped pair rather than a fixture, because the pair is
-- what a reader copies: a profile that demanded a declaration its own example
-- bundle lacked would teach the wrong thing. The second half proves the
-- requirement is not vacuous — strip the declaration and exactly one violation
-- appears, which is what @--profile-enforce@ turns into exit code 1.
testShippedProfileRequiresBundleVersion :: IO Bool
testShippedProfileRequiresBundleVersion =
  withRepositoryPath2
    "the shipped PostgreSQL profile requires a declared v0.2 bundle"
    ("docs" </> "profiles" </> "postgresql.dhall")
    ("examples" </> "postgresql-sample")
    $ \descriptor bundleRoot -> do
      loaded <- loadProfileFile descriptor
      declared <- readBundleVersion bundleRoot
      case (loaded, declared) of
        (Left err, _) -> reportFailure ("failed to load the PostgreSQL profile: " <> Text.unpack err)
        (_, Left bundleError) -> reportFailure ("failed to read the sample bundle's version: " <> show bundleError)
        (Right spec, Right declaration) ->
          case compileProfile spec of
            Left definitionErrors ->
              reportFailure ("the PostgreSQL profile does not compile: " <> show definitionErrors)
            Right compiled -> do
              let satisfied = validateProfileVersion declaration compiled
                  withoutDeclaration = validateProfileVersion VersionUndeclared compiled
              unless (null satisfied) $
                putStrLn ("examples/postgresql-sample does not satisfy its own profile: " <> show satisfied)
              unless (length withoutDeclaration == 1) $
                putStrLn
                  ( "expected exactly one violation for an undeclared bundle, got: "
                      <> show withoutDeclaration
                  )
              pure (null satisfied && length withoutDeclaration == 1)
  where
    reportFailure message = putStrLn message >> pure False

-- | The shipped OKF v0.2 reference profile compiles.
--
-- This is the guard that keeps a shipped descriptor honest as the descriptor
-- language grows: it is the one profile in this repository that uses every
-- primitive MasterPlan 8 added — object rules, the actor and non-negative-integer
-- formats, and both §5.2 spellings of @verified@ — so a schema change that
-- breaks it breaks it here rather than in a user's bundle.
testReferenceProfileCompiles :: IO Bool
testReferenceProfileCompiles =
  withRepositoryPath
    "the v0.2 reference profile compiles"
    ("docs" </> "profiles" </> "okf-v0-2.dhall")
    $ \descriptor -> do
      loaded <- loadProfileFile descriptor
      case loaded of
        Left err -> reportFailure ("failed to load the v0.2 reference profile: " <> Text.unpack err)
        Right spec ->
          case compileProfile spec of
            Left definitionErrors ->
              reportFailure ("the v0.2 reference profile does not compile: " <> show definitionErrors)
            Right _ -> pure True
  where
    reportFailure message = putStrLn message >> pure False

-- | The shipped reference profile accepts the shipped @examples/ddd-ordering@
-- bundle under strict authoring, with no deviations at all.
--
-- @docs\/masterplans\/7-adopt-okf-v0-2-core-semantics.md@ records that shipped
-- examples are user-facing surface that had no test behind them, and that two of
-- them had never passed @--strict@. This is that test: it asserts on the
-- violation list rather than shelling out, because an empty list is exactly what
-- @--profile-enforce@ turns into exit code 0.
testReferenceProfileAcceptsDddOrdering :: IO Bool
testReferenceProfileAcceptsDddOrdering =
  withRepositoryPath2
    "the v0.2 reference profile accepts examples/ddd-ordering"
    ("docs" </> "profiles" </> "okf-v0-2.dhall")
    ("examples" </> "ddd-ordering")
    $ \descriptor bundleRoot -> do
      loaded <- loadProfileFile descriptor
      walked <- walkBundle bundleRoot
      case (loaded, walked) of
        (Left err, _) -> reportFailure ("failed to load the v0.2 reference profile: " <> Text.unpack err)
        (_, Left bundleError) -> reportFailure ("failed to walk examples/ddd-ordering: " <> show bundleError)
        (Right spec, Right concepts) ->
          case compileProfile spec of
            Left definitionErrors ->
              reportFailure ("the v0.2 reference profile does not compile: " <> show definitionErrors)
            Right compiled -> do
              let profileViolations = validateProfile StrictAuthoring compiled concepts
              unless (null profileViolations) $
                putStrLn ("examples/ddd-ordering deviates from the v0.2 reference profile: " <> show profileViolations)
              -- A non-empty bundle, so an empty violation list cannot come from
              -- having checked nothing.
              unless (length concepts == 22) $
                putStrLn ("expected 22 concepts in examples/ddd-ordering, found " <> show (length concepts))
              pure (null profileViolations && length concepts == 22)
  where
    reportFailure message = putStrLn message >> pure False

-- | The attested computation shipped in @examples/ddd-ordering@ carries a
-- complete specification §10.2 contract and validates strictly, with both of its
-- path-valued contract fields resolving against files the bundle really holds.
--
-- @docs\/masterplans\/7-adopt-okf-v0-2-core-semantics.md@ records that shipped
-- examples are user-facing surface with no test behind them, and two of them had
-- never passed @--strict@. This asserts on the validation result rather than
-- putting a command in a document, so the example cannot rot quietly.
--
-- The @attester@ names a @.py@ file. That resolves only because the bundle
-- inventory records every file rather than only the concepts, which is the one
-- thing about this example a reader is most likely to assume is broken.
testExampleAttestedComputationValidates :: IO Bool
testExampleAttestedComputationValidates =
  withRepositoryPath
    "the examples/ddd-ordering attested computation validates"
    ("examples" </> "ddd-ordering")
    $ \bundleRoot -> do
      walked <- walkBundle bundleRoot
      inventoryResult <- walkBundleInventory bundleRoot
      case (walked, inventoryResult) of
        (Left bundleError, _) -> reportFailure ("failed to walk examples/ddd-ordering: " <> show bundleError)
        (_, Left bundleError) -> reportFailure ("failed to inventory examples/ddd-ordering: " <> show bundleError)
        (Right concepts, Right inventory) -> do
          let bundleErrors =
                validateBundle StrictAuthoring (VersionDeclared (OkfVersion 0 2)) inventory concepts
              computation =
                List.find ((== "computations/order-total") . renderConceptId . conceptIdOf) concepts
          unless (null bundleErrors) $
            putStrLn ("examples/ddd-ordering does not validate strictly: " <> show bundleErrors)
          case computation of
            Nothing -> reportFailure "examples/ddd-ordering has no computations/order-total concept"
            Just concept -> do
              let contract =
                    ( conceptType concept,
                      conceptRuntime concept,
                      parameterName <$> conceptParameters concept,
                      executorResource =<< conceptExecutor concept,
                      attesterResource =<< conceptAttester concept
                    )
                  expected =
                    ( "Attested Computation",
                      Just "postgres",
                      ["order_id"],
                      Just "/references/skills/run-on-postgres.md",
                      Just "/references/attesters/order-total.py"
                    )
              unless (contract == expected) $
                putStrLn ("unexpected contract on computations/order-total: " <> show contract)
              pure (null bundleErrors && contract == expected)
  where
    reportFailure message = putStrLn message >> pure False

-- | @okf computations@ over the fixture bundle, which is built to exercise every
-- shape the report has a phrase for.
--
-- The assertion that matters most is the negative one: @metrics/revenue@ is a
-- @Metric@ in the same bundle and must not appear, which is what proves the
-- report keys on the exact @type@ string rather than on the presence of a
-- contract field. The rest cover the four absence phrases — @(no runtime)@ for
-- the §10.2-REQUIRED field missing, @(no computation)@ and @(2 computations)@
-- for the two ways §10.3's exactly-one rule breaks, and @(neither)@ for a
-- concept declaring no executor and no attester.
testComputationsReportsFixtureBundle :: IO Bool
testComputationsReportsFixtureBundle =
  assertComputationReport
    ("okf-core" </> "test" </> "fixtures" </> "attested-computation")
    [ "computations/both-computations bigquery (no parameters) file references/queries/revenue.sql (neither) | incomplete: missing attester",
      "computations/churn bigquery (no parameters) inline executor | incomplete: missing attester",
      "computations/margin (no runtime) year (integer, required) inline (neither) | incomplete: missing runtime, attester",
      "computations/no-computation bigquery (no parameters) (missing computation) (neither) | incomplete: missing attester, computation",
      "computations/revenue bigquery year (integer, required) inline executor + attester | eligible definition (run not checked)",
      "computations/two-blocks bigquery (no parameters) inline (neither) | incomplete: missing attester"
    ]

-- | @okf computations@ over the shipped example, whose twenty-two concepts
-- reduce to the one row §10.5 step 1 asks for. This is the transcript
-- @docs\/user\/cli.md@ documents, pinned so the documentation cannot rot.
testComputationsReportsExampleBundle :: IO Bool
testComputationsReportsExampleBundle =
  assertComputationReport
    ("examples" </> "ddd-ordering")
    ["computations/order-total postgres order_id (uuid, required) inline executor + attester | eligible definition (run not checked)"]

-- | @okf concepts@ with no filters over the concept-filter fixture bundle: one
-- row per concept, three columns, sorted by concept ID. The column widths are
-- the fixture's own — @requests\/gamma@ at 14 and @Improvement Request@ at 19 —
-- so the padding is actually exercised, and the untyped-looking @Note@ row
-- proves the type column is padded rather than the title.
testConceptsReportsFixtureBundle :: IO Bool
testConceptsReportsFixtureBundle =
  assertConceptReport
    "okf concepts over the concept-filter fixture"
    ("okf-core" </> "test" </> "fixtures" </> "concept-filters")
    []
    id
    [ "notes/scratch   Note                 Scratch",
      "requests/alpha  Improvement Request  Alpha",
      "requests/beta   Improvement Request  Beta",
      "requests/gamma  Improvement Request  Gamma"
    ]

-- | @okf concepts --type 'Improvement Request' --show status@ over the fixture
-- bundle: the type filter drops the one @Note@, and the extra column sits
-- between @type@ and @title@ and pads to @completed@, its widest value.
testConceptsShowsFilteredColumns :: IO Bool
testConceptsShowsFilteredColumns =
  assertConceptReport
    "okf concepts --type 'Improvement Request' --show status"
    ("okf-core" </> "test" </> "fixtures" </> "concept-filters")
    ["status"]
    (filterConcepts [FieldEquals (TopLevelField "type") "Improvement Request"])
    [ "requests/alpha  Improvement Request  accepted   Alpha",
      "requests/beta   Improvement Request  proposed   Beta",
      "requests/gamma  Improvement Request  completed  Gamma"
    ]

-- | JSON rows are exactly the stored frontmatter objects in the input order.
-- The deliberately reverse-sorted concept IDs prove that the renderer does not
-- reorder or inject path-derived identity. Comparing 'Value' rather than bytes
-- ignores object-key order while pinning nested, list, scalar, and non-ASCII
-- values as well as the absence of the old @id@/@path@/@fields@ envelope.
testConceptReportJson :: IO Bool
testConceptReportJson = do
  let concepts =
        [ buildConcept
            "z/rich"
            "---\ntype: Signal\ntitle: 東京 signal\nproducerKey: custom\nlabels:\n  - alpha\n  - βeta\nnested:\n  region: 東京\n  active: true\nreviews:\n  - outcome: approved\n    reviewer: Renée\n---\n\nBody is not JSON.\n",
          buildConcept
            "a/minimal"
            "---\ntype: Note\ntitle: Second\ncount: 2\n---\n\nAnother body.\n"
        ]
      expected =
        Aeson.toJSON
          [ Aeson.object
              [ "type" Aeson..= ("Signal" :: Text.Text),
                "title" Aeson..= ("東京 signal" :: Text.Text),
                "producerKey" Aeson..= ("custom" :: Text.Text),
                "labels" Aeson..= (["alpha", "βeta"] :: [Text.Text]),
                "nested"
                  Aeson..= Aeson.object
                    [ "region" Aeson..= ("東京" :: Text.Text),
                      "active" Aeson..= True
                    ],
                "reviews"
                  Aeson..= [ Aeson.object
                               [ "outcome" Aeson..= ("approved" :: Text.Text),
                                 "reviewer" Aeson..= ("Renée" :: Text.Text)
                               ]
                           ]
              ],
            Aeson.object
              [ "type" Aeson..= ("Note" :: Text.Text),
                "title" Aeson..= ("Second" :: Text.Text),
                "count" Aeson..= (2 :: Int)
              ]
          ]
      actual = conceptReportJson concepts
  unless (actual == expected) $
    putStrLn
      ( "unexpected okf concepts JSON report:\nexpected: "
          <> show expected
          <> "\nactual:   "
          <> show actual
      )
  pure (actual == expected)

-- | @okf concepts --type Policy@ over the shipped example. This is the
-- transcript @docs\/user\/cli.md@ documents, pinned so the documentation cannot
-- rot, exactly as 'testComputationsReportsExampleBundle' is.
testConceptsReportsExampleBundle :: IO Bool
testConceptsReportsExampleBundle =
  assertConceptReport
    "okf concepts examples/ddd-ordering --type Policy"
    ("examples" </> "ddd-ordering")
    []
    (filterConcepts [FieldEquals (TopLevelField "type") "Policy"])
    [ "policies/issue-invoice-on-order  Policy  Issue Invoice On Order",
      "policies/reserve-stock           Policy  Reserve Stock"
    ]

-- | The result that surprises people, pinned: @examples\/ddd-ordering@ has
-- twenty-two concepts and only three say @status: stable@ in frontmatter, so
-- those three are what @--where status=stable@ selects. Seeing eighteen more
-- rows here would mean OKF v0.2's "absent means stable" default had leaked into
-- a command that reports frontmatter and nothing else.
testConceptsDoesNotApplyStatusDefault :: IO Bool
testConceptsDoesNotApplyStatusDefault =
  assertConceptReport
    "okf concepts examples/ddd-ordering --where status=stable --show status"
    ("examples" </> "ddd-ordering")
    ["status"]
    (filterConcepts [FieldEquals (TopLevelField "status") "stable"])
    [ "aggregates/order           Aggregate             stable  Order",
      "computations/order-total   Attested Computation  stable  Order total for a placed order",
      "metrics/order-total-value  Metric                stable  Order total value"
    ]

-- | @okf concepts --where@ with inclusion, exclusion, and grouped conditions
-- over the fixture bundle, read from the strings a user types.
testConceptsWhereConditions :: IO Bool
testConceptsWhereConditions = do
  let fixture = "okf-core" </> "test" </> "fixtures" </> "concept-filters"
      selectWhere raws = filterConceptsWhere [] (whereConditions raws)
      alphaAndBeta =
        [ "requests/alpha  Improvement Request  accepted  Alpha",
          "requests/beta   Improvement Request  proposed  Beta"
        ]
  inclusion <-
    assertConceptReport
      "okf concepts --where 'status in [\"accepted\",\"proposed\"]' --show status"
      fixture
      ["status"]
      (selectWhere ["status in [\"accepted\",\"proposed\"]"])
      alphaAndBeta
  exclusion <-
    assertConceptReport
      "okf concepts --where 'status not in [\"completed\",\"rejected\"]' --show status"
      fixture
      ["status"]
      (selectWhere ["status not in [\"completed\",\"rejected\"]"])
      alphaAndBeta
  repeatedExclusion <-
    assertConceptReport
      "okf concepts --where status!=completed --where status!=rejected --show status"
      fixture
      ["status"]
      (selectWhere ["status!=completed", "status!=rejected"])
      alphaAndBeta
  legacyThenExclusion <-
    assertConceptReport
      "okf concepts --where status=accepted --where status=proposed --where status!=proposed"
      fixture
      []
      (selectWhere ["status=accepted", "status=proposed", "status!=proposed"])
      ["requests/alpha  Improvement Request  Alpha"]
  negation <-
    assertConceptReport
      "okf concepts --where '(not (status=\"completed\"))'"
      fixture
      []
      (selectWhere ["(not (status=\"completed\"))"])
      [ "notes/scratch   Note                 Scratch",
        "requests/alpha  Improvement Request  Alpha",
        "requests/beta   Improvement Request  Beta"
      ]
  reviews <-
    assertConceptReport
      "okf concepts --where 'reviews.outcome not in [\"changes-requested\"]'"
      fixture
      []
      (selectWhere ["reviews.outcome not in [\"changes-requested\"]"])
      ["requests/alpha  Improvement Request  Alpha"]
  contradiction <-
    assertConceptReport
      "okf concepts --where '(status=\"accepted\" and status=\"proposed\")'"
      fixture
      []
      (selectWhere ["(status=\"accepted\" and status=\"proposed\")"])
      []
  pure (and [inclusion, exclusion, repeatedExclusion, legacyThenExclusion, negation, reviews, contradiction])

-- | JSON rows for an expression selection are the complete stored frontmatter,
-- in walk order, with no status synthesized for a concept that has none.
testConceptsWhereJson :: IO Bool
testConceptsWhereJson =
  withRepositoryPath
    "okf concepts --where '(status=\"accepted\" or missing(status))' --json"
    ("okf-core" </> "test" </> "fixtures" </> "concept-filters")
    $ \bundleRoot -> do
      walked <- walkBundle bundleRoot
      case walked of
        Left bundleError -> do
          putStrLn ("failed to walk the concept-filter fixture: " <> show bundleError)
          pure False
        Right concepts -> do
          let selected = filterConceptsWhere [] (whereConditions ["(status=\"accepted\" or missing(status))"]) concepts
              rows = case conceptReportJson selected of
                Aeson.Array items -> toList items
                _ -> []
              field key = \case
                Aeson.Object fields -> KeyMap.lookup key fields
                _ -> Nothing
              titles = map (field "title") rows
              statuses = map (field "status") rows
              ok =
                titles == [Just (Aeson.String "Scratch"), Just (Aeson.String "Alpha")]
                  && statuses == [Nothing, Just (Aeson.String "accepted")]
                  && map (field "reviews") rows /= [Nothing, Nothing]
          unless ok $ putStrLn ("unexpected okf concepts --where JSON rows: " <> show rows)
          pure ok

-- | Profile preflight for a whole command line: legacy diagnostics keep their
-- wording and come first, then explicit conditions in flag order, each error
-- once, with a neutral message for a value that may be an exclusion.
testConceptsPredicateDiagnostics :: IO Bool
testConceptsPredicateDiagnostics =
  withRepositoryPath
    "okf concepts --profile concept-filters.dhall diagnostics"
    ("okf-core" </> "test" </> "fixtures" </> "profiles" </> "concept-filters.dhall")
    $ \descriptorPath -> do
      loaded <- loadProfileFile descriptorPath
      case loaded >>= first (Text.pack . show) . compileProfile of
        Left message -> do
          Text.IO.putStrLn ("failed to load the concept-filter profile: " <> message)
          pure False
        Right compiled -> do
          let diagnostics raws = conceptsProfileDiagnostics compiled [] (whereConditions raws) [] [] []
              statusAccepts = "status accepts: proposed, accepted, completed, rejected"
              checks =
                [ ( diagnostics ["status!=acepted"],
                    ["okf concepts: filter value acepted is outside the vocabulary for status\n" <> statusAccepts]
                  ),
                  ( diagnostics ["(missing(status) or not (status=\"acepted\"))"],
                    ["okf concepts: filter value acepted is outside the vocabulary for status\n" <> statusAccepts]
                  ),
                  ( diagnostics
                      [ "status=acepted",
                        "(statuz=\"x\" or status!=\"rejectd\")",
                        "status not in [\"rejectd\"]"
                      ],
                    [ "okf concepts: no concept can match status=acepted\n" <> statusAccepts,
                      "okf concepts: profile declares no frontmatter key named statuz",
                      "okf concepts: filter value rejectd is outside the vocabulary for status\n" <> statusAccepts
                    ]
                  ),
                  (diagnostics ["status in [\"accepted\",\"proposed\"]", "status!=completed"], [])
                ]
              failures = [(actual, expected) | (actual, expected) <- checks, actual /= expected]
          unless (null failures) $
            putStrLn ("unexpected okf concepts profile diagnostics: " <> show failures)
          pure (null failures)

-- | @okf concepts --show requestId --sort requestId@ over the concept-sorting
-- fixture: natural order puts IR-10 after IR-9, the concept with no ID comes
-- last, and the column widths are those of the rows in their new order.
testConceptsSortsRows :: IO Bool
testConceptsSortsRows = do
  let fixture = "okf-core" </> "test" </> "fixtures" </> "concept-sorting"
  ascending <-
    assertConceptReport
      "okf concepts --show requestId --sort requestId"
      fixture
      ["requestId"]
      (sortConcepts (parsedSortKeys ["requestId"]))
      [ "requests/e-one   Improvement Request  IR-1   One",
        "requests/b-two   Improvement Request  IR-2   Two",
        "requests/c-nine  Improvement Request  IR-9   Nine",
        "requests/a-ten   Improvement Request  IR-10  Ten",
        "requests/d-none  Improvement Request  -      None"
      ]
  tieBroken <-
    assertConceptReport
      "okf concepts --show priority --sort priority:desc --sort requestId"
      fixture
      ["priority"]
      (sortConcepts (parsedSortKeys ["priority:desc", "requestId"]))
      [ "requests/b-two   Improvement Request  10   Two",
        "requests/e-one   Improvement Request  2    One",
        "requests/a-ten   Improvement Request  2    Ten",
        "requests/c-nine  Improvement Request  1.5  Nine",
        "requests/d-none  Improvement Request  -    None"
      ]
  pure (ascending && tieBroken)

-- | JSON rows follow the sort too, and stay complete stored frontmatter: the
-- concept with no ID is last and still has no @requestId@ key.
testConceptsSortsJson :: IO Bool
testConceptsSortsJson =
  withRepositoryPath
    "okf concepts --sort requestId:desc --json"
    ("okf-core" </> "test" </> "fixtures" </> "concept-sorting")
    $ \bundleRoot -> do
      walked <- walkBundle bundleRoot
      case walked of
        Left bundleError -> do
          putStrLn ("failed to walk the concept-sorting fixture: " <> show bundleError)
          pure False
        Right concepts -> do
          let rows = case conceptReportJson (sortConcepts (parsedSortKeys ["requestId:desc"]) concepts) of
                Aeson.Array items -> toList items
                _ -> []
              field key = \case
                Aeson.Object fields -> KeyMap.lookup key fields
                _ -> Nothing
              ok =
                map (field "requestId") rows
                  == (Just . Aeson.String <$> ["IR-10", "IR-9", "IR-2", "IR-1"]) <> [Nothing]
                  && map (field "title") rows
                    == (Just . Aeson.String <$> ["Ten", "Nine", "Two", "One", "None"])
          unless ok $ putStrLn ("unexpected okf concepts --sort JSON rows: " <> show rows)
          pure ok

-- | A sort key the profile does not declare is reported after every filter
-- diagnostic, once; declared and OKF-owned keys pass.
testConceptsSortKeyDiagnostics :: IO Bool
testConceptsSortKeyDiagnostics =
  withRepositoryPath
    "okf concepts --profile concept-filters.dhall --sort diagnostics"
    ("okf-core" </> "test" </> "fixtures" </> "profiles" </> "concept-filters.dhall")
    $ \descriptorPath -> do
      loaded <- loadProfileFile descriptorPath
      case loaded >>= first (Text.pack . show) . compileProfile of
        Left message -> do
          Text.IO.putStrLn ("failed to load the concept-filter profile: " <> message)
          pure False
        Right compiled -> do
          let diagnostics conditions keys = conceptsProfileDiagnostics compiled [] (whereConditions conditions) [] [] (parsedSortKeys keys)
              checks =
                [ (diagnostics [] ["statuz"], ["okf concepts: profile declares no frontmatter key named statuz"]),
                  (diagnostics [] ["statuz", "statuz:desc"], ["okf concepts: profile declares no frontmatter key named statuz"]),
                  ( diagnostics ["status!=acepted"] ["statuz"],
                    [ "okf concepts: filter value acepted is outside the vocabulary for status\nstatus accepts: proposed, accepted, completed, rejected",
                      "okf concepts: profile declares no frontmatter key named statuz"
                    ]
                  ),
                  (diagnostics [] ["requestId:desc", "title", "reviews.outcome"], [])
                ]
              failures = [(actual, expected) | (actual, expected) <- checks, actual /= expected]
          unless (null failures) $
            putStrLn ("unexpected okf concepts sort-key diagnostics: " <> show failures)
          pure (null failures)

-- | Read @--sort@ arguments the way the parser does.
parsedSortKeys :: [Text.Text] -> [SortKey]
parsedSortKeys = map (either (error . show) id . parseSortKey)

-- | Read @--where@ arguments the way the parser does, failing loudly on a typo
-- in the test itself.
whereConditions :: [Text.Text] -> [WhereCondition]
whereConditions = map (either (error . show) id . parseWhereCondition)

-- | Assert the exact lines @okf concepts@ prints for a repository bundle, after
-- an optional selection over the walked concepts.
assertConceptReport ::
  String -> FilePath -> [Text.Text] -> ([Concept] -> [Concept]) -> [Text.Text] -> IO Bool
assertConceptReport label relativeBundle shown select expected =
  withRepositoryPath label relativeBundle $ \bundleRoot -> do
    walked <- walkBundle bundleRoot
    case walked of
      Left bundleError -> do
        putStrLn ("failed to walk " <> relativeBundle <> ": " <> show bundleError)
        pure False
      Right concepts -> do
        let actual = conceptReport shown (select concepts)
        unless (actual == expected) $
          putStrLn
            ( "unexpected okf concepts report for "
                <> label
                <> ":\n"
                <> unlines (map Text.unpack actual)
            )
        pure (actual == expected)

assertComputationReport :: FilePath -> [Text.Text] -> IO Bool
assertComputationReport relativeBundle expected =
  withRepositoryPath ("okf computations over " <> relativeBundle) relativeBundle $ \bundleRoot -> do
    walked <- walkBundle bundleRoot
    inventory <- walkBundleInventory bundleRoot
    version <- readBundleVersion bundleRoot
    case computationReportWith <$> version <*> inventory <*> walked of
      Left bundleError -> do
        putStrLn ("failed to walk " <> relativeBundle <> ": " <> show bundleError)
        pure False
      Right report -> do
        let actual = map Text.unwords (map Text.words report)
        unless (actual == expected) $
          putStrLn
            ( "unexpected okf computations report for "
                <> relativeBundle
                <> ":\n"
                <> unlines (map Text.unpack actual)
            )
        pure (actual == expected)

-- | Generated output can satisfy strict OKF authoring once a timestamp is
-- supplied, and the meta-profile's @optional@ classification for @timestamp@
-- does not turn into a strict-mode complaint when the key is present.
testProfileDocumentationStrictWithTimestamp :: IO Bool
testProfileDocumentationStrictWithTimestamp =
  withRepositoryPath2
    "stamped generated documentation satisfies strict authoring"
    ("docs" </> "profiles" </> "postgresql.dhall")
    ("docs" </> "profiles" </> "profile-documentation.dhall")
    $ \descriptor metaProfilePath -> do
      loaded <- loadProfileFile metaProfilePath
      temporaryDirectory <- getTemporaryDirectory
      scratch <- createTempDirectory temporaryDirectory "okf-cli-profile-doc-strict"
      bracket (pure scratch) removeDirectoryRecursive $ \root -> do
        let destination = root </> "stamped"
        runCommand
          ( Profile
              ( ProfileDocument
                  (exampleDocumentOptions descriptor destination (Just "2026-07-31T00:00:00Z") Nothing)
              )
          )
        walked <- walkBundle destination
        case (loaded, walked) of
          (Right spec, Right concepts) ->
            case compileProfile spec of
              Left definitionErrors -> do
                putStrLn ("meta-profile does not compile: " <> show definitionErrors)
                pure False
              Right compiled -> do
                let structuralErrors = validateBundle StrictAuthoring VersionUndeclared (bundleInventoryOfConcepts concepts) concepts
                    profileViolations = validateProfile StrictAuthoring compiled concepts
                unless (null structuralErrors) $
                  putStrLn ("stamped output is not strict-clean: " <> show structuralErrors)
                unless (null profileViolations) $
                  putStrLn ("stamped output deviates from the meta-profile under --strict: " <> show profileViolations)
                pure (null structuralErrors && null profileViolations)
          _ -> do
            putStrLn "failed to load the meta-profile or walk the stamped output"
            pure False

-- | A descriptor that lives in @okf-core@'s fixture tree, so it resolves only
-- inside the repository — see 'withRepositoryPath'.
profileFixture :: FilePath
profileFixture =
  "okf-core" </> "test" </> "fixtures" </> "profiles" </> "optional-fields.dhall"

-- | @okf profile document --out DIR --write@ writes a real bundle, generates
-- its index files, and is idempotent: the second run leaves every byte alone.
testProfileDocumentWritesBundle :: IO Bool
testProfileDocumentWritesBundle =
  withRepositoryPath "okf profile document --write writes a bundle" profileFixture $ \descriptorPath -> do
    temporaryDirectory <- getTemporaryDirectory
    root <- createTempDirectory temporaryDirectory "okf-cli-profile-document"
    bracket (pure root) removeDirectoryRecursive $ \scratch -> do
      let destination = scratch </> "bundle"
          options =
            ProfileDocumentOptions
              { registryRefs = [],
                export = Nothing,
                profilePath = Just descriptorPath,
                noLocal = False,
                outputPath = Just destination,
                write = True,
                timestamp = Nothing,
                generatedBy = Nothing,
                generatedAt = Nothing,
                okfVersion = Nothing
              }
      runCommand (Profile (ProfileDocument options))
      firstProfile <- Text.IO.readFile (destination </> "profile.md")
      typeWritten <- doesFileExist (destination </> "types" </> "decision-record.md")
      rootIndexWritten <- doesFileExist (destination </> "index.md")
      typeIndexWritten <- doesFileExist (destination </> "types" </> "index.md")
      -- Second run: same inputs, same destination, must change nothing.
      runCommand (Profile (ProfileDocument options))
      secondProfile <- Text.IO.readFile (destination </> "profile.md")
      walked <- walkBundle destination
      let walkedIds = case walked of
            Left _ -> []
            Right concepts -> map (renderConceptId . conceptIdOf) concepts
      -- Provenance must survive the whole write path, not merely the pure
      -- renderer: this is the frontmatter a user actually gets on disk.
      let carriesDefaultProvenance =
            Text.isInfixOf "generated:\n  by: process:okf-profile-document" firstProfile
      unless carriesDefaultProvenance $
        putStrLn ("written profile.md carries no default generated.by:\n" <> Text.unpack firstProfile)
      pure
        ( typeWritten
            && rootIndexWritten
            && typeIndexWritten
            && carriesDefaultProvenance
            && firstProfile == secondProfile
            && walkedIds == ["profile", "types/decision-record"]
        )

-- | @--okf-version@ must reach the destination's root index, so a generated
-- bundle can declare the format version it targets without a second command.
testProfileDocumentDeclaresOkfVersion :: IO Bool
testProfileDocumentDeclaresOkfVersion =
  withRepositoryPath "okf profile document --okf-version declares the version" profileFixture $ \descriptorPath -> do
    temporaryDirectory <- getTemporaryDirectory
    root <- createTempDirectory temporaryDirectory "okf-cli-profile-document-version"
    bracket (pure root) removeDirectoryRecursive $ \scratch -> do
      let destination = scratch </> "bundle"
      runCommand
        ( Profile
            (ProfileDocument (exampleDocumentOptions descriptorPath destination Nothing (Just "0.2")))
        )
      declared <- readBundleVersion destination
      let expected = Right (VersionDeclared version02) `asTypeOf` declared
          version02 = case parseOkfVersion "0.2" of
            Just parsed -> parsed
            Nothing -> error "0.2 must parse as an OKF version"
      unless (declared == expected) $
        putStrLn ("generated root index declares " <> show declared <> ", expected " <> show expected)
      let header = "---\nokf_version: \"0.2\"\ntitle: 'Existing documentation' # keep\nx-extensions: { original: 'yes' }\n---\n"
      Text.IO.writeFile (destination </> "index.md") header
      runCommand
        ( Profile
            (ProfileDocument (exampleDocumentOptions descriptorPath destination Nothing Nothing))
        )
      preserved <- readBundleVersion destination
      unless (preserved == declared) $
        putStrLn ("regenerating without --okf-version changed the declaration to " <> show preserved)
      regenerated <- Text.IO.readFile (destination </> "index.md")
      pure (declared == expected && preserved == declared && header `Text.isPrefixOf` regenerated)

testComputationLocator :: IO Bool
testComputationLocator = withSystemTempDirectory "okf-computation-v03" $ \root -> do
  let fixture = root </> "metrics" </> "measure.md"
      asset = root </> "metrics" </> "sanctioned.sql"
      useBody extra markdown =
        Text.IO.writeFile fixture ("---\ntype: Attested Computation\n" <> extra <> "---\n" <> markdown)
      run args = captureStdout (captureHandle stderr (try @ExitCode (withArgs args runCli)))
      inspect = run ["show", root, "metrics/measure", "--computation"]
      oneFence = "### Computation\n\n    SELECT 'indent';\n\n~~~sql\nSELECT 'first';\n~~~\n"
      twoFences = oneFence <> "\n```sql\nSELECT 'other';\n```\n"
      single = "runtime: postgres\nparameters: { name: id, type: uuid }\nattester: { resource: /checker.py }\n"
  createDirectoryIfMissing True (root </> "metrics")
  Text.IO.writeFile asset "SELECT 'file';\n"
  useBody ("computation: sanctioned.sql\n" <> single) twoFences
  ((file, _), fileOutput) <- inspect
  removeFile asset
  ((missing, fileError), _) <- inspect
  createDirectoryIfMissing True asset
  ((directory, _), directoryOutput) <- inspect
  sources <- forM ["", "computation: null\n", "computation: ''\n", "computation: []\n"] $ \emptyValue -> do
    useBody (emptyValue <> single) twoFences
    inspect
  let rejectedMarkdown =
        [ "### Computation\n\n    SELECT 'indent';\n",
          "Computation\n-----------\n\n```sql\nSELECT 1;\n```\n",
          "### Computation\n\n### Next section\n\n```sql\nSELECT 2;\n```\n"
        ]
  rejected <- forM rejectedMarkdown $ \markdown -> do
    useBody single markdown
    inspect
  useBody "computation: ../../outside.sql\n" oneFence
  ((escaped, _), outsideOutput) <- inspect
  useBody "parameters: { name: missingType }\n" oneFence
  ((validation, advice), _) <- run ["validate", root]
  ((listing, _), computationOutput) <- run ["computations", root]
  useBody single twoFences
  ((complete, _), completeOutput) <- run ["computations", root]
  ((strictResult, strictErrors), _) <- run ["validate", root, "--strict"]
  let passed =
        file == Right ()
          && fileOutput == "SELECT 'file';\n"
          && missing == Left (ExitFailure 1)
          && "sanctioned.sql" `Text.isInfixOf` fileError
          && directory == Left (ExitFailure 1)
          && Text.null directoryOutput
          && all (\((status, _), output) -> status == Right () && output == "SELECT 'first';\n") sources
          && all (\((status, _), output) -> status == Left (ExitFailure 1) && Text.null output) rejected
          && escaped == Left (ExitFailure 1)
          && Text.null outsideOutput
          && validation == Right ()
          && "parameters entry 0 is missing type" `Text.isInfixOf` advice
          && listing == Right ()
          && "incomplete: missing runtime, attester" `Text.isInfixOf` computationOutput
          && complete == Right ()
          && all (`Text.isInfixOf` completeOutput) ["metrics/measure", "id (uuid, optional)", "eligible definition (run not checked)"]
          && strictResult == Left (ExitFailure 1)
          && "2 code blocks" `Text.isInfixOf` strictErrors
  unless passed $ print (fileOutput, fileError, sources, rejected, advice, computationOutput, completeOutput, strictErrors)
  pure passed

testTrustAndLifecycle :: IO Bool
testTrustAndLifecycle = withSystemTempDirectory "okf-trust-v03" $ \root -> do
  let run args = captureStdout (captureHandle stderr (try @ExitCode (withArgs args runCli)))
      doc name metadata =
        Text.IO.writeFile (root </> name <> ".md") ("---\ntype: Metric\n" <> metadata <> "---\n# Metric\n")
  doc "prior" "generated: { by: human:change, at: 2026-11-30T12:00:00Z }\nverified: { by: human:review, at: 2026-11-30T12:30:00+01:00 }\nstale_after: [soon]\n"
  doc "unknown" "generated: { by: human:change }\nverified: { by: human:review, at: 2026-11-30 }\n"
  doc "old" "status: deprecated\nsuperseded_by: /next.md\n"
  doc "next" "status: stable\nsuperseded_by: /wrong.md\n"
  doc "retired" "status: deprecated\n"
  doc "first-cycle" "status: deprecated\nsuperseded_by: second-cycle.md\n"
  doc "second-cycle" "status: deprecated\nsuperseded_by: first-cycle.md\n"
  doc "external" "status: deprecated\nsuperseded_by: 'file:///private/missing.md'\n"
  doc "house" "status: Accepted\n"
  ((trust, trustWarnings), trustOutput) <- run ["trust", root]
  ((shown, _), showOutput) <- run ["show", root, "prior"]
  ((unknown, unknownWarnings), unknownOutput) <- run ["show", root, "unknown"]
  ((latest, warnings), latestOutput) <- run ["concepts", root, "--current", "--where", "status=deprecated"]
  ((raw, _), rawOutput) <- run ["concepts", root, "--where", "status=Accepted"]
  ((currentHouse, _), houseOutput) <- run ["concepts", root, "--current", "--where", "status=Accepted"]
  ((retired, _), retiredOutput) <- run ["show", root, "retired"]
  let passed =
        all (== Right ()) [trust, shown, unknown, latest, raw, currentHouse, retired]
          && any (\line -> all (`Text.isInfixOf` line) ["prior", "unverified", "unparseable stale_after"]) (Text.lines trustOutput)
          && all (`Text.isInfixOf` showOutput) ["trust: unverified", "verified before the last change", "stale_after: [\"soon\"] (unparseable)"]
          && "trust: unverified" `Text.isInfixOf` unknownOutput
          && all ("missing or malformed generated.at" `Text.isInfixOf`) [trustWarnings, unknownWarnings]
          && map (take 1 . Text.words) (Text.lines latestOutput) == [["next"]]
          && all (`Text.isInfixOf` warnings) ["replacement cycle", "no in-bundle replacement"]
          && "house" `Text.isInfixOf` rawOutput
          && Text.null houseOutput
          && "status: deprecated" `Text.isInfixOf` retiredOutput
  unless passed $ print (trustOutput, trustWarnings, showOutput, unknownWarnings, latestOutput, warnings, rawOutput, houseOutput)
  pure passed

testMixedBundleValidation :: IO Bool
testMixedBundleValidation = withSystemTempDirectory "okf-cli-v03" $ \root -> do
  let run args = captureStdout (captureHandle stderr (try @ExitCode (withArgs args runCli)))
      validate = run ["validate", root]
      concept = "---\ntype: Unfamiliar\ntags: single,tag\n---\n# Concept\n"
      rootHeader = "---\nokf_version: '0.3'\n---\n"
  createDirectoryIfMissing True (root </> "nested")
  createDirectoryIfMissing True (root </> ".hidden")
  Text.IO.writeFile (root </> "knowledge.md") concept
  Text.IO.writeFile (root </> ".hidden" </> "hidden.md") concept
  Text.IO.writeFile (root </> "README.md") "# README\n"
  Text.IO.writeFile (root </> "SKILL.md") "---\nname: helper\n---\n# Instructions\n"
  Text.IO.writeFile (root </> "image.png") "asset"
  Text.IO.writeFile (root </> "log.md") "# Log\n\n## 2026-11-30\n- A plain prose entry.\n"
  Text.IO.writeFile (root </> "index.md") (rootHeader <> "# Knowledge\n")
  Text.IO.writeFile (root </> "nested" </> "index.md") "# Nested\n"
  ((valid, advice), summary) <- validate
  ((graph, _), graphOutput) <- run ["graph", root]
  Text.IO.writeFile (root </> "nested" </> "index.md") ""
  Text.IO.writeFile (root </> "index.md") rootHeader
  ((headingless, emptyErrors), _) <- validate
  Text.IO.writeFile (root </> "index.md") (rootHeader <> "# Knowledge\n")
  Text.IO.writeFile (root </> "nested" </> "index.md") ("---\ntype: Reserved\n---\n# Nested\n")
  ((nested, nestedErrors), _) <- validate
  Text.IO.writeFile (root </> "nested" </> "index.md") "# Nested\n"
  Text.IO.writeFile (root </> "log.md") "---\ntype: Reserved\n---\n# Log\n"
  ((withHeader, logErrors), _) <- validate
  Text.IO.writeFile (root </> "log.md") "# Log\n\n## 2026-02-30\n- Entry.\n"
  ((badDate, dateErrors), _) <- validate
  Text.IO.writeFile (root </> "broken.md") "---\nextra: [\n---\n"
  ((malformed, yamlErrors), _) <- validate
  let passed =
        valid == Right ()
          && "OK: 1 concepts (okf_version 0.3)" `Text.isInfixOf` summary
          && all (`Text.isInfixOf` advice) ["README.md", "SKILL.md", "skipped Markdown"]
          && graph == Right ()
          && "knowledge" `Text.isInfixOf` graphOutput
          && not (any (`Text.isInfixOf` graphOutput) ["README", "SKILL", "hidden"])
          && headingless == Left (ExitFailure 1)
          && all (`Text.isInfixOf` emptyErrors) ["index.md must contain a section heading", "nested/index.md"]
          && nested == Left (ExitFailure 1)
          && "nested/index.md: a nested index.md must not have YAML frontmatter" `Text.isInfixOf` nestedErrors
          && withHeader == Left (ExitFailure 1)
          && "log.md must not have YAML frontmatter" `Text.isInfixOf` logErrors
          && badDate == Left (ExitFailure 1)
          && "log.md: log date heading is not YYYY-MM-DD: 2026-02-30" `Text.isInfixOf` dateErrors
          && malformed == Left (ExitFailure 1)
          && "broken.md: invalid YAML frontmatter" `Text.isInfixOf` yamlErrors
  unless passed $ print (valid, advice, summary, graph, graphOutput, emptyErrors, nestedErrors, logErrors, dateErrors, yamlErrors)
  pure passed

testLogAddWritesFile :: IO Bool
testLogAddWritesFile = do
  temporaryDirectory <- getTemporaryDirectory
  root <- createTempDirectory temporaryDirectory "okf-cli-log-add"
  createDirectoryIfMissing True (root </> "tables")
  Text.IO.writeFile
    (root </> "tables" </> "users.md")
    ( Text.unlines
        [ "---",
          "type: Table",
          "timestamp: 2026-06-23T10:00:00Z",
          "---",
          "",
          "# Users"
        ]
    )
  runCommand
    ( Log
        LogOptions
          { bundlePath = Just root,
            checkStale = False,
            sinceRef = Nothing,
            logSub =
              LogAdd
                LogAddOptions
                  { conceptId = Just "tables/users",
                    kind = "Update",
                    message = "Refreshed schema",
                    date = Just "2026-06-23",
                    preview = False
                  }
          }
    )
  written <- Text.IO.readFile (root </> "tables" </> "log.md")
  -- A concept addition must keep selecting its directory log, preserving both
  -- existing nested history and the independent root log.
  let rootLog = "# Root Log\n\nRoot-only provenance.\n"
      nestedLog = "# Tables Log\n\n## 2026-06-22\n\nNested adoption evidence.\n\n- **Adoption**: Keep `column_name`.\n"
  Text.IO.writeFile (root </> "log.md") rootLog
  Text.IO.writeFile (root </> "tables" </> "log.md") nestedLog
  runLogAdd root (LogAddOptions (Just "tables/users") "Update" "Nested update" (Just "2026-06-23") False)
  nestedAfter <- Text.IO.readFile (root </> "tables" </> "log.md")
  rootAfter <- Text.IO.readFile (root </> "log.md")
  removeDirectoryRecursive root
  pure
    ( "## 2026-06-23" `Text.isInfixOf` written
        && "* **Update**: Refreshed schema" `Text.isInfixOf` written
        && rootAfter == rootLog
        && nestedAfter == Text.replace "## 2026-06-22" "## 2026-06-23\n* **Update**: Nested update\n\n## 2026-06-22" nestedLog
    )

-- Compare persisted UTF-8 bytes, including local history that exists only in
-- the working tree. Each expected result differs by exactly one insertion.
testLogAddPreservesHistory :: IO Bool
testLogAddPreservesHistory = do
  temp <- getTemporaryDirectory
  bracket (createTempDirectory temp "okf-cli-log-preserve") removeDirectoryRecursive $ \root -> do
    let prefix = "# Bundle Update Log\n\nIntro: 東京.\n\n"
        heading = "## 2026-11-06\n"
        history = "\nAdopted guides; retain this provenance.\n\n| Original | Retained |\n| --- | --- |\n| old-guide.md | guide.md |\n\n- **Adoption**: Keep `guide_name` and [guide](guide.md), escaped \\_text\\_.\n\n```md\n## 2099-01-01\n```\n\n> ## 2098-01-01\n\n<!--\n## 2097-01-01\n-->\n\n- Final entry without a newline."
        original = prefix <> heading <> history
        bullet = "* **Update**: Add one entry"
        cases =
          [ ("same day", "2026-11-06", original, prefix <> heading <> "\n" <> bullet <> "\n\n" <> history),
            ("newest day", "2026-11-07", original, prefix <> "## 2026-11-07\n" <> bullet <> "\n\n" <> heading <> history),
            ("oldest day", "2026-11-05", original, original <> "\n\n## 2026-11-05\n" <> bullet <> "\n"),
            ("middle day", "2026-11-07", prefix <> "## 2026-11-08\n- Later.\n\n" <> heading <> history, prefix <> "## 2026-11-08\n- Later.\n\n## 2026-11-07\n" <> bullet <> "\n\n" <> heading <> history),
            ("setext day", "2026-11-06", prefix <> "2026-11-06\n----------\n" <> history, prefix <> "2026-11-06\n----------\n\n" <> bullet <> "\n" <> history),
            ("title only", "2026-11-06", "# Log\n", "# Log\n\n## 2026-11-06\n" <> bullet <> "\n")
          ]
        encode = Text.Encoding.encodeUtf8
        run day = try @ExitCode (runLogAdd root (LogAddOptions Nothing "Update" "Add one entry" (Just day) False))
    preserved <- forM [(label, day, convert before, convert after) | convert <- [id, Text.replace "\n" "\r\n"], (label, day, before, after) <- cases] $ \(label, day, before, expected) -> do
      Bytes.writeFile (root </> "log.md") (encode before)
      outcome <- run day
      actual <- Bytes.readFile (root </> "log.md")
      let passed = outcome == Right () && actual == encode expected
      unless passed (putStrLn ("log preservation failed: " <> label <> "\n" <> show actual))
      pure passed
    refused <- forM
      [ "# Log\n\n## invalid\n- Keep.\n",
        "# Log\n\n## 2026-11-06\n- Keep.\n\n## 2026-11-06\n- Duplicate.\n",
        "# Log\n\n## 2026-11-05\n- Older.\n\n## 2026-11-06\n- Newer.\n",
        "# Log\n\n# Another title\n",
        "# Log\r\r## 2026-11-06\r- Keep.",
        "# Log\n\n## 2026-11-06\n- Keep.\n\n```\nUnclosed fence",
        "# Log\n\n## 2026-11-06\n- Keep.\n\n<!-- unclosed HTML",
        Bytes.pack [255, 254, 128]
      ]
      $ \before -> do
        Bytes.writeFile (root </> "log.md") before
        outcome <- run "2026-11-05"
        actual <- Bytes.readFile (root </> "log.md")
        pure (outcome == Left (ExitFailure 1) && actual == before)
    invalidDates <- forM ["2026-02-30", "yesterday"] $ \day -> do
      Bytes.writeFile (root </> "log.md") (encode original)
      outcome <- run day
      actual <- Bytes.readFile (root </> "log.md")
      pure (outcome == Left (ExitFailure 1) && actual == encode original)
    missingResult <- try @ExitCode (runLogAdd (root </> "missing") (LogAddOptions Nothing "Update" "Add one entry" (Just "2026-02-30") False))
    missingCreated <- doesDirectoryExist (root </> "missing")
    let referenceHistory = original <> "\n\n[source]: guide.md\n"
        referenceExpected = prefix <> "## 2026-11-07\n* **Update**: See [guide][source].\n\n" <> heading <> history <> "\n\n[source]: guide.md\n"
    Bytes.writeFile (root </> "log.md") (encode referenceHistory)
    referenceResult <- try @ExitCode (runLogAdd root (LogAddOptions Nothing "Update" "See [guide][source]." (Just "2026-11-07") False))
    referenceAfter <- Bytes.readFile (root </> "log.md")
    pure (and preserved && and refused && and invalidDates && missingResult == Left (ExitFailure 1) && not missingCreated && referenceResult == Right () && referenceAfter == encode referenceExpected)

-- Exercise the actual command parser and compare a patch applied by Git with
-- the normal writer. Snapshot directories as well as file bytes before Git or
-- the writer runs, so preview cannot quietly create an absent log directory.
testLogAddPreview :: IO Bool
testLogAddPreview = do
  temp <- getTemporaryDirectory
  bracket (createTempDirectory temp "okf-cli-log-preview" >>= canonicalizePath) removeDirectoryRecursive $ \scratch -> do
    let mixed = "# Log\n\nAdopted guides: 東京.\n\n| Original | Retained |\n| --- | --- |\n| old.md | guide.md |\n\n## 2026-11-06\n\n- **Adoption**: Keep `guide_name`, [guide](guide.md), and \\_text\\_."
        cases =
          [ ("root", Nothing, "log.md", Just mixed, "2026-11-07"),
            ("same-day", Nothing, "log.md", Just mixed, "2026-11-06"),
            ("oldest", Nothing, "log.md", Just mixed, "2026-11-05"),
            ("crlf", Nothing, "log.md", Just (Text.replace "\n" "\r\n" mixed), "2026-11-05"),
            ("nested", Just "tables/deep/users", "tables/deep/log.md", Just mixed, "2026-11-07"),
            ("new-log", Just "tables/deep/users", "tables/deep/log.md", Nothing, "2026-11-07"),
            ("new-directory", Just "absent/deep/users", "absent/deep/log.md", Nothing, "2026-11-07"),
            ("new-root", Nothing, "log.md", Nothing, "2026-11-07")
          ]
        run args = captureStdout (captureHandle stderr (try @ExitCode (withArgs args runCli)))
        snapshot root = do
          let walk relative = do
                names <- List.sort <$> listDirectory (root </> relative)
                fmap concat . forM names $ \name -> do
                  let path = relative </> name
                  directory <- doesDirectoryExist (root </> path)
                  if directory
                    then ((path, Nothing) :) <$> walk path
                    else do
                      bytes <- Bytes.readFile (root </> path)
                      pure [(path, Just bytes)]
          walk ""
    previews <- forM cases $ \(label, selectedConcept, target, original, day) -> do
      let root = scratch </> label
          targetPath = root </> target
          args = ["log", "add", root] <> maybe [] (pure . Text.unpack) selectedConcept <> ["-m", "Reviewed update: 東京", "--date", day]
      createDirectoryIfMissing True (root </> "tables/deep")
      Text.IO.writeFile (root </> "index.md") "---\nokf_version: '0.2'\n---\n\n# Bundle\n"
      Text.IO.writeFile (root </> "tables/deep/users.md") "---\ntype: Table\n---\n\n# Users\n"
      traverse_ (\text -> Text.IO.writeFile targetPath text) original
      before <- snapshot root
      ((previewResult, _), patch) <- run (args <> ["--preview"])
      after <- snapshot root
      -- Apply the emitted diff, retaining CRs and no-final-newline markers.
      (patchResult, _, patchError) <- withCurrentDirectory root (readProcessWithExitCode "git" ["apply", "--unsafe-paths", "-p0", "-"] (Text.unpack patch))
      patchedExists <- doesFileExist targetPath
      patched <- if patchedExists then Bytes.readFile targetPath else pure ""
      case original of
        Just text -> Bytes.writeFile targetPath (Text.Encoding.encodeUtf8 text)
        Nothing -> whenFileExists targetPath (removeFile targetPath)
      ((writeResult, _), _) <- run args
      written <- Bytes.readFile targetPath
      let passed =
            previewResult == Right ()
              && before == after
              && patchResult == ExitSuccess
              && writeResult == Right ()
              && patched == written
              && Text.pack targetPath `Text.isInfixOf` patch
              && "+* **Update**: Reviewed update: 東京" `Text.isInfixOf` patch
              && (maybe False (const True) original || "--- /dev/null\n" `Text.isPrefixOf` patch)
      unless passed (putStrLn ("log preview failed: " <> label <> "\n" <> Text.unpack patch <> patchError))
      pure passed
    let root = scratch </> "errors"
        baseArgs = ["log", "add", root, "-m", "Update", "--date", "2026-11-07"]
        badCases =
          [ ("# Log\n", ["log", "add", root, "-m", "Update", "--date", "2026-02-30"]),
            ("# Log\n", ["log", "add", root, "../escape", "-m", "Update"]),
            ("# Log\n", ["log", "add", root, "--preview"]),
            ("# Log\n", ["log", "add", root, "-m", "first\n\n* second"]),
            ("# Log\n\n## invalid\n- Keep.\n", baseArgs),
            (Bytes.pack [255, 254, 128], baseArgs)
          ]
    createDirectoryIfMissing True root
    errors <- forM badCases $ \(bytes, args) -> do
      Bytes.writeFile (root </> "log.md") bytes
      before <- snapshot root
      ((normalResult, normalError), _) <- run (filter (/= "--preview") args)
      ((previewResult, previewError), output) <- run (args <> ["--preview" | "--preview" `notElem` args])
      after <- snapshot root
      pure (normalResult == Left (ExitFailure 1) && previewResult == normalResult && previewError == normalError && Text.null output && before == after)
    -- A root that does not exist must remain absent, including its parents.
    before <- snapshot scratch
    ((absentResult, _), _) <- run ["log", "add", scratch </> "missing/child", "--preview", "-m", "New root", "--date", "2026-11-07"]
    after <- snapshot scratch
    let documentedHelp = case execParserPure defaultPrefs parserInfo ["log", "add", "--help"] of
          Failure failure ->
            let (helpText, code) = renderFailure failure "okf"
                normalized = Text.unwords (Text.words (Text.pack helpText))
             in code == ExitSuccess
                  && "--preview" `Text.isInfixOf` normalized
                  && "okf log add BUNDLE --preview -m 'Refreshed schema' --date 2026-06-23" `Text.isInfixOf` normalized
          _ -> False
    pure (and previews && and errors && absentResult == Right () && before == after && documentedHelp)
  where
    whenFileExists path action = do
      exists <- doesFileExist path
      if exists then action else pure ()

-- | Discovery stays sorted and duplicate-free across repeated roots, an empty
-- search is successful, and JSON metadata failure leaves a path-only entry.
testBundleDiscoveryListing :: IO Bool
testBundleDiscoveryListing = do
  temporaryDirectory <- getTemporaryDirectory
  originalRoots <- lookupEnv bundleSearchRootsEnvVar
  bracket
    (createTempDirectory temporaryDirectory "okf-cli-bundle-discovery")
    ( \root -> do
        setMaybeEnv bundleSearchRootsEnvVar originalRoots
        removeDirectoryRecursive root
    )
    ( \root -> do
        setEnv bundleSearchRootsEnvVar root
        BundleDiscovery {bundlePaths = emptyPaths} <- discoverAvailableBundles

        let plain = root </> "a-plain"
            invalid = root </> "m-invalid"
            handled = root </> "z-handled"
        traverse_ (createDirectoryIfMissing True) [plain, invalid, handled]
        Text.IO.writeFile (plain </> "index.md") "# Plain\n"
        Text.IO.writeFile (invalid </> "index.md") "# Invalid\n"
        Text.IO.writeFile (invalid </> "broken.md") "---\ntype: Broken\n"
        Text.IO.writeFile
          (handled </> "decision.md")
          "---\ntype: Decision\ndocId: ADR-2\nrelatedId: BUG-3\nlegacy: ADR-007\n---\n\n# Decision\n"

        setEnv bundleSearchRootsEnvVar (root <> ":" <> root)
        BundleDiscovery {searchRoots, bundlePaths} <- discoverAvailableBundles
        entries <- traverse enrich bundlePaths
        let expectedPaths = [plain, invalid, handled]
            expectedJson =
              Aeson.toJSON
                [ Aeson.object ["path" Aeson..= plain],
                  Aeson.object ["path" Aeson..= invalid],
                  Aeson.object
                    [ "path" Aeson..= handled,
                      "idPrefixes" Aeson..= (["ADR", "BUG"] :: [Text.Text])
                    ]
                ]
            actualJson = bundleListJson entries
            passed =
              null emptyPaths
                && searchRoots == [root, root]
                && bundlePaths == expectedPaths
                && actualJson == expectedJson
        unless passed $
          putStrLn
            ( "bundle discovery listing mismatch:\npaths: "
                <> show bundlePaths
                <> "\nentries: "
                <> show actualJson
            )
        pure passed
    )
  where
    enrich path = do
      walked <- walkBundle path
      pure (path, either (const []) observedIdPrefixes walked)
    setMaybeEnv key = \case
      Nothing -> unsetEnv key
      Just envValue -> setEnv key envValue

testProfileDiscoveryListing :: IO Bool
testProfileDiscoveryListing =
  withRepositoryPath "profile discovery listing" ("docs" </> "profiles") $ \profileRoot -> do
    absoluteRoot <- makeAbsolute profileRoot
    originalRoots <- lookupEnv profileSearchRootsEnvVar
    bracket
      (setEnv profileSearchRootsEnvVar (absoluteRoot <> ":" <> absoluteRoot))
      (\() -> setMaybeEnv profileSearchRootsEnvVar originalRoots)
      ( \() -> do
          ProfileDiscovery {searchRoots, descriptorPaths} <- discoverAvailableProfiles
          let expectedPaths =
                [ absoluteRoot </> "okf-v0-2.dhall",
                  absoluteRoot </> "okf-v0-3.dhall",
                  absoluteRoot </> "postgresql.dhall",
                  absoluteRoot </> "profile-documentation.dhall"
                ]
              passed =
                searchRoots == [absoluteRoot, absoluteRoot]
                  && descriptorPaths == expectedPaths
          unless passed $
            putStrLn
              ( "profile discovery listing mismatch:\nroots: "
                  <> show searchRoots
                  <> "\npaths: "
                  <> show descriptorPaths
              )
          pure passed
      )
  where
    setMaybeEnv key = \case
      Nothing -> unsetEnv key
      Just envValue -> setEnv key envValue

-- | The profile picker preserves ADR 2's exact 1 / 2 / 130 exits, while an
-- explicit path returns even with a deliberately unavailable configuration.
testProfilePickerExitCodes :: IO Bool
testProfilePickerExitCodes =
  withRepositoryPath "profile picker exits" ("docs" </> "profiles" </> "postgresql.dhall") $ \descriptor -> do
    absoluteDescriptor <- makeAbsolute descriptor
    temporaryDirectory <- getTemporaryDirectory
    originalRoots <- lookupEnv profileSearchRootsEnvVar
    bracket
      (createTempDirectory temporaryDirectory "okf-cli-profile-picker")
      ( \root -> do
          setMaybeEnv profileSearchRootsEnvVar originalRoots
          removeDirectoryRecursive root
      )
      ( \root -> do
          setEnv profileSearchRootsEnvVar root
          let unavailable = FzfConfig "fzf" False False False False
              pickerReady binary = FzfConfig binary True True False False
          explicit <- resolveProfilePathWith unavailable (Just absoluteDescriptor)
          unavailableExit <- try @ExitCode (resolveProfilePathWith unavailable Nothing)
          noCandidatesExit <- try @ExitCode (resolveProfilePathWith (pickerReady "/usr/bin/false") Nothing)

          let localDescriptor = root </> "postgresql.dhall"
              fakeFzf = root </> "fzf-cancel"
          Text.IO.writeFile localDescriptor (Text.pack absoluteDescriptor <> "\n")
          Text.IO.writeFile fakeFzf "#!/bin/sh\n/bin/cat >/dev/null\nexit 130\n"
          permissions <- getPermissions fakeFzf
          setPermissions fakeFzf permissions {executable = True}
          cancelledExit <- try @ExitCode (resolveProfilePathWith (pickerReady fakeFzf) Nothing)

          pure
            ( explicit == absoluteDescriptor
                && unavailableExit == Left (ExitFailure 2)
                && noCandidatesExit == Left (ExitFailure 1)
                && cancelledExit == Left (ExitFailure 130)
            )
      )
  where
    setMaybeEnv key = \case
      Nothing -> unsetEnv key
      Just envValue -> setEnv key envValue

testEffectiveProfileSources :: IO Bool
testEffectiveProfileSources =
  withRepositoryPath "effective profile sources" ("docs" </> "profiles") $ \profileRoot -> do
    absoluteRoot <- makeAbsolute profileRoot
    originalRoots <- lookupEnv profileSearchRootsEnvVar
    bracket
      (setEnv profileSearchRootsEnvVar absoluteRoot)
      (\() -> setMaybeEnv profileSearchRootsEnvVar originalRoots)
      ( \() -> do
          effective <- resolveEffectiveProfileSources ["registry"] False
          registryOnly <- resolveEffectiveProfileSources ["registry"] True
          pure $
            case (effective, registryOnly) of
              ( ResolvedProfileSource (RegistrySource "registry" _) RegistryFlagOrigin : discovered,
                [ResolvedProfileSource (RegistrySource "registry" _) RegistryFlagOrigin]
                ) ->
                  map (\ResolvedProfileSource {resolvedSource = source} -> source) discovered
                    == [ DescriptorSource (absoluteRoot </> "okf-v0-2.dhall"),
                         DescriptorSource (absoluteRoot </> "okf-v0-3.dhall"),
                         DescriptorSource (absoluteRoot </> "postgresql.dhall"),
                         DescriptorSource (absoluteRoot </> "profile-documentation.dhall")
                       ]
                    && all
                      (\ResolvedProfileSource {sourceOrigin} -> sourceOrigin == ProfileDiscoveryOrigin [absoluteRoot])
                      discovered
              _ -> False
      )
  where
    setMaybeEnv key = \case
      Nothing -> unsetEnv key
      Just envValue -> setEnv key envValue

-- | Three concepts written in alphabetical order and stamped with mtimes that
-- disagree with it, so the modification-time ordering can only come from the
-- filesystem. A fourth concept has no file at all: it must land last under
-- --sort modified instead of aborting the walk, and take its alphabetical place
-- under --sort id, where no file is consulted.
testConceptMenuOrdering :: IO Bool
testConceptMenuOrdering = do
  temporaryDirectory <- getTemporaryDirectory
  root <- createTempDirectory temporaryDirectory "okf-cli-concept-order"
  createDirectoryIfMissing True (root </> "tables")
  let write name = Text.IO.writeFile (root </> "tables" </> (name <> ".md")) (conceptSource name)
      conceptSource name =
        Text.unlines ["---", "type: Table", "---", "", "# " <> Text.pack name]
      stamp name day =
        setModificationTime
          (root </> "tables" </> (name <> ".md"))
          (UTCTime (fromGregorian 2026 6 day) 0)
  mapM_ write ["alpha", "beta", "gamma"]
  stamp "alpha" 1
  stamp "beta" 20
  stamp "gamma" 10
  walked <- walkBundle root
  (byTime, byId) <- case walked of
    Left _ -> pure ([], [])
    Right walkedConcepts -> do
      -- Appended rather than inserted in ID order, so sorting by ID has to move
      -- it and cannot pass by leaving the input alone.
      let concepts = walkedConcepts <> [buildConcept "tables/delta" "---\ntype: Table\n---\n\n# delta\n"]
      recent <- orderConcepts ByModifiedTime root concepts
      alphabetical <- orderConcepts ByConceptId root concepts
      pure (map conceptIdText recent, map conceptIdText alphabetical)
  removeDirectoryRecursive root
  pure
    ( byTime == ["tables/beta", "tables/gamma", "tables/alpha", "tables/delta"]
        && byId == ["tables/alpha", "tables/beta", "tables/delta", "tables/gamma"]
    )
  where
    conceptIdText = renderConceptId . conceptIdOf

testConfigDefaults :: IO Bool
testConfigDefaults =
  withIsolatedConfigEnv "okf-cli-config-defaults" $ do
    configSource <- findConfigSource
    loaded <- loadOkfConfig
    pure (configSource == SourceDefaults && loaded == Right (defaultOkfConfig, SourceDefaults))

testConfigProjectPrecedence :: IO Bool
testConfigProjectPrecedence =
  withIsolatedConfigEnv "okf-cli-config-project" $ do
    projectPath <- projectConfigPath
    Text.IO.writeFile projectPath exampleConfigText
    configSource <- findConfigSource
    loaded <- loadOkfConfig
    pure (configSource == SourceProject projectPath && loaded == Right (defaultOkfConfig, SourceProject projectPath))

testConfigEnvPrecedence :: IO Bool
testConfigEnvPrecedence =
  withIsolatedConfigEnv "okf-cli-config-env" $ do
    projectPath <- projectConfigPath
    Text.IO.writeFile projectPath exampleConfigText
    envPath <- (</> "env-config.dhall") <$> getCurrentDirectory
    Text.IO.writeFile envPath exampleConfigText
    setEnv okfConfigEnvVar envPath
    configSource <- findConfigSource
    loaded <- loadOkfConfig
    pure (configSource == SourceEnv envPath && loaded == Right (defaultOkfConfig, SourceEnv envPath))

-- | A config file written for okf 0.2.0.0 has no @profiles@ field. It must
-- still load, with the built-in default registry filled in — otherwise adding a
-- field to the record would break every existing config file.
testConfigLegacyWithoutProfiles :: IO Bool
testConfigLegacyWithoutProfiles =
  withIsolatedConfigEnv "okf-cli-config-legacy" $ do
    projectPath <- projectConfigPath
    Text.IO.writeFile projectPath legacyConfigText
    loaded <- loadOkfConfig
    pure (loaded == Right (configWithMappedAssist Nothing, SourceProject projectPath))

-- | Verbatim okf 0.2.0.0 configuration: the record before @profiles@ existed.
legacyConfigText :: Text.Text
legacyConfigText =
  Text.unlines
    [ "let Provider = < Claude | Codex >",
      "in  { kit =",
      "        { repoUrl = \"https://github.com/shinzui/okf-kit.git\"",
      "        , providers = [ Provider.Claude ]",
      "        }",
      "    , assist =",
      "        { provider = Provider.Claude",
      "        , model = None Text",
      "        , systemPrompt = None Text",
      "        }",
      "    }"
    ]

-- | A config file written for the release before @agent@ existed has @kit@,
-- @assist@, and @profiles@. Its per-command @assist@ block must be carried onto
-- the @agent.assist@ keys that replaced it, so a user who never edits their file
-- keeps the model they configured.
testConfigLegacyWithoutAgent :: IO Bool
testConfigLegacyWithoutAgent =
  withIsolatedConfigEnv "okf-cli-config-legacy-agent" $ do
    projectPath <- projectConfigPath
    Text.IO.writeFile projectPath legacyWithProfilesConfigText
    loaded <- loadOkfConfig
    pure (loaded == Right (configWithMappedAssist (Just "legacy-model"), SourceProject projectPath))

-- | The configuration shape immediately preceding multi-source discovery had
-- the current @agent@ block and the singular @profiles.registry@ field. It is
-- distinct from the older pre-agent shape and needs its own decode fallback.
testConfigLegacyProfilesWithAgent :: IO Bool
testConfigLegacyProfilesWithAgent =
  withIsolatedConfigEnv "okf-cli-config-legacy-profiles" $ do
    projectPath <- projectConfigPath
    Text.IO.writeFile projectPath (legacyAgentModelConfigText "legacy-agent-model")
    loaded <- loadOkfConfig
    pure $
      loaded
        == Right
          ( defaultOkfConfig {agent = agentSettingsWithSharedModel "legacy-agent-model"},
            SourceProject projectPath
          )

-- | Current list-valued settings strip surrounding whitespace and discard
-- blank elements without treating an explicit empty result as the default.
testConfigNormalizesRegistryList :: IO Bool
testConfigNormalizesRegistryList =
  withIsolatedConfigEnv "okf-cli-config-registry-list" $ do
    projectPath <- projectConfigPath
    Text.IO.writeFile projectPath currentConfigWithRegistryList
    loaded <- loadOkfConfig
    Text.IO.writeFile projectPath currentConfigWithEmptyRegistryList
    emptyLoaded <- loadOkfConfig
    pure $
      loaded
        == Right
          ( defaultOkfConfig
              { agent = agentSettingsWithSharedModel "",
                profiles = ProfileSettings {registries = ["./house.dhall"]}
              },
            SourceProject projectPath
          )
        && emptyLoaded
          == Right
            ( defaultOkfConfig
                { agent = agentSettingsWithSharedModel "",
                  profiles = ProfileSettings {registries = []}
                },
              SourceProject projectPath
            )

testProfileFlagSources :: IO Bool
testProfileFlagSources = do
  resolved <- resolveProfileSources ["first", "second", "first"]
  pure $
    case resolved of
      [ ResolvedProfileSource (RegistrySource "first" _) RegistryFlagOrigin,
        ResolvedProfileSource (RegistrySource "second" _) RegistryFlagOrigin
        ] -> True
      _ -> False

-- | The flag list is one authoritative layer. This assertion fails if the
-- resolver ever consults or concatenates the plural environment list ahead of
-- explicit flags.
testProfileFlagSourcesBeatEnvironmentSources :: IO Bool
testProfileFlagSourcesBeatEnvironmentSources =
  withIsolatedConfigEnv "okf-cli-profile-flag-precedence" $ do
    setEnv profileRegistriesEnvVar "[\"environment\"]"
    resolved <- resolveProfileSources ["flag"]
    pure $
      case resolved of
        [ResolvedProfileSource (RegistrySource "flag" _) RegistryFlagOrigin] -> True
        _ -> False

-- | The plural environment list wins over the legacy singular value and keeps
-- a hash-pinned URL intact as one reference.
testProfileEnvironmentSources :: IO Bool
testProfileEnvironmentSources =
  withIsolatedConfigEnv "okf-cli-profile-source-environment" $ do
    let pinned = "https://example.test/package.dhall sha256:abc"
    setEnv profileRegistriesEnvVar ("[\"" <> Text.unpack pinned <> "\",\"./house\"]")
    setEnv profileRegistryEnvVar "ignored"
    resolved <- resolveProfileSources []
    pure $
      case resolved of
        [ ResolvedProfileSource (RegistrySource first _) RegistriesEnvironmentOrigin,
          ResolvedProfileSource (RegistrySource second _) RegistriesEnvironmentOrigin
          ] -> first == pinned && second == "./house"
        _ -> False

testProfileConfigOrigin :: IO Bool
testProfileConfigOrigin =
  withIsolatedConfigEnv "okf-cli-profile-source-config" $ do
    projectPath <- projectConfigPath
    Text.IO.writeFile projectPath currentConfigWithRegistryList
    resolved <- resolveProfileSources []
    pure $
      case resolved of
        [ResolvedProfileSource (RegistrySource "./house.dhall" _) (ProfileConfigOrigin path)] ->
          path == projectPath
        _ -> False

-- | The shape okf wrote after @profiles@ arrived and before @agent@ did.
legacyWithProfilesConfigText :: Text.Text
legacyWithProfilesConfigText =
  Text.unlines
    [ "let Provider = < Claude | Codex >",
      "in  { kit =",
      "        { repoUrl = \"https://github.com/shinzui/okf-kit.git\"",
      "        , providers = [ Provider.Claude ]",
      "        }",
      "    , assist =",
      "        { provider = Provider.Claude",
      "        , model = Some \"legacy-model\"",
      "        , systemPrompt = None Text",
      "        }",
      "    , profiles =",
      "        { registry = \"" <> defaultRegistryReference <> "\"",
      "        }",
      "    }"
    ]

-- | Defaults everywhere, except that the old @assist@ block has been mapped
-- onto @agent.assist@. The provider is 'Just' rather than 'Nothing' because the
-- old field was required, so every such file states a provider.
configWithMappedAssist :: Maybe Text.Text -> OkfConfig
configWithMappedAssist legacyModel =
  defaultOkfConfig
    { agent =
        AgentSettings
          { provider = Nothing,
            model = Nothing,
            effort = Nothing,
            systemPrompt = Nothing,
            assist =
              AgentFieldSettings
                { provider = Just ProviderClaude,
                  model = legacyModel,
                  effort = Nothing,
                  systemPrompt = Nothing
                }
          }
    }

-- | The project file no longer hides the global one. Both scopes are read, and
-- the resolver decides between them; before this, the project file winning meant
-- the global file was never opened at all.
testAgentScopesLoadsBothFiles :: IO Bool
testAgentScopesLoadsBothFiles =
  withIsolatedConfigEnv "okf-cli-agent-scopes" $ do
    projectPath <- projectConfigPath
    Text.IO.writeFile projectPath (agentModelConfigText "local-model")
    home <- getCurrentDirectory
    let globalPath = home </> ".config" </> "okf" </> "config.dhall"
    createDirectoryIfMissing True (home </> ".config" </> "okf")
    Text.IO.writeFile globalPath (agentModelConfigText "global-model")
    scopes <- loadAgentScopes
    pure $
      case scopes of
        Left _ -> False
        Right (localAgent, globalAgent) ->
          fmap sharedModel localAgent == Just (Just "local-model")
            && fmap sharedModel globalAgent == Just (Just "global-model")
  where
    sharedModel settings = case agentSharedDefaults settings of
      AgentFieldSettings {model} -> model

-- | A current-shape configuration file that sets only @agent.model@.
agentModelConfigText :: Text.Text -> Text.Text
agentModelConfigText modelName =
  Text.unlines
    [ "let Provider = < Claude | Codex >",
      "let Effort = < Minimal | Low | Medium | High | XHigh | Max >",
      "in  { kit =",
      "        { repoUrl = \"https://github.com/shinzui/okf-kit.git\"",
      "        , providers = [ Provider.Claude ]",
      "        }",
      "    , agent =",
      "        { provider = None Provider",
      "        , model = Some \"" <> modelName <> "\"",
      "        , effort = None Effort",
      "        , systemPrompt = None Text",
      "        , assist =",
      "            { provider = None Provider",
      "            , model = None Text",
      "            , effort = None Effort",
      "            , systemPrompt = None Text",
      "            }",
      "        }",
      "    , profiles =",
      "        { registries = [ \"" <> defaultRegistryReference <> "\" ]",
      "        }",
      "    }"
    ]

legacyAgentModelConfigText :: Text.Text -> Text.Text
legacyAgentModelConfigText modelName =
  Text.replace
    ("        { registries = [ \"" <> defaultRegistryReference <> "\" ]")
    ("        { registry = \"" <> defaultRegistryReference <> "\"")
    (agentModelConfigText modelName)

currentConfigWithRegistryList :: Text.Text
currentConfigWithRegistryList =
  Text.replace
    ("        { registries = [ \"" <> defaultRegistryReference <> "\" ]")
    "        { registries = [ \"   \" , \" ./house.dhall \" ]"
    (agentModelConfigText "")

currentConfigWithEmptyRegistryList :: Text.Text
currentConfigWithEmptyRegistryList =
  Text.replace
    ("        { registries = [ \"" <> defaultRegistryReference <> "\" ]")
    "        { registries = [] : List Text"
    (agentModelConfigText "")

agentSettingsWithSharedModel :: Text.Text -> AgentSettings
agentSettingsWithSharedModel modelName =
  AgentSettings
    { provider = Nothing,
      model = Just modelName,
      effort = Nothing,
      systemPrompt = Nothing,
      assist =
        AgentFieldSettings
          { provider = Nothing,
            model = Nothing,
            effort = Nothing,
            systemPrompt = Nothing
          }
    }

testBuiltinHelp :: Bool
testBuiltinHelp =
  all (helpSucceeds . (\name -> [Text.unpack name, "--help"])) builtinCommands
    && helpSucceeds ["alias", "list", "--help"]
    && case execParserPure defaultPrefs parserInfo ["--help"] of
      Failure failure ->
        let (message, code) = renderFailure failure "okf"
         in code == ExitSuccess && "alias" `List.isInfixOf` message
      _ -> False
  where
    helpSucceeds args = case execParserPure defaultPrefs parserInfo args of
      Failure failure -> snd (renderFailure failure "okf") == ExitSuccess
      _ -> False

testAliasExpansion :: Bool
testAliasExpansion =
  and
    [ expand [] == [],
      expand ["unknown", "c"] == ["unknown", "c"],
      expand ["concepts", "c"] == ["concepts", "c"],
      expand ["c", "bundle with spaces", "--json"] == ["concepts", "bundle with spaces", "--json"],
      expand ["ws", "tail"] == ["help", "okf", "tail"],
      expand ["a"] == ["b"],
      expand ["b"] == ["a"],
      expand ["C"] == ["C"],
      expand ["quoted"] == ["help", "\"two", "words\""],
      expand ["literal"] == ["help", "$(echo", "okf)", ";", "graph"],
      not (isAliasCandidate builtinCommands []),
      isAliasCandidate builtinCommands ["unknown"],
      all
        ( \name ->
            not (isAliasCandidate builtinCommands [Text.unpack name])
              && expandAlias builtinCommands (Map.singleton name "graph") [Text.unpack name, "--help"] == [Text.unpack name, "--help"]
        )
        builtinCommands,
      all
        (\arg -> not (isAliasCandidate builtinCommands [arg]) && expand [arg, "c"] == [arg, "c"])
        ["--help", "--version", "-h", "--", "--bash-completion-index", "-c"]
    ]
  where
    expand =
      expandAlias
        builtinCommands
        ( Map.fromList
            [ ("c", "concepts"),
              ("a", "b"),
              ("b", "a"),
              ("ws", " \t help \n okf "),
              ("quoted", "help \"two words\""),
              ("literal", "help $(echo okf) ; graph"),
              ("--help", "graph")
            ]
        )

-- Exercise actual startup with process arguments: parser-only tests cannot
-- establish that the executable loads and expands aliases before parsing.
testAliasStartup :: IO Bool
testAliasStartup =
  withIsolatedConfigEnv "okf-cli-alias-startup" $ do
    path <- projectConfigPath
    Text.IO.writeFile path (configWithAliases "toMap { h = \"help okf\", help = \"graph\", a = \"b\", b = \"help\" }")
    aliasList <- run ["alias", "list"]
    bareAlias <- run ["alias"]
    aliasRun <- run ["h"]
    protected <- run ["help", "okf"]
    singlePass <- run ["a"]
    Text.IO.writeFile path "this is not Dhall"
    topHelp <- run ["--help"]
    version <- run ["--version"]
    topic <- run ["help", "okf"]
    completion <- run ["--bash-completion-index", "1", "--bash-completion-word", "okf", "--bash-completion-word", ""]
    unknown <- run ["h"]
    strictAliases <- run ["alias", "list"]
    aliasesHelp <- run ["help", "aliases"]
    strict <- run ["config", "show"]
    pure
      ( aliasList == Right ()
          && bareAlias == Right ()
          && strictAliases == Left (ExitFailure 1)
          && aliasesHelp == Right ()
          && aliasRun == Right ()
          && protected == Right ()
          && singlePass == Left (ExitFailure 1)
          && topHelp == Left ExitSuccess
          && version == Left ExitSuccess
          && topic == Right ()
          && completion == Left ExitSuccess
          && unknown == Left (ExitFailure 1)
          && strict == Left (ExitFailure 1)
      )
  where
    run args = try (withArgs args runCli) :: IO (Either ExitCode ())

-- Keep the old whole-record fixtures unchanged: this also tests the new frozen
-- pre-alias decoder while preserving kit, agent, and registry settings.
testAliasConfiguration :: IO Bool
testAliasConfiguration =
  withIsolatedConfigEnv "okf-cli-alias-config" $ do
    projectPath <- projectConfigPath
    root <- getCurrentDirectory
    let globalPath = root </> ".config" </> "okf" </> "config.dhall"
        envPath = root </> "env.dhall"
        expected = Map.fromList [("c", "concepts"), ("h", "help")]
        loadMap = fmap (fmap (\(config, _) -> configAliases config)) loadOkfConfig
    defaults <- loadAliasesForExpansion
    Text.IO.writeFile projectPath (configWithAliases "toMap { c = \"concepts\", h = \"help\" }")
    current <- loadMap
    config <- loadOkfConfig
    Text.IO.writeFile projectPath (agentModelConfigText "pre-alias-model")
    old <- loadOkfConfig
    createDirectoryIfMissing True (takeDirectory globalPath)
    Text.IO.writeFile globalPath (configWithAliases "toMap { g = \"graph\" }")
    Text.IO.writeFile projectPath exampleConfigText
    emptyProject <- loadMap
    Text.IO.writeFile envPath (configWithAliases "toMap { e = \"help\" }")
    setEnv okfConfigEnvVar envPath
    envWinner <- loadMap
    unsetEnv okfConfigEnvVar
    Text.IO.writeFile projectPath "this is not Dhall"
    malformed <- loadOkfConfig
    forgiving <- loadAliasesForExpansion
    invalid <-
      traverse
        ( \(expr, diagnostic) -> do
            Text.IO.writeFile projectPath (configWithAliases expr)
            strict <- loadOkfConfig
            startup <- loadAliasesForExpansion
            pure
              ( case strict of
                  Left message -> diagnostic `Text.isInfixOf` message && Map.null startup
                  Right _ -> False
              )
        )
        [ ("[ { mapKey = \"c\", mapValue = \"  \" } ]", "alias \"c\" has empty expansion"),
          ("[ { mapKey = \"\", mapValue = \"help\" } ]", "has empty name"),
          ("[ { mapKey = \"two words\", mapValue = \"help\" } ]", "has whitespace in name"),
          ("[ { mapKey = \"--help\", mapValue = \"help\" } ]", "has dash-prefixed name"),
          ("[ { mapKey = \"c\", mapValue = 1 } ]", "")
        ]
    Text.IO.writeFile
      projectPath
      ( configWithAliases
          "[ { mapKey = \"c\", mapValue = \"graph\" }, { mapKey = \"c\", mapValue = \"concepts\" } ]"
      )
    duplicate <- loadMap
    pure $
      and
        [ Map.null defaults,
          current == Right expected,
          case config of
            Right (loadedConfig, _) -> "aliases.c = concepts\naliases.h = help\n" `Text.isInfixOf` renderConfig loadedConfig
            Left _ -> False,
          old == Right (defaultOkfConfig {agent = agentSettingsWithSharedModel "pre-alias-model"}, SourceProject projectPath),
          emptyProject == Right Map.empty,
          envWinner == Right (Map.singleton "e" "help"),
          case malformed of Left _ -> True; Right _ -> False,
          Map.null forgiving,
          and invalid,
          duplicate == Right (Map.singleton "c" "concepts"),
          "aliases = []\n" `Text.isInfixOf` renderConfig defaultOkfConfig
        ]
  where
    configAliases OkfConfig {aliases} = aliases

configWithAliases :: Text.Text -> Text.Text
configWithAliases expression =
  "let base = (" <> exampleConfigText <> ") in base // { aliases = " <> expression <> " }"

testAliasValidationAndRendering :: Bool
testAliasValidationAndRendering =
  and
    [ validateAliases Map.empty == Right (),
      validateAliases (Map.fromList [("日本語", "help"), ("help", "graph")]) == Right (),
      all
        (\name -> case validateAliases (Map.singleton name "help") of Left _ -> True; Right _ -> False)
        ["", " ", "two words", "tab\tname", "line\nname", "-c", "--help", "unicode\x2003space"],
      all
        (\expansion -> case validateAliases (Map.singleton "c" expansion) of Left _ -> True; Right _ -> False)
        ["", " ", "\t\n"],
      renderAliases Map.empty == "No aliases configured.\n",
      renderAliases (Map.fromList [("help", "graph"), ("c", "concepts")]) == "c     = concepts\nhelp  = graph\n"
    ]

testConfigInvalidDhall :: IO Bool
testConfigInvalidDhall =
  withIsolatedConfigEnv "okf-cli-config-invalid" $ do
    projectPath <- projectConfigPath
    Text.IO.writeFile projectPath "this is not valid Dhall"
    loaded <- loadOkfConfig
    pure $
      case loaded of
        Left message -> not (Text.null (Text.strip message))
        Right _ -> False

-- | Baikai fixes the argument order — model, effort, system prompt, --add-dir
-- pairs, safety, extra arguments — and fences the prompt off behind @--@
-- because @--add-dir@ is variadic.
testAssistCommandBuilder :: IO Bool
testAssistCommandBuilder =
  pure $
    buildAgentCommand (assistTestAgent ProviderClaude Nothing) ["/a", "/b"] (assistPrompt "do work")
      == Right
        ( "claude",
          [ "--model",
            "claude-opus-4-5",
            "--add-dir",
            "/a",
            "--add-dir",
            "/b",
            "--append-system-prompt",
            "Be concise",
            "--",
            "do work"
          ]
        )

-- | A resolved model is a resolved model however it was resolved, so this now
-- asserts that the builder renders whatever won rather than that the flag beats
-- the file; that ordering is 'resolveAgent'\'s job and is tested there.
testAssistModelOverride :: IO Bool
testAssistModelOverride =
  pure $
    buildAgentCommand (resolvedAgentWith ProviderClaude (Just "override-model") Nothing (Just "Be concise")) [] (assistPrompt "do work")
      == Right
        ( "claude",
          [ "--model",
            "override-model",
            "--append-system-prompt",
            "Be concise",
            "--",
            "do work"
          ]
        )

-- | Codex has no system-prompt flag, so the system prompt must reach it inside
-- the prompt argument rather than as @--append-system-prompt@. The exact
-- wording of the fold is Baikai's, so assert on what okf is responsible for —
-- choosing the field — rather than on a format okf does not own.
testAssistCodexCommandBuilder :: IO Bool
testAssistCodexCommandBuilder =
  pure $
    case buildAgentCommand (assistTestAgent ProviderCodex Nothing) ["/a"] (assistPrompt "do work") of
      Left _ -> False
      Right (executable, argv) ->
        executable == "codex"
          && take 5 argv == ["--model", "claude-opus-4-5", "--add-dir", "/a", "--"]
          && length argv == 6
          && "--append-system-prompt" `notElem` argv
          && systemPromptPrecedesUserPrompt (Text.pack (last argv))
  where
    systemPromptPrecedesUserPrompt folded =
      case Text.breakOn "do work" folded of
        (beforeUserPrompt, fromUserPrompt) ->
          not (Text.null fromUserPrompt)
            && "Be concise" `Text.isInfixOf` beforeUserPrompt

-- | One neutral effort level, two correct vendor renderings, and no vendor
-- knowledge in okf: Claude Code has no @minimal@ level so Baikai clamps it up to
-- @low@, while Codex accepts all six spellings and gets it verbatim.
testAssistEffortReachesEachVendor :: Bool
testAssistEffortReachesEachVendor =
  claudeArgs EffortMax == Just ["--effort", "max"]
    && claudeArgs EffortMinimal == Just ["--effort", "low"]
    && codexArgs EffortMax == Just ["-c", "model_reasoning_effort=max"]
    && codexArgs EffortMinimal == Just ["-c", "model_reasoning_effort=minimal"]
  where
    claudeArgs level = effortArgsOf ProviderClaude level
    codexArgs level = effortArgsOf ProviderCodex level
    effortArgsOf okfProvider level =
      case buildAgentCommand (assistTestAgent okfProvider (Just level)) [] (assistPrompt "x") of
        Left _ -> Nothing
        -- The model arguments come first and the effort arguments straight
        -- after, so drop the two model ones and keep the next two.
        Right (_, argv) -> Just (take 2 (drop 2 argv))

-- | Nothing configured anywhere renders no flags at all beyond the agent
-- directories, so upgrading okf cannot change anyone's token spend.
testAssistUnconfiguredRendersNoFlags :: Bool
testAssistUnconfiguredRendersNoFlags =
  buildAgentCommand (resolvedAgentWith ProviderClaude Nothing Nothing Nothing) ["/a"] (assistPrompt "x")
    == Right ("claude", ["--add-dir", "/a", "--", "x"])

-- | Exercise the actual launch path: user and project tool-only skills are
-- enabled for Codex, while shared skills, foreign sidecars, and Claude stay out
-- of the Codex session override.
testAssistKitVisibility :: IO Bool
testAssistKitVisibility =
  withIsolatedConfigEnv "okf-cli-assist-kit" $ do
    root <- getCurrentDirectory
    let project = root </> "project"
        config = defaultOkfConfig {kit = KitSettings "unused" [ProviderClaude, ProviderCodex]}
        codex = resolvedAgentWith ProviderCodex Nothing Nothing Nothing
        claude = resolvedAgentWith ProviderClaude Nothing Nothing (Just "Be concise")
        prompt = assistPrompt "do work"
        writeSkill base name visibility sidecar = do
          let dir = base </> ".agents" </> "skills" </> name
          createDirectoryIfMissing True dir
          Text.IO.writeFile (dir </> "SKILL.md") "# Test skill\n"
          Aeson.encodeFile (dir </> sidecar) $
            Aeson.object
              [ "name" Aeson..= name,
                "kind" Aeson..= ("skill" :: Text.Text),
                "hash" Aeson..= ("test" :: Text.Text),
                "installedAt" Aeson..= ("2026-10-06T00:00:00Z" :: Text.Text),
                "visibility" Aeson..= (visibility :: Text.Text)
              ]
          canonicalizePath (dir </> "SKILL.md")
    createDirectoryIfMissing True project
    withCurrentDirectory project $ do
      withoutSkills <- buildSessionAgentCommand config codex prompt
      userSkill <- writeSkill root "user-only" "tool-only" ".okf-kit.json"
      projectSkill <- writeSkill project "project-only" "tool-only" ".okf-kit.json"
      sharedSkill <- writeSkill project "shared" "shared" ".okf-kit.json"
      foreignSkill <- writeSkill project "foreign" "tool-only" ".other-kit.json"
      rendered <- buildSessionAgentCommand config codex prompt
      claudeRendered <- buildSessionAgentCommand config claude prompt
      pure $
        either (const False) (\(_, args) -> "# OKF project context" `List.isInfixOf` last args) withoutSkills
          && either (const False) (\(_, args) -> "--append-system-prompt" `elem` args && any (List.isInfixOf "# OKF project context") args) claudeRendered
          && case rendered of
            Left _ -> False
            Right (executable, args) ->
              executable == "codex"
                && take 1 args == ["-c"]
                && "do work" `List.isSuffixOf` last args
                && case args of
                  _ : override : _ ->
                    "skills.config=[" `List.isPrefixOf` override
                      && "enabled=true" `List.isInfixOf` override
                      && userSkill `List.isInfixOf` override
                      && projectSkill `List.isInfixOf` override
                      && not (sharedSkill `List.isInfixOf` override)
                      && not (foreignSkill `List.isInfixOf` override)
                  _ -> False

assistPrompt :: Text.Text -> AssistOptions
assistPrompt promptText =
  AssistOptions
    { prompt = Just promptText,
      providerOverride = Nothing,
      modelOverride = Nothing,
      effortOverride = Nothing,
      systemPromptOverride = Nothing,
      inspection = LaunchSession
    }

assistTestAgent :: OkfProvider -> Maybe OkfEffort -> ResolvedAgent
assistTestAgent okfProvider level =
  resolvedAgentWith okfProvider (Just "claude-opus-4-5") level (Just "Be concise")

-- | A 'ResolvedAgent' as the resolver would produce it. The sources are
-- arbitrary here: the command builder reads values, not provenance.
resolvedAgentWith ::
  OkfProvider -> Maybe Text.Text -> Maybe OkfEffort -> Maybe Text.Text -> ResolvedAgent
resolvedAgentWith okfProvider modelName level systemPromptText =
  ResolvedAgent
    { provider = ResolvedField {resolvedValue = okfProvider, resolvedSource = SourceLocalCommand},
      model = resolvedLocal <$> modelName,
      effort = resolvedLocal <$> level,
      systemPrompt = resolvedLocal <$> systemPromptText
    }
  where
    resolvedLocal resolvedValue = ResolvedField {resolvedValue, resolvedSource = SourceLocalCommand}

withIsolatedConfigEnv :: String -> IO Bool -> IO Bool
withIsolatedConfigEnv name runTest = do
  temporaryDirectory <- getTemporaryDirectory
  originalCwd <- getCurrentDirectory
  originalOkfConfig <- lookupEnv okfConfigEnvVar
  originalProfileRegistries <- lookupEnv profileRegistriesEnvVar
  originalProfileRegistry <- lookupEnv profileRegistryEnvVar
  originalHome <- lookupEnv "HOME"
  bracket
    (createTempDirectory temporaryDirectory name)
    ( \root -> do
        setMaybeEnv okfConfigEnvVar originalOkfConfig
        setMaybeEnv profileRegistriesEnvVar originalProfileRegistries
        setMaybeEnv profileRegistryEnvVar originalProfileRegistry
        setMaybeEnv "HOME" originalHome
        withCurrentDirectory originalCwd (removeDirectoryRecursive root)
    )
    ( \root -> do
        unsetEnv okfConfigEnvVar
        unsetEnv profileRegistriesEnvVar
        unsetEnv profileRegistryEnvVar
        setEnv "HOME" root
        withCurrentDirectory root runTest
    )
  where
    setMaybeEnv key = \case
      Nothing -> unsetEnv key
      Just envValue -> setEnv key envValue

-- Agent resolution. Every case below is one tier of the precedence chain
-- printed by @okf config agent@; together they pin the whole ordering, so
-- reordering any two candidate entries in 'resolveAgent' fails a named test.

-- | An 'AgentSettings' with the given shared-default and per-command models.
agentScopeWithModels :: Maybe Text.Text -> Maybe Text.Text -> AgentSettings
agentScopeWithModels sharedModel commandModel =
  AgentSettings
    { provider = Nothing,
      model = sharedModel,
      effort = Nothing,
      systemPrompt = Nothing,
      assist = AgentFieldSettings {provider = Nothing, model = commandModel, effort = Nothing, systemPrompt = Nothing}
    }

modelOverrides :: Maybe Text.Text -> AgentOverrides
modelOverrides modelName = AgentOverrides {provider = Nothing, model = modelName, effort = Nothing, systemPrompt = Nothing}

-- | The resolved model and the label okf would print for where it came from.
resolvedModelWithSource ::
  AgentOverrides ->
  AgentOverrides ->
  Maybe AgentSettings ->
  Maybe AgentSettings ->
  Maybe (Text.Text, Text.Text)
resolvedModelWithSource flags env local global =
  case resolveAgent AgentCmdAssist flags env local global of
    ResolvedAgent {model = Nothing} -> Nothing
    ResolvedAgent {model = Just ResolvedField {resolvedValue, resolvedSource}} ->
      Just (resolvedValue, agentSourceLabel AgentCmdAssist ModelField resolvedSource)

-- | A flag beats an environment variable, which beats every file.
testAgentFlagBeatsEverything :: Bool
testAgentFlagBeatsEverything =
  resolvedModelWithSource
    (modelOverrides (Just "from-flag"))
    (modelOverrides (Just "from-env"))
    (Just (agentScopeWithModels (Just "local-default") (Just "local-command")))
    (Just (agentScopeWithModels (Just "global-default") (Just "global-command")))
    == Just ("from-flag", "--model flag")

testAgentEnvBeatsBothScopes :: Bool
testAgentEnvBeatsBothScopes =
  resolvedModelWithSource
    noAgentOverrides
    (modelOverrides (Just "from-env"))
    (Just (agentScopeWithModels (Just "local-default") (Just "local-command")))
    (Just (agentScopeWithModels (Just "global-default") (Just "global-command")))
    == Just ("from-env", "env: OKF_AGENT_MODEL")

-- | Within one file, specificity wins: the per-command key beats the shared
-- default.
testAgentCommandKeyBeatsDefaultKeyInScope :: Bool
testAgentCommandKeyBeatsDefaultKeyInScope =
  resolvedModelWithSource
    noAgentOverrides
    noAgentOverrides
    (Just (agentScopeWithModels (Just "local-default") (Just "local-command")))
    Nothing
    == Just ("local-command", "local: agent.assist.model")

-- | The single most important case in the milestone: across scopes, scope wins
-- — a local /shared default/ beats a global /per-command/ key. A reasonable
-- person could read the two axes the other way round, which is exactly why this
-- is asserted rather than assumed.
testAgentLocalDefaultBeatsGlobalCommandKey :: Bool
testAgentLocalDefaultBeatsGlobalCommandKey =
  resolvedModelWithSource
    noAgentOverrides
    noAgentOverrides
    (Just (agentScopeWithModels (Just "local-default") Nothing))
    (Just (agentScopeWithModels (Just "global-default") (Just "global-command")))
    == Just ("local-default", "local: agent.model")

testAgentGlobalCommandKeyBeatsGlobalDefaultKey :: Bool
testAgentGlobalCommandKeyBeatsGlobalDefaultKey =
  resolvedModelWithSource
    noAgentOverrides
    noAgentOverrides
    Nothing
    (Just (agentScopeWithModels (Just "global-default") (Just "global-command")))
    == Just ("global-command", "global: agent.assist.model")

-- | Nothing set anywhere: the model stays unset so no flag is rendered, and the
-- provider falls back to the one okf has always launched.
testAgentBuiltinDefaults :: Bool
testAgentBuiltinDefaults =
  resolvedModelWithSource noAgentOverrides noAgentOverrides Nothing Nothing == Nothing
    && case resolveAgent AgentCmdAssist noAgentOverrides noAgentOverrides Nothing Nothing of
      ResolvedAgent {provider = ResolvedField {resolvedValue, resolvedSource}} ->
        resolvedValue == ProviderClaude
          && agentSourceLabel AgentCmdAssist ProviderField resolvedSource == "built-in default"

-- | A key set to whitespace names no model, so it falls through to the next
-- candidate rather than resolving to a model called "  ".
testAgentBlankValueFallsThrough :: Bool
testAgentBlankValueFallsThrough =
  resolvedModelWithSource
    noAgentOverrides
    noAgentOverrides
    (Just (agentScopeWithModels (Just "   ") (Just "\t ")))
    (Just (agentScopeWithModels (Just "global-default") Nothing))
    == Just ("global-default", "global: agent.model")

-- | A misspelled level must name all six, because the list is what the user
-- needs and a restatement of their typo is not.
testAgentEffortParseError :: Bool
testAgentEffortParseError =
  case parseOkfEffort "medum" of
    Right _ -> False
    Left message ->
      message == "unknown effort \"medum\"; expected one of: minimal, low, medium, high, xhigh, max"

testAgentEffortParsesEveryLevel :: Bool
testAgentEffortParsesEveryLevel =
  map parseOkfEffort ["minimal", "LOW", " Medium ", "high", "xhigh", "max"]
    == map Right [EffortMinimal, EffortLow, EffortMedium, EffortHigh, EffortXHigh, EffortMax]

-- | Assert on substrings rather than the whole block, so changing a column
-- width does not break the test — but assert that the value and its source are
-- on the /same/ line, because a table that pairs a value with the wrong
-- provenance is worse than no table.
testAgentResolutionFormatter :: Bool
testAgentResolutionFormatter =
  lineContaining "provider" == Just "  assist  provider      claude           [built-in default]"
    && lineContaining "model" == Just "          model         claude-opus-4-8  [local: agent.assist.model]"
    && lineContaining "effort" == Just "          effort        max              [env: OKF_AGENT_EFFORT]"
    && lineContaining "systemPrompt" == Just "          systemPrompt  (unset)          [built-in default]"
    && "Precedence, highest first:" `elem` renderedLines
    && "  7. built-in default" `elem` renderedLines
  where
    renderedLines = Text.lines (renderAgentResolution [(AgentCmdAssist, mixedSourceAgent)])
    lineContaining needle = List.find (Text.isInfixOf needle) renderedLines

-- | One resolved agent with a different source behind every field.
mixedSourceAgent :: ResolvedAgent
mixedSourceAgent =
  ResolvedAgent
    { provider = ResolvedField {resolvedValue = ProviderClaude, resolvedSource = SourceBuiltinDefault},
      model = Just ResolvedField {resolvedValue = "claude-opus-4-8", resolvedSource = SourceLocalCommand},
      effort = Just ResolvedField {resolvedValue = EffortMax, resolvedSource = SourceEnvVar},
      systemPrompt = Nothing
    }

testAgentProviderParsing :: Bool
testAgentProviderParsing =
  parseOkfProvider "Codex" == Right ProviderCodex
    && parseOkfProvider "claude" == Right ProviderClaude
    && case parseOkfProvider "gemini" of
      Right _ -> False
      Left message -> message == "unknown provider \"gemini\"; expected one of: claude, codex"

parseFails :: [String] -> Bool
parseFails args =
  case execParserPure defaultPrefs parserInfo args of
    Failure _ -> True
    CompletionInvoked _ -> True
    Success _ -> False

-- | An info flag such as @--version@ or @--help@ short-circuits parsing: it is
-- recognized (not an unknown-argument error) and reported as a 'Failure' that
-- carries the text to print and a success exit code.
parseShowsInfo :: [String] -> Bool
parseShowsInfo args =
  case execParserPure defaultPrefs parserInfo args of
    Failure _ -> True
    CompletionInvoked _ -> True
    Success _ -> False

-- Keep .git outside bundle/: directory discovery intentionally sees all children.
-- The staged check also checks new files, unlike a working-tree diff.
testGeneratedWhitespace :: IO Bool
testGeneratedWhitespace =
  withRepositoryPath "generated whitespace" "okf-core/test/fixtures/registry/package.dhall" $ \registry -> do
    absoluteRegistry <- makeAbsolute registry
    withIsolatedConfigEnv "okf-cli-whitespace" $ do
      root <- getCurrentDirectory
      let git arguments = do
            (status, out, err) <- readProcessWithExitCode "git" (["-C", root] <> arguments) ""
            unless (status == ExitSuccess) (putStrLn ("git " <> unwords arguments <> " failed:\n" <> out <> err))
            pure (status, out, err)
          cleanStaged = do
            (status, out, err) <- git ["-c", "core.whitespace=blank-at-eol,blank-at-eof,space-before-tab", "diff", "--cached", "--check"]
            pure (status == ExitSuccess && null out && null err)
          run arguments = captureStdout (try @ExitCode (withArgs arguments runCli))
          indexes bundle = filter ((== "index.md") . takeFileName . fst) <$> readMarkdownTree bundle
          check label passed = do
            unless passed (putStrLn ("generated whitespace failed: " <> label))
            pure passed
      (initialized, _, _) <- git ["init", "-q"]
      standalone <- forM [False, True] $ \declared -> do
        let bundle = root </> (if declared then "declared" else "undeclared") </> "bundle"
            concept =
              Text.unlines
                [ "---",
                  "type: Note",
                  "title: Example",
                  "description: A strict-valid example.",
                  "generated:",
                  "  by: process:test",
                  "  at: 2026-10-29T00:00:00Z",
                  "---",
                  "Body."
                ]
        traverse_ (createDirectoryIfMissing True . (bundle </>)) ["nested", "files", "empty", "parent/child"]
        Text.IO.writeFile (bundle </> "root.md") concept
        Text.IO.writeFile (bundle </> "nested/note.md") concept
        Text.IO.writeFile (bundle </> "files/data.py") "pass\n"
        if declared
          then Text.IO.writeFile (bundle </> "index.md") "---\nokf_version: \"0.2\"\n---\n"
          else pure ()
        (written, _) <- run ["index", bundle, "--write"]
        firstBytes <- indexes bundle
        (previewed, preview) <- run ["index", bundle]
        previewIndexes <- renderBundleIndexes bundle
        previewFiles <- forM (either (const []) (map fst) previewIndexes) $ \path ->
          (path,) <$> Text.IO.readFile (bundle </> path)
        (rewritten, _) <- run ["index", bundle, "--write"]
        secondBytes <- indexes bundle
        version <- readBundleVersion bundle
        (validated, _) <- run ["validate", bundle, "--strict"]
        -- Stage precisely the generated indexes; source whitespace is not this test's subject.
        (staged, _, _) <- git (["-c", "core.autocrlf=false", "add", "--"] <> map ((bundle </>) . fst) secondBytes)
        clean <- cleanStaged
        let previewExpected = foldMap (\(path, contents) -> "--- " <> Text.pack path <> "\n" <> contents) previewFiles
        unless (preview == previewExpected) $
          putStrLn ("index preview differs from written files: " <> show (preview, previewExpected))
        check
          ("standalone " <> show declared)
          ( written == Right ()
              && rewritten == Right ()
              && previewed == Right ()
              && validated == Right ()
              && length firstBytes == 6
              && firstBytes == secondBytes
              && preview == previewExpected
              && version == Right (if declared then VersionDeclared (OkfVersion 0 2) else VersionUndeclared)
              && staged == ExitSuccess
              && clean
          )
      let bundle = root </> "bootstrap" </> "bundle"
      (bootstrapped, _) <-
        run
          [ "profile",
            "init",
            "postgresql",
            "--no-local",
            "--registry",
            absoluteRegistry,
            "--bundle",
            bundle,
            "--date",
            "2026-10-29",
            "--write"
          ]
      (staged, _, _) <- git ["-c", "core.autocrlf=false", "add", "--", bundle]
      clean <- cleanStaged
      (validated, report) <-
        run
          ["validate", bundle, "--strict", "--profile", bundle </> "profile.dhall", "--profile-enforce", "--log-enforce"]
      firstBytes <- indexes bundle
      (regenerated, _) <- run ["index", bundle, "--write"]
      secondBytes <- indexes bundle
      (regeneratedAgain, _) <- run ["index", bundle, "--write"]
      thirdBytes <- indexes bundle
      (restaged, _, _) <- git ["-c", "core.autocrlf=false", "add", "--", bundle]
      cleanAgain <- cleanStaged
      bootstrap <-
        check
          "whole bootstrap"
          ( bootstrapped == Right ()
              && validated == Right ()
              && report == "OK: 0 concepts (okf_version 0.1)\n"
              && regenerated == Right ()
              && regeneratedAgain == Right ()
              && firstBytes == secondBytes
              && secondBytes == thirdBytes
              && staged == ExitSuccess
              && restaged == ExitSuccess
              && clean
              && cleanAgain
          )
      pure (initialized == ExitSuccess && and standalone && bootstrap)

-- Exercise both the no-write preflight boundary and recovery after mutation.
testProfileBootstrap :: IO Bool
testProfileBootstrap =
  withRepositoryPath "profile init" ("okf-core" </> "test" </> "fixtures" </> "registry" </> "package.dhall") $ \registry -> do
    absoluteRegistry <- makeAbsolute registry
    temp <- getTemporaryDirectory
    bracket (createTempDirectory temp "okf-cli-bootstrap") removeDirectoryRecursive $ \root -> do
      let options destination = ProfileInitOptions [Text.pack absoluteRegistry] (Just "postgresql") destination True (Just "2026-09-19") True
          run opts = try @ExitCode (runCommand (Profile (ProfileInit opts)))
          success label passed = do
            unless passed (putStrLn ("profile init failed: " <> label))
            pure passed
          untouched :: String -> (FilePath -> IO ()) -> (ProfileInitOptions -> ProfileInitOptions) -> IO Bool
          untouched label prepare modify = do
            let destination = root </> label
            prepare destination
            outcome <- run (modify (options destination))
            descriptorExists <- doesFileExist (destination </> "profile.dhall")
            indexExists <- doesFileExist (destination </> "index.md")
            logExists <- doesFileExist (destination </> "log.md")
            success label (outcome == Left (ExitFailure 1) && not descriptorExists && not indexExists && not logExists)
      preview <- run ((options (root </> "preview")) {write = False})
      previewExists <- doesDirectoryExist (root </> "preview")
      previewOk <- success "preview" (preview == Right () && not previewExists)
      let green = root </> "green"
      written <- run (options green)
      actual <- loadProfileFile (green </> "profile.dhall")
      -- Select the source profile independently of the renderer.
      expected <- loadProfileFile ((takeDirectory (takeDirectory absoluteRegistry) </> "profiles" </> "postgresql.dhall"))
      version <- readBundleVersion green
      logText <- Text.IO.readFile (green </> "log.md")
      before <- Text.IO.readFile (green </> "profile.dhall")
      again <- run (options green)
      after <- Text.IO.readFile (green </> "profile.dhall")
      greenOk <- success "greenfield and refusal" (written == Right () && actual == expected && either (const False) (const True) actual && version == Right (VersionDeclared (OkfVersion 0 1)) && "## 2026-09-19" `Text.isInfixOf` logText && Text.count "**Adoption**" logText == 1 && again == Left (ExitFailure 1) && before == after)
      dateOk <- untouched "bad-date" (const (pure ())) (\opts -> opts {date = Just "2026-02-30"})
      dateSyntaxOk <- untouched "bad-date-syntax" (const (pure ())) (\opts -> opts {date = Just "yesterday"})
      directoryOk <- untouched "occupied-directory" (\d -> createDirectoryIfMissing True (d </> "profile.dhall")) id
      danglingOk <-
        untouched
          "dangling-descriptor"
          ( \d -> do
              createDirectoryIfMissing True d
              createFileLink (root </> "absent") (d </> "profile.dhall")
          )
          id
      danglingBundleOk <- untouched "dangling-bundle" (\d -> createFileLink (root </> "absent-bundle") d) id
      fileTargetOk <- untouched "file-target" (\d -> Text.IO.writeFile d "keep") id
      let badVersion = root </> "bad-version"
          oldIndex = "---\nokf_version: nope\n---\n# Index\n"
      createDirectoryIfMissing True badVersion
      Text.IO.writeFile (badVersion </> "index.md") oldIndex
      rejectedVersion <- run (options badVersion)
      indexAfter <- Text.IO.readFile (badVersion </> "index.md")
      descriptorAfter <- doesFileExist (badVersion </> "profile.dhall")
      versionOk <- success "unparseable version" (rejectedVersion == Left (ExitFailure 1) && indexAfter == oldIndex && not descriptorAfter)
      let existing = root </> "existing"
          conceptText = "---\ntype: Note\ntitle: Keep me\n---\nOriginal bytes.\n"
          existingHistory = "## 2026-09-18\n\nRetain this provenance: 東京.\n\n| Original | Retained |\n| --- | --- |\n| old.md | nested/concept.md |\n\n- **Update**: Preserve `column_name`, [concept](nested/concept.md) and \\_escaping\\_.\n"
          existingLog = "# Bundle Update Log\n\n" <> existingHistory
      createDirectoryIfMissing True (existing </> "nested")
      Text.IO.writeFile (existing </> "nested" </> "concept.md") conceptText
      let existingHeader = "---\nokf_version: \"0.3\"\ntitle: 'Existing bundle' # retained\nlicense: CC-BY-4.0\n---\n"
      Text.IO.writeFile (existing </> "index.md") existingHeader
      Text.IO.writeFile (existing </> "log.md") existingLog
      existingResult <- run (options existing)
      preserved <- Text.IO.readFile (existing </> "nested" </> "concept.md")
      higher <- readBundleVersion existing
      existingIndex <- Text.IO.readFile (existing </> "index.md")
      appended <- Text.IO.readFile (existing </> "log.md")
      nestedIndex <- doesFileExist (existing </> "nested" </> "index.md")
      let (adoptionPrefix, historyAfter) = Text.breakOn existingHistory appended
      existingOk <- success "existing bundle" (existingResult == Right () && preserved == conceptText && existingHeader `Text.isPrefixOf` existingIndex && higher == Right (VersionDeclared (OkfVersion 0 3)) && historyAfter == existingHistory && "# Bundle Update Log\n\n## 2026-09-19\n* **Adoption**:" `Text.isPrefixOf` adoptionPrefix && Text.count "**Adoption**" appended == 1 && nestedIndex)
      -- Invalid definitions load but must fail compilation before mutation.
      let invalidRegistry = root </> "invalid.dhall"
      Text.IO.writeFile invalidRegistry ("let registry = " <> Text.pack absoluteRegistry <> " in registry.postgresql with okfVersion = \"invalid\"")
      invalidOk <- untouched "invalid-profile" (const (pure ())) (\opts -> opts {registryRefs = [Text.pack invalidRegistry], export = Nothing})
      -- A literal dotted label is ambiguous in the registry's dotted export API.
      let mismatchRegistry = root </> "mismatch.dhall"
      Text.IO.writeFile mismatchRegistry ("let registry = " <> Text.pack absoluteRegistry <> " in { `a.b` = registry.postgresql, a = registry.postgresql // { b = registry.nested.decisions } }")
      mismatchOk <- untouched "mismatch" (const (pure ())) (\opts -> opts {registryRefs = [Text.pack mismatchRegistry], export = Just "a.b"})
      -- A reserved index directory in a nested directory passes the concept
      -- walk, then fails during index writing after descriptor verification.
      let indexFailure = root </> "index-failure"
      createDirectoryIfMissing True (indexFailure </> "nested" </> "index.md")
      Text.IO.writeFile (indexFailure </> "nested" </> "concept.md") conceptText
      indexResult <- run (options indexFailure)
      indexDescriptor <- doesFileExist (indexFailure </> "profile.dhall")
      indexLog <- doesFileExist (indexFailure </> "log.md")
      indexFailureOk <- success "index write recovery" (indexResult == Left (ExitFailure 1) && indexDescriptor && not indexLog)
      let logFailure = root </> "log-failure"
      createDirectoryIfMissing True (logFailure </> "log.md")
      logResult <- run (options logFailure)
      logDescriptor <- doesFileExist (logFailure </> "profile.dhall")
      logIndex <- doesFileExist (logFailure </> "index.md")
      logFailureOk <- success "log write recovery" (logResult == Left (ExitFailure 1) && logDescriptor && logIndex)
      let untypedBundle = root </> "untyped-bundle"
          readme = "---\ntitle: Adoption notes\n---\nBody\n"
      createDirectoryIfMissing True untypedBundle
      Text.IO.writeFile (untypedBundle </> "README.md") readme
      untypedResult <- run (options untypedBundle)
      untypedLog <- doesFileExist (untypedBundle </> "log.md")
      untypedDescriptor <- doesFileExist (untypedBundle </> "profile.dhall")
      readmeAfter <- Text.IO.readFile (untypedBundle </> "README.md")
      untypedOk <- success "adoption with untyped Markdown" (untypedResult == Right () && untypedLog && untypedDescriptor && readme == readmeAfter)
      pure (and [previewOk, greenOk, dateOk, dateSyntaxOk, directoryOk, danglingOk, danglingBundleOk, fileTargetOk, versionOk, existingOk, invalidOk, mismatchOk, indexFailureOk, logFailureOk, untypedOk])

-- A refusal is an error-shaped value, so it cannot be mistaken for an argv
-- that a consumer may spawn. Keep this compatibility boundary on upgrades.
testInteractivePolicyRefusals :: Bool
testInteractivePolicyRefusals =
  refused (claudeInteractiveCommand defaultClaudeInteractiveConfig (request (CodexSandbox CodexReadOnly CodexApprovalOnRequest)))
    && refused (codexInteractiveCommand defaultCodexInteractiveConfig (request (ClaudeAllowedTools ["Read"])))
    && all
      (\approval -> refused (codexInteractiveCommand defaultCodexInteractiveConfig (request (CodexSandbox CodexReadOnly approval))))
      [CodexApprovalUntrusted, CodexApprovalOnFailure]
  where
    request policy = interactiveLaunchRequest "inspect" & #safety .~ policy
    refused = either (const True) (const False)

testContextRendering :: Bool
testContextRendering =
  all (`Text.isInfixOf` markdown) ["/project/ü", "fixture-profile", "Author guidance", "API: Type guidance", "okf bundles --json"]
    && Aeson.decode (Context.renderContextJson fixture) == Just (toJSON fixture)
  where
    fixture =
      Context.AgentContext
        1
        "/project/ü"
        "/project"
        ["/project/bundle"]
        [Context.ProfileContext "/project/profile.dhall" "fixture-profile" Nothing (Just "Author guidance") [("API", "Type guidance")]]
        Metadata.commandGuides
        []
        []
    markdown = Context.renderContextMarkdown fixture

testKitCandidates :: Bool
testKitCandidates =
  map candidateValue candidates == ["same\nname", "samename"]
    && case map candidateDisplay candidates of
      [firstLabel, secondLabel] -> firstLabel == secondLabel && not (Text.any isControl firstLabel)
      _ -> False
  where
    entry name = Manifest.SkillEntry name "description\t" Nothing "skills/demo" ["SKILL.md"] Nothing
    candidates = kitCandidates (Manifest.KitManifest 2 [entry "same\nname", entry "samename"] [])

testHelpWrapping :: Bool
testHelpWrapping =
  renderTopic Nothing body == body
    && all (`Text.isInfixOf` rendered) [example, url, fenced]
    && all ((<= 60) . Text.length) (takeWhile (not . Text.null) (Text.lines rendered))
    && Text.words prose == Text.words (Text.unlines (takeWhile (not . Text.null) (Text.lines rendered)))
  where
    prose = Text.unwords (replicate 20 "ordinary prose words")
    example = "  okf agent assist --system-prompt 'an example preserved verbatim even when it exceeds the width'"
    url = "https://example.invalid/a/long/unbreakable/url/that/must/remain/a/single/token"
    fenced = "```bash\n" <> Text.replicate 90 "x" <> "\n```"
    body = Text.intercalate "\n\n" [prose, example, url, fenced] <> "\n"
    rendered = renderTopic (Just 60) body

testFzfCancellation :: IO Bool
testFzfCancellation = withIsolatedConfigEnv "okf-fzf-cancellation" $ do
  executable <- getExecutablePath
  root <- getCurrentDirectory
  let marker = root </> "ready"
      config = FzfConfig executable True False False True
      awaitReady 0 = pure False
      awaitReady attempts = do
        exists <- doesFileExist marker
        if exists then pure True else threadDelay 1000 >> awaitReady (attempts - 1 :: Int)
  finished <- newEmptyMVar
  worker <- forkIO $ do
    outcome <- try @AsyncException (runFzf config (withPrompt (Text.pack marker)) [Candidate "fixture" ("fixture" :: Text.Text)])
    putMVar finished outcome
  ready <- awaitReady 2000
  throwTo worker UserInterrupt
  outcome <- timeout 2000000 (takeMVar finished)
  pure $
    ready && case outcome of
      Just (Left UserInterrupt) -> True
      _ -> False

-- Exercise enforced/advisory exit behavior through the public command runner.
testProductDiscoveryCli :: IO Bool
testProductDiscoveryCli = withRepositoryPath2 "product discovery CLI" "okf-core/test/fixtures/profiles/product-discovery.dhall" "okf-core/test/fixtures" $ \descriptor fixtures -> do
  let run name enforce =
        try @ExitCode $
          runCommand $
            Validate
              ValidateOptions
                { bundlePath = Just (fixtures </> name),
                  strictMode = True,
                  profilePath = Just descriptor,
                  pickProfile = False,
                  profileEnforce = enforce,
                  logEnforce = True
                }
  valid <- run "profile-product-discovery-valid" True
  invalid <- run "profile-product-discovery-invalid" True
  advisory <- run "profile-product-discovery-invalid" False
  loaded <- loadProfileFile descriptor
  let surfaces = case loaded >>= first (Text.pack . show) . compileProfile of
        Left _ -> False
        Right compiled ->
          let spec = compiledProfileSpec compiled
              detail = Text.unlines (renderProfileDetail "productDiscovery" spec)
              encoded = Text.pack (show (Aeson.toJSON spec))
           in all (`Text.isInfixOf` detail) ["Presence constraints", "Timestamp order", "Membership constraints", "Unique values", "finite-decimal"]
                && all (`Text.isInfixOf` encoded) ["presenceConstraints", "timestampOrderConstraints", "membershipConstraints", "uniqueValuesConstraints"]
  pure (valid == Right () && invalid == Left (ExitFailure 1) && advisory == Right () && surfaces)

testNestedClosureCli :: IO Bool
testNestedClosureCli = withRepositoryPath2 "nested closure CLI" "okf-core/test/fixtures/profiles/nested-closure.dhall" "okf-core/test/fixtures" $ \descriptor fixtures -> do
  let run bundle strict enforce =
        try @ExitCode $
          runCommand $
            Validate
              ValidateOptions
                { bundlePath = Just (fixtures </> bundle),
                  strictMode = strict,
                  profilePath = Just descriptor,
                  pickProfile = False,
                  profileEnforce = enforce,
                  logEnforce = True
                }
  results <-
    sequence
      [ run "profile-nested-closure-valid" True True,
        run "profile-nested-closure-invalid" True True,
        run "profile-nested-closure-invalid" True False,
        run "profile-nested-closure-invalid" False True,
        run "profile-nested-closure-invalid" False False
      ]
  loaded <- loadProfileFile descriptor
  let surfaces = case loaded >>= first (Text.pack . show) . compileProfile of
        Left _ -> False
        Right compiled ->
          let spec = compiledProfileSpec compiled
              detail = Text.unlines (renderProfileDetail "nestedClosure" spec)
              declared = [rule | rule <- spec ^. #frontmatter . #optional] <> [rule | ty <- spec ^. #types, rule <- ty ^. #frontmatter . #optional]
              policies = [KeyMap.lookup "allowUnknownFields" fields | rule <- declared, Just nested <- [rule ^. #elementFields], Aeson.Object fields <- [toJSON nested]]
              objectPolicies = [KeyMap.lookup "allowUnknownFields" fields | rule <- declared, Just nested <- [rule ^. #objectFields], Aeson.Object fields <- [toJSON nested]]
           in "allowUnknownFields: false" `Text.isInfixOf` detail
                && "allowUnknownFields: true" `Text.isInfixOf` detail
                && policies == [Just (Bool False), Just (Bool True)]
                && objectPolicies == [Just (Bool False)]
                && case parseConceptId "note" of
                  Left _ -> False
                  Right cid ->
                    renderProfileViolation
                      compiled
                      []
                      (NestedFieldNotInProfile cid (FieldPath (FieldName "rows" :| [ArrayIndex 3, FieldName "名前"])))
                      == "note: nested field not declared by profile: rows[3].名前"
  pure (results == [Right (), Left (ExitFailure 1), Right (), Left (ExitFailure 1), Right ()] && surfaces)

-- | Run an action with stdout redirected to a file, returning what it printed.
captureStdout :: IO a -> IO (a, Text.Text)
captureStdout = captureHandle stdout

captureHandle :: Handle -> IO a -> IO (a, Text.Text)
captureHandle stream action = do
  temporary <- getTemporaryDirectory
  directory <- createTempDirectory temporary "okf-cli-capture"
  let path = directory </> "stdout"
  result <- withFile path WriteMode $ \handle -> do
    hFlush stream
    saved <- hDuplicate stream
    hDuplicateTo handle stream
    action `finally` (hFlush stream >> hDuplicateTo saved stream >> hClose saved)
  output <- Text.IO.readFile path
  removeDirectoryRecursive directory
  pure (result, output)

-- | @okf profile sweep --json@ on okf-core's two-case sweep fixture: the NDJSON
-- events arrive in order with the published keys; an untested rule exits 1
-- until a manifest documents it, a malformed manifest exits 2, and a case whose
-- expectation is wrong stops the sweep with exit 2 before any relaxation event.
testProfileSweepCli :: IO Bool
testProfileSweepCli = withRepositoryPath2 "profile sweep CLI" "okf-core/test/fixtures/sweep/profile.dhall" "okf-core/test/fixtures/sweep" $ \descriptor fixture -> do
  let sweepWith manifest casesDir =
        captureStdout . try @ExitCode . runCommand . Profile . ProfileSweep $
          ProfileSweepOptions
            { profilePath = descriptor,
              accept = (fixture </> "accept") :| [],
              casesDir = casesDir,
              kinds = Sweep.LegacyKinds,
              json = True,
              only = Nothing,
              exceptionsPath = manifest
            }
      sweep = sweepWith Nothing
      events output = [event | line <- Text.lines output, Just (Aeson.Object event) <- [Aeson.decodeStrictText line]]
      eventName event = KeyMap.lookup "event" event
      hasKeys keys event = all (`KeyMap.member` event) keys
  (completed, output) <- sweep (fixture </> "cases")
  temporary <- getTemporaryDirectory
  broken <- createTempDirectory temporary "okf-cli-sweep-broken"
  createDirectoryIfMissing True (broken </> "note-bad-status" </> "notes")
  copyFile (fixture </> "cases" </> "note-bad-status" </> "notes" </> "bad-status.md") (broken </> "note-bad-status" </> "notes" </> "bad-status.md")
  Text.IO.writeFile (broken </> "expected.json") "{\"note-bad-status\": \"title\"}"
  (faulted, faultOutput) <- sweep broken
  let manifestPath = broken </> "manifest.json"
  Text.IO.writeFile manifestPath "{\"version\": 1, \"exceptions\": [{\"relaxation\": \"profile/required/type#delete\", \"class\": \"shared-family\", \"home\": \"okfCore\", \"rationale\": \"Every profile requires type; the core suite tests it.\"}]}"
  (documented, documentedOutput) <- sweepWith (Just manifestPath) (fixture </> "cases")
  Text.IO.writeFile manifestPath "{\"version\": 1, \"exceptions\": [{\"relaxation\": \"x\", \"class\": \"vibes\", \"rationale\": \"no\"}]}"
  (malformed, _) <- sweepWith (Just manifestPath) (fixture </> "cases")
  removeDirectoryRecursive broken
  let parsed = events output
      relaxations = filter ((== Just "relaxation") . eventName) parsed
      faultEvents = events faultOutput
      outcomesOf events' = [KeyMap.lookup "outcome" event | event <- events', eventName event == Just "relaxation"]
      summaryOf events' = [event | event <- events', eventName event == Just "summary"]
      ok =
        completed == Left (ExitFailure 1)
          && outcomesOf parsed == map (Just . String) ["unprotected", "protected", "protected", "protected", "inert"]
          && [KeyMap.lookup "failing" event | event <- summaryOf parsed] == [Just (toJSON ["profile/required/type#delete" :: Text.Text])]
          && documented == Right ()
          && outcomesOf (events documentedOutput) == map (Just . String) ["exception", "protected", "protected", "protected", "inert"]
          && malformed == Left (ExitFailure 2)
          && map eventName parsed == map (Just . String) (["start", "baseline"] <> replicate 5 "relaxation" <> ["summary"])
          && all (hasKeys ["index", "total", "id", "field", "kind", "outcome", "legacyOutcome", "witness", "witnesses", "facetWitnesses", "coveredBy", "reason", "exception", "elapsedMs"]) relaxations
          && [KeyMap.lookup "legacyOutcome" event | event <- relaxations]
            == map (Just . String) ["UNPROTECTED", "fixture note-missing-title", "fixture note-bad-status", "fixture note-bad-status", "UNPROTECTED"]
          && fmap (KeyMap.lookup "relaxationCount") (listToMaybe parsed) == Just (Just (Number 5))
          && faulted == Left (ExitFailure 2)
          && map eventName faultEvents == map (Just . String) ["start", "baseline", "summary"]
          && [KeyMap.lookup "ok" event | event <- faultEvents, eventName event == Just "baseline"] == [Just (Bool False)]
  unless ok $ do
    putStrLn "FAIL profile sweep CLI"
    Text.IO.putStrLn output
    Text.IO.putStrLn faultOutput
  pure ok
