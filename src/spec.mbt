// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Precedence layer that supplied the resolved value (`Preset < Config < Env < Cli`).
#derive(Eq, Debug)
pub(all) enum Layer {
  /// Fallback value declared on the `Spec`.
  Preset
  /// Value from the config map.
  Config
  /// Value from the environment map.
  Env
  /// Value from argv; highest priority.
  Cli
}

///|
/// Numeric precedence rank (`Preset=0 < Config=1 < Env=2 < Cli=3`).
pub fn Layer::rank(self : Layer) -> Int32 {
  match self {
    Preset => 0
    Config => 1
    Env => 2
    Cli => 3
  }
}

///|
/// Format a layer name (`Preset`, `Config`, `Env`, or `Cli`).
pub impl Show for Layer with fn output(self, logger) {
  match self {
    Preset => logger.write_string("Preset")
    Config => logger.write_string("Config")
    Env => logger.write_string("Env")
    Cli => logger.write_string("Cli")
  }
}

///|
/// Why CLI specification compilation, parsing, or value conversion was refused.
#derive(Eq, Debug)
pub(all) suberror Refused {
  /// Underlying argument parser rejected flags, options, or arity.
  ParseFailed(String)
  /// String value failed typed conversion for `key`.
  InvalidValue(key~ : String, expected~ : String, got~ : String)
  /// Required option or positional was absent across all layers.
  MissingRequired(String)
  /// Mutually exclusive group or conflicting arguments were provided together.
  GroupConflict(group~ : String, members~ : Array[String])
  /// Required argument group or dependency had no active member.
  MissingGroup(group~ : String, candidates~ : Array[String])
  /// Shell command line ended with an unclosed quote or dangling escape at 1-based `column`.
  UnclosedQuote(quote~ : Char, column~ : Int32)
}

///|
/// Render a refusal variant for diagnostics.
pub impl Show for Refused with fn output(self, logger) {
  match self {
    ParseFailed(msg) => logger.write_string("ParseFailed(\"\{msg}\")")
    InvalidValue(key~, expected~, got~) =>
      logger.write_string(
        "InvalidValue(key=\"\{key}\", expected=\"\{expected}\", got=\"\{got}\")",
      )
    MissingRequired(k) => logger.write_string("MissingRequired(\"\{k}\")")
    GroupConflict(group~, members~) => {
      let joined = members.join(", ")
      logger.write_string(
        "GroupConflict(group=\"\{group}\", members=[\{joined}])",
      )
    }
    MissingGroup(group~, candidates~) => {
      let joined = candidates.join(", ")
      logger.write_string(
        "MissingGroup(group=\"\{group}\", candidates=[\{joined}])",
      )
    }
    UnclosedQuote(quote~, column~) =>
      logger.write_string("UnclosedQuote(quote='\{quote}', column=\{column})")
  }
}

///|
/// Key-value CLI option definition supporting Preset < Config < Env < Cli resolution.
#derive(Eq, Debug)
pub(all) struct OptSpec {
  /// Value key returned by `Resolved::get_string` and its typed siblings.
  name : String
  /// Single-character alias, e.g. `-p`.
  short : Char?
  /// Long name without leading dashes, e.g. `port`.
  long : String?
  /// One-line description shown in help text and completions.
  about : String
  /// Environment variable read for the option value.
  env : String?
  /// Config map key; defaults to `name` when omitted.
  config_key : String?
  /// Preset string used when no higher layer supplies a value.
  default_val : String?
  /// Raise `MissingRequired` when no layer supplies a value.
  required : Bool
  /// Accumulate repeated occurrences in `Resolved::get_strings`.
  multiple : Bool
  /// Accepted by nested subcommands too.
  global : Bool
  /// Additional long aliases accepted on the command line.
  aliases : Array[String]
  /// Hide this option from rendered help, manuals, and shell completions.
  hidden : Bool
  /// Optional deprecation notice shown in help and `KnobSchema`.
  deprecated : String?
  /// Custom help section heading grouping this option separately from `Options:`.
  heading : String?
  /// Optional character delimiter splitting single tokens into multiple values.
  delimiter : Char?
  /// Semantic completion hint propagated to Zsh and Fish completion scripts.
  value_hint : ValueHint
  /// Fixed set of allowed values checked during parsing and advertised in completions.
  possible_values : Array[String]
  /// Names of flags, options, or positionals that cannot be combined with this option.
  conflicts_with : Array[String]
  /// Names of flags, options, or positionals required whenever this option is active.
  requires : Array[String]
  /// Conditional dependencies `(when_value, required_member)` enforced when this option equals `when_value`.
  requires_if : Array[(String, String)]
  /// Mark this option as sensitive so provenance explanations redact its value.
  sensitive : Bool
}

///|
/// Construct an option specification that takes values from any layer.
pub fn OptSpec::of(
  name : String,
  short? : Char,
  long? : String,
  about~ : String = "",
  env? : String,
  config_key? : String,
  default_val? : String,
  required~ : Bool = false,
  multiple~ : Bool = false,
  global~ : Bool = false,
  aliases~ : Array[String] = [],
  hidden~ : Bool = false,
  deprecated? : String,
  heading? : String,
  delimiter? : Char,
  value_hint~ : ValueHint = Unknown,
  possible_values~ : Array[String] = [],
  conflicts_with~ : Array[String] = [],
  requires~ : Array[String] = [],
  requires_if~ : Array[(String, String)] = [],
  sensitive~ : Bool = false,
) -> OptSpec {
  {
    name,
    short,
    long,
    about,
    env,
    config_key,
    default_val,
    required,
    multiple,
    global,
    aliases,
    hidden,
    deprecated,
    heading,
    delimiter,
    value_hint,
    possible_values,
    conflicts_with,
    requires,
    requires_if,
    sensitive,
  }
}

///|
/// Positional argument definition.
#derive(Eq, Debug)
pub(all) struct ArgSpec {
  /// Key returned by `Resolved::get_string` and its typed siblings.
  name : String
  /// One-line description shown in help text.
  about : String
  /// Environment variable read for the positional value.
  env : String?
  /// Config map key; defaults to `name` when omitted.
  config_key : String?
  /// Preset string used when argv and other layers are absent.
  default_val : String?
  /// Reject an invocation that omits this positional.
  required : Bool
  /// Consume one or more values into `Resolved::get_strings`.
  multiple : Bool
  /// Hide this positional from rendered help and manuals.
  hidden : Bool
  /// Optional deprecation notice shown in help and `KnobSchema`.
  deprecated : String?
  /// Semantic completion hint propagated to Zsh and Fish completion scripts.
  value_hint : ValueHint
  /// Fixed set of allowed values checked during parsing.
  possible_values : Array[String]
  /// Names of flags, options, or positionals that cannot be combined with this positional.
  conflicts_with : Array[String]
  /// Names of flags, options, or positionals required whenever this positional is active.
  requires : Array[String]
  /// Mark this positional as sensitive so provenance explanations redact its value.
  sensitive : Bool
}

///|
/// Construct a positional argument specification.
pub fn ArgSpec::of(
  name : String,
  about~ : String = "",
  env? : String,
  config_key? : String,
  default_val? : String,
  required~ : Bool = true,
  multiple~ : Bool = false,
  hidden~ : Bool = false,
  deprecated? : String,
  value_hint~ : ValueHint = Unknown,
  possible_values~ : Array[String] = [],
  conflicts_with~ : Array[String] = [],
  requires~ : Array[String] = [],
  sensitive~ : Bool = false,
) -> ArgSpec {
  {
    name,
    about,
    env,
    config_key,
    default_val,
    required,
    multiple,
    hidden,
    deprecated,
    value_hint,
    possible_values,
    conflicts_with,
    requires,
    sensitive,
  }
}

///|
/// Declarative CLI command tree convertible to `@argparse.Command` and shell completions.
///
/// Supports command aliases, hidden commands, deprecation notices, and `ArgGroup` constraints.
#derive(Eq, Debug)
pub(all) struct Spec {
  /// Command name shown in usage text and matched as a subcommand.
  name : String
  /// Version reported by `--version`; `None` hides the flag.
  version : String?
  /// One-line command description shown in help text.
  about : String
  /// Boolean or counted switch flags accepted by this command.
  flags : Array[FlagSpec]
  /// Value-taking options accepted by this command.
  options : Array[OptSpec]
  /// Positional arguments consumed in declaration order.
  positionals : Array[ArgSpec]
  /// Nested command nodes dispatched by the first free token.
  subcommands : Array[Spec]
  /// Short or alternative names routed to this subcommand.
  aliases : Array[String]
  /// Hide this subcommand from help text, manuals, and shell completions.
  hidden : Bool
  /// Optional deprecation notice shown in help and manuals.
  deprecated : String?
  /// Argument groups enforcing mutual exclusion or co-occurrence constraints.
  groups : Array[ArgGroup]
}

///|
/// Construct a `Spec` command node. Omitted arrays default to empty; omit `version` to hide `--version`.
pub fn Spec::of(
  name : String,
  version? : String,
  about~ : String = "",
  flags~ : Array[FlagSpec] = [],
  options~ : Array[OptSpec] = [],
  positionals~ : Array[ArgSpec] = [],
  subcommands~ : Array[Spec] = [],
  aliases~ : Array[String] = [],
  hidden~ : Bool = false,
  deprecated? : String,
  groups~ : Array[ArgGroup] = [],
) -> Spec {
  {
    name,
    version,
    about,
    flags,
    options,
    positionals,
    subcommands,
    aliases,
    hidden,
    deprecated,
    groups,
  }
}

///|
/// Compose shared flags, options, and argument groups into a copy of this `Spec`.
pub fn Spec::merge_common(
  self : Spec,
  flags~ : Array[FlagSpec] = [],
  options~ : Array[OptSpec] = [],
  groups~ : Array[ArgGroup] = [],
) -> Spec {
  {
    ..self,
    flags: [..self.flags, ..flags],
    options: [..self.options, ..options],
    groups: [..self.groups, ..groups],
  }
}

///|
/// Result of parsing CLI arguments without performing I/O.
pub(all) enum Outcome {
  /// Parsing succeeded; values are ready to read.
  Run(Resolved)
  /// Help was requested; carries rendered help text.
  Help(String)
  /// Version was requested; carries rendered version text.
  Version(String)
  /// Dynamic shell completion was requested via `__complete`; carries ranked candidates.
  Complete(Array[Candidate])
}
