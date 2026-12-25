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
  }
}

///|
/// Boolean or counted switch flag definition.
#derive(Eq, Debug)
pub(all) struct FlagSpec {
  /// Value key returned by `Resolved::flag` and `Resolved::count`.
  name : String
  /// Single-character alias, e.g. `-v`.
  short : Char?
  /// Long name without leading dashes, e.g. `verbose`.
  long : String?
  /// One-line description shown in help text and completions.
  about : String
  /// Environment variable read when the flag is absent from argv and config.
  env : String?
  /// Config map key; defaults to `name` when omitted.
  config_key : String?
  /// Boolean value used when no layer supplies the flag.
  default_val : Bool
  /// When true, repeated occurrences accumulate in `Resolved::count`.
  count : Bool
  /// When true, the flag is accepted by nested subcommands too.
  global : Bool
}

///|
/// Construct a boolean flag specification; set `count=true` for repeatable flags.
pub fn FlagSpec::of(
  name : String,
  short? : Char,
  long? : String,
  about~ : String = "",
  env? : String,
  config_key? : String,
  default_val~ : Bool = false,
  count~ : Bool = false,
  global~ : Bool = false,
) -> FlagSpec {
  { name, short, long, about, env, config_key, default_val, count, global, }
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
) -> ArgSpec {
  { name, about, env, config_key, default_val, required, multiple, }
}

///|
/// Declarative CLI command tree convertible to `@argparse.Command` and shell completions.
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
) -> Spec {
  { name, version, about, flags, options, positionals, subcommands, }
}

///|
/// Resolved value map tracking each key's winning layer (`Preset < Config < Env < Cli`).
struct Resolved {
  flags : Map[String, Bool]
  counts : Map[String, Int32]
  values : Map[String, Array[String]]
  layers : Map[String, Layer]
  sub : (String, Resolved)?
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
}

///|
fn Spec::to_argparse(self : Spec) -> @argparse.Command {
  let flags = self.flags.map(fn(f) {
    let action : @argparse.FlagAction = if f.count { Count } else { SetTrue }
    @argparse.FlagArg(
      f.name,
      short?=f.short,
      long?=f.long.map(fn(s) { s[:] }),
      about=f.about,
      action~,
      env?=f.env.map(fn(s) { s[:] }),
      global=f.global,
    )
  })
  let options = self.options.map(fn(o) {
    let defs : ArrayView[String]? = match o.default_val {
      Some(d) => Some([d][:])
      None => None
    }
    let action : @argparse.OptionAction = if o.multiple { Append } else { Set }
    @argparse.OptionArg(
      o.name,
      short?=o.short,
      long?=o.long.map(fn(s) { s[:] }),
      about=o.about,
      action~,
      env?=o.env.map(fn(s) { s[:] }),
      default_values?=defs,
      global=o.global,
    )
  })
  let positionals = self.positionals.map(fn(a) {
    let defs : ArrayView[String]? = match a.default_val {
      Some(d) => Some([d][:])
      None => None
    }
    let num_args = if a.multiple {
      @argparse.ValueRange(lower=if a.required { 1 } else { 0 })
    } else {
      @argparse.ValueRange::single()
    }
    @argparse.PositionArg(
      a.name,
      about=a.about,
      env?=a.env.map(fn(s) { s[:] }),
      default_values?=defs,
      num_args~,
    )
  })
  let subcommands = self.subcommands.map(fn(s) { s.to_argparse() })
  @argparse.Command(
    self.name,
    version?=self.version.map(fn(s) { s[:] }),
    about=self.about,
    flags~,
    options~,
    positionals~,
    subcommands~,
  )
}

///|
fn pick_layer(
  key : String,
  preset : Array[String]?,
  cfg_val : String?,
  env_val : String?,
  cli_val : Array[String]?,
  cli_src : @argparse.ValueSource?,
) -> (Array[String]?, Layer)? {
  // Precedence lattice: Preset < Config < Env < Cli.
  // Use @moonknob.Merge pairwise with Wins::Extra (`Preset -> Config -> Env -> Cli`).
  let mut cur_vals : Array[String]? = preset
  let mut cur_layer : Layer? = match preset {
    Some(_) => Some(Preset)
    None => None
  }
  match cfg_val {
    Some(cv) => {
      let m = @moonknob.Merge::new(Extra)
      let base = cur_vals.unwrap_or([])
      cur_vals = Some(m.pick(key, base, Some([cv])))
      cur_layer = Some(Config)
    }
    None => ()
  }
  match env_val {
    Some(ev) => {
      let m = @moonknob.Merge::new(Extra)
      let base = cur_vals.unwrap_or([])
      cur_vals = Some(m.pick(key, base, Some([ev])))
      cur_layer = Some(Env)
    }
    None => ()
  }
  match (cli_val, cli_src) {
    (Some(vals), Some(Argv)) => {
      let m = @moonknob.Merge::new(Extra)
      let base = cur_vals.unwrap_or([])
      cur_vals = Some(m.pick(key, base, Some(vals)))
      cur_layer = Some(Cli)
    }
    (Some(vals), Some(Env)) => {
      let m = @moonknob.Merge::new(Extra)
      let base = cur_vals.unwrap_or([])
      cur_vals = Some(m.pick(key, base, Some(vals)))
      cur_layer = Some(Env)
    }
    (Some(vals), Some(Default)) | (Some(vals), None) =>
      if cur_vals is None {
        cur_vals = Some(vals)
        cur_layer = Some(Preset)
      }
    (None, _) => ()
  }
  match (cur_vals, cur_layer) {
    (Some(v), Some(l)) => Some((Some(v), l))
    _ => None
  }
}

///|
fn resolve_matches(
  spec : Spec,
  matches : @argparse.Matches,
  env : Map[String, String],
  config : Map[String, String],
  negated : Map[String, Bool],
) -> Resolved raise Refused {
  let flags : Map[String, Bool] = Map([])
  let counts : Map[String, Int32] = Map([])
  let values : Map[String, Array[String]] = Map([])
  let layers : Map[String, Layer] = Map([])

  for f in spec.flags {
    let mut b = f.default_val
    let mut layer = Preset
    let cfg_k = f.config_key.unwrap_or(f.name)
    match config.get(cfg_k) {
      Some(v) =>
        match parse_bool_str(v) {
          Some(bv) => {
            b = bv
            layer = Config
          }
          None => raise InvalidValue(key=f.name, expected="Bool", got=v)
        }
      None => ()
    }
    match f.env {
      Some(ek) =>
        match env.get(ek) {
          Some(ev) =>
            match parse_bool_str(ev) {
              Some(bv) => {
                b = bv
                layer = Env
              }
              None => raise InvalidValue(key=f.name, expected="Bool", got=ev)
            }
          None => ()
        }
      None => ()
    }
    let raw_count = matches.flag_counts.get(f.name).unwrap_or(0).to_int()
    if matches.sources.get(f.name) is Some(Argv) {
      b = matches.flags.get(f.name).unwrap_or(true)
      layer = Cli
    }
    if negated.get(f.name) is Some(true) {
      b = false
      layer = Cli
    }
    flags.set(f.name, b)
    counts.set(f.name, raw_count)
    layers.set(f.name, layer)
  }

  for o in spec.options {
    let preset : Array[String]? = match o.default_val {
      Some(d) => Some([d])
      None => None
    }
    let cfg_k = o.config_key.unwrap_or(o.name)
    let cfg_v = config.get(cfg_k)
    let env_v = match o.env {
      Some(ek) => env.get(ek)
      None => None
    }
    let cli_v = matches.values.get(o.name)
    let cli_s = matches.sources.get(o.name)
    match pick_layer(o.name, preset, cfg_v, env_v, cli_v, cli_s) {
      Some((Some(vs), lay)) => {
        values.set(o.name, vs)
        layers.set(o.name, lay)
      }
      _ => if o.required { raise MissingRequired(o.name) }
    }
  }

  for a in spec.positionals {
    let preset : Array[String]? = match a.default_val {
      Some(d) => Some([d])
      None => None
    }
    let cfg_k = a.config_key.unwrap_or(a.name)
    let cfg_v = config.get(cfg_k)
    let env_v = match a.env {
      Some(ek) => env.get(ek)
      None => None
    }
    let cli_v = matches.values.get(a.name)
    let cli_s = matches.sources.get(a.name)
    match pick_layer(a.name, preset, cfg_v, env_v, cli_v, cli_s) {
      Some((Some(vs), lay)) => {
        values.set(a.name, vs)
        layers.set(a.name, lay)
      }
      _ => if a.required { raise MissingRequired(a.name) }
    }
  }

  let sub : (String, Resolved)? = match matches.subcommand {
    Some((sub_name, sub_matches)) => {
      let mut sub_spec : Spec? = None
      for candidate in spec.subcommands {
        if candidate.name == sub_name {
          sub_spec = Some(candidate)
          break
        }
      }
      match sub_spec {
        Some(sc) =>
          Some(
            (sub_name, resolve_matches(sc, sub_matches, env, config, negated)),
          )
        None => None
      }
    }
    None => None
  }

  { flags, counts, values, layers, sub, }
}

///|
fn parse_bool_str(s : StringView) -> Bool? {
  match s.to_owned().to_lower() {
    "true" | "1" | "yes" | "on" => Some(true)
    "false" | "0" | "no" | "off" => Some(false)
    _ => None
  }
}

///|
fn collect_flag_negations(spec : Spec, out : Map[String, String]) -> Unit {
  for f in spec.flags {
    if !f.count {
      let long_name = f.long.unwrap_or(f.name)
      out["--no-" + long_name] = f.name
    }
  }
  for sc in spec.subcommands {
    collect_flag_negations(sc, out)
  }
}

///|
fn extract_negated_flags(
  spec : Spec,
  argv : ArrayView[String],
) -> (Array[String], Map[String, Bool]) {
  let neg_map : Map[String, String] = Map([])
  collect_flag_negations(spec, neg_map)
  let filtered : Array[String] = []
  let negated : Map[String, Bool] = Map([])
  let mut past_sep = false
  for tok in argv {
    if tok == "--" {
      past_sep = true
      filtered.push(tok)
      continue
    }
    if !past_sep {
      match neg_map.get(tok) {
        Some(fname) => {
          negated[fname] = true
          continue
        }
        None => ()
      }
    }
    filtered.push(tok)
  }
  (filtered, negated)
}

///|
/// Parse command-line arguments and merge `Preset < Config < Env < Cli` without I/O.
/// Boolean flags automatically accept `--no-<long>` to explicitly negate Env/Config
/// defaults at the `Cli` precedence layer.
pub fn Spec::parse(
  self : Spec,
  argv : ArrayView[String],
  env~ : Map[String, String] = Map([]),
  config~ : Map[String, String] = Map([]),
) -> Outcome raise Refused {
  let (clean_argv, negated) = extract_negated_flags(self, argv)
  let cmd = self.to_argparse()
  match cmd.parse_outcome(argv=clean_argv[:], env~) {
    Parsed(m) => Run(resolve_matches(self, m, env, config, negated))
    Help(text) => Help(text)
    Version(text) => Version(text)
    Failed(err) => raise ParseFailed("\{err}")
  }
}

///|
/// Render generated help text for this command specification.
pub fn Spec::help(self : Spec) -> String {
  self.to_argparse().render_help()
}

///|
fn wrap_line(line : String, width : Int32) -> Array[String] {
  if width < 20 || line.length() <= width {
    return [line]
  }
  let mut indent = 0
  let chars = line.to_array()
  while indent < chars.length() && chars[indent] == ' ' {
    indent += 1
  }
  let pad = String::make(if indent < width - 10 { indent } else { 2 }, ' ')
  let words : Array[String] = []
  let cur = StringBuilder()
  for i = indent; i < chars.length(); i = i + 1 {
    if chars[i] == ' ' {
      if !cur.is_empty() {
        words.push(cur.to_string())
        cur.reset()
      }
    } else {
      cur.write_char(chars[i])
    }
  }
  if !cur.is_empty() {
    words.push(cur.to_string())
  }
  if words.is_empty() {
    return [line]
  }
  let out : Array[String] = []
  let buf = StringBuilder()
  buf.write_string(pad)
  buf.write_string(words[0])
  for i = 1; i < words.length(); i = i + 1 {
    let w = words[i]
    if buf.to_string().length() + 1 + w.length() > width {
      out.push(buf.to_string())
      buf.reset()
      buf.write_string(pad)
      buf.write_string(w)
    } else {
      buf.write_char(' ')
      buf.write_string(w)
    }
  }
  out.push(buf.to_string())
  out
}

///|
/// Render help text wrapped to a terminal column `width` (minimum 20 columns).
pub fn Spec::help_width(self : Spec, width~ : Int32 = 80) -> String {
  let raw = self.help()
  let out : Array[String] = []
  for ln in raw.split("\n") {
    for wrapped in wrap_line(ln.to_owned(), width) {
      out.push(wrapped)
    }
  }
  out.join("\n")
}

///|
/// Validate resolved option values against allowed choice sets, raising
/// `InvalidValue` on the first disallowed value.
pub fn Spec::validate_choices(
  self : Spec,
  resolved : Resolved,
  choices : Map[String, Array[String]],
) -> Unit raise Refused {
  let _ = self
  for key, allowed in choices {
    for v in resolved.get_strings(key) {
      if !allowed.contains(v) {
        raise InvalidValue(key~, expected=allowed.join("|"), got=v)
      }
    }
  }
}

///|
/// Lookup a boolean flag value.
pub fn Resolved::flag(self : Resolved, name : String) -> Bool {
  self.flags.get(name).unwrap_or(false)
}

///|
/// Lookup an occurrence count for counted flags (such as `-vvv`).
pub fn Resolved::count(self : Resolved, name : String) -> Int32 {
  self.counts.get(name).unwrap_or(0)
}

///|
/// Return the final winning `Layer` for a flag, option, or positional key.
pub fn Resolved::layer_of(self : Resolved, name : String) -> Layer? {
  self.layers.get(name)
}

///|
/// Lookup a single string value (last value when appended).
pub fn Resolved::get_string(self : Resolved, name : String) -> String? {
  match self.values.get(name) {
    Some(vs) if vs.length() > 0 => Some(vs[vs.length() - 1])
    _ => None
  }
}

///|
/// Require a string value, raising `MissingRequired` if absent.
pub fn Resolved::require_string(
  self : Resolved,
  name : String,
) -> String raise Refused {
  match self.get_string(name) {
    Some(s) => s
    None => raise MissingRequired(name)
  }
}

///|
/// Lookup all string values for an appended/multi-arg option or positional.
pub fn Resolved::get_strings(
  self : Resolved,
  name : String,
) -> ArrayView[String] {
  match self.values.get(name) {
    Some(vs) => vs[:]
    None => [][:]
  }
}

///|
/// Parse an integer value for `name`, raising `InvalidValue` on syntax error.
pub fn Resolved::get_int(
  self : Resolved,
  name : String,
) -> Int32? raise Refused {
  match self.get_string(name) {
    Some(s) => {
      let v = @string.parse_int(s) catch {
        _ => raise InvalidValue(key=name, expected="Int", got=s)
      }
      Some(v)
    }
    None => None
  }
}

///|
/// Parse a 64-bit integer value for `name`.
pub fn Resolved::get_int64(
  self : Resolved,
  name : String,
) -> Int64? raise Refused {
  match self.get_string(name) {
    Some(s) => {
      let v = @string.parse_int64(s) catch {
        _ => raise InvalidValue(key=name, expected="Int64", got=s)
      }
      Some(v)
    }
    None => None
  }
}

///|
/// Parse a floating-point value for `name`.
pub fn Resolved::get_double(
  self : Resolved,
  name : String,
) -> Double? raise Refused {
  match self.get_string(name) {
    Some(s) => {
      let v = @string.parse_double(s) catch {
        _ => raise InvalidValue(key=name, expected="Double", got=s)
      }
      Some(v)
    }
    None => None
  }
}

///|
/// Parse a boolean flag or string option (`true`/`false`/`1`/`0`/`yes`/`no`).
pub fn Resolved::get_bool(
  self : Resolved,
  name : String,
) -> Bool? raise Refused {
  match self.get_string(name) {
    Some(s) =>
      match parse_bool_str(s) {
        Some(b) => Some(b)
        None => raise InvalidValue(key=name, expected="Bool", got=s)
      }
    None =>
      match self.flags.get(name) {
        Some(b) => Some(b)
        None => None
      }
  }
}

///|
/// Matched subcommand name and its nested `Resolved` values, if invoked.
pub fn Resolved::subcommand(self : Resolved) -> (String, Resolved)? {
  self.sub
}
