let okf = ../../okf-core/dhall/package.dhall

let field = okf.mk.FieldRule

let nested = okf.mk.NestedFieldRule

let timestamp =
      \(name : Text) ->
      \(description : Text) ->
            nested.documented name description
        //  { format = Some okf.FieldFormat.OkfTimestamp }

let actor =
      \(name : Text) ->
      \(description : Text) ->
            nested.documented name description
        //  { format = Some okf.FieldFormat.OkfActor }

let event =
      okf.defaults.NestedRules::{
      , required = [ actor "by" "Producer/version or scheme-qualified actor." ]
      , optional = [ timestamp "at" "RFC 3339 instant or UTC calendar date." ]
      }

let verification =
      event
      with required =
            event.required
          # [ timestamp "at" "RFC 3339 instant or UTC calendar date." ]
      with optional = ([] : List okf.NestedFieldRule)

let sources =
      okf.defaults.NestedRules::{
      , required = [ nested.documented "resource" "Artifact or source scope." ]
      , optional =
        [ actor "author" "Who or what produced the source."
        , timestamp "last_modified" "When the source changed."
        ]
      }

let usageWindow =
      okf.defaults.NestedRules::{
      , optional =
        [ timestamp "from" "Start of the observation window."
        , timestamp "to" "End of the observation window."
        ]
      }

let parameters =
      okf.defaults.NestedRules::{
      , required =
        [ nested.documented "name" "Parameter name."
        , nested.documented "type" "Runtime parameter type."
        ]
      }

in  okf.defaults.Profile::{
    , name = "okf-v0-3"
    , description = Some
        "Reference profile for OKF v0.3 concepts and optional families."
    , okfVersion = "0.3"
    , frontmatter = okf.defaults.FrontmatterRules::{
      , required =
        [ field.documented "type" "Concept type. Any nonempty type is accepted."
        ]
      , recommended =
        [ field.documented "title" "Human-readable name of the concept."
        , field.documented "description" "Short summary of the concept."
        ]
      , optional =
        [ field.record "generated" event
        , field.recordOrList "verified" verification
        , field.recordOrList "sources" sources
        , field.record "usage_window" usageWindow
        , field.documented
            "status"
            "Lifecycle status. An absent value means stable."
        ,     field.documented
                "stale_after"
                "Freshness deadline as an instant or UTC date."
          //  { format = Some okf.FieldFormat.OkfTimestamp }
        , field.documented
            "superseded_by"
            "Bundle path to a replacement concept."
        ]
      }
    , types =
      [ okf.defaults.TypeRule::{
        , type = "Attested Computation"
        , frontmatter = okf.defaults.FrontmatterRules::{
          , optional = [ field.recordOrList "parameters" parameters ]
          }
        }
      ]
    }
