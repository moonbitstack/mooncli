// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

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
  /// When true and non-counted, accepts `--no-<long>` to explicitly negate Env/Config values.
  negatable : Bool
  /// Additional long aliases accepted on the command line.
  aliases : Array[String]
  /// Hide this flag from rendered help, manuals, and shell completions.
  hidden : Bool
  /// Optional deprecation notice shown in help and `KnobSchema`.
  deprecated : String?
  /// Custom help section heading grouping this flag separately from `Options:`.
  heading : String?
  /// Names of flags, options, or positionals that cannot be combined with this flag.
  conflicts_with : Array[String]
  /// Names of flags, options, or positionals required whenever this flag is active.
  requires : Array[String]
  /// Mark this flag as sensitive so provenance explanations redact its value.
  sensitive : Bool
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
  negatable~ : Bool = true,
  aliases~ : Array[String] = [],
  hidden~ : Bool = false,
  deprecated? : String,
  heading? : String,
  conflicts_with~ : Array[String] = [],
  requires~ : Array[String] = [],
  sensitive~ : Bool = false,
) -> FlagSpec {
  {
    name,
    short,
    long,
    about,
    env,
    config_key,
    default_val,
    count,
    global,
    negatable,
    aliases,
    hidden,
    deprecated,
    heading,
    conflicts_with,
    requires,
    sensitive,
  }
}

///|
/// Open Sans-I/O reader for expanding `@args.txt` response-file tokens without host filesystem I/O.
pub(open) trait ResponseReader {
  /// Load the text contents of a response file referenced by `@path`, or `None` if absent.
  fn read_response(Self, path : StringView) -> String?
}

///|
/// In-memory `ResponseReader` backed by a `Map[String, String]` for pure Sans-I/O testing.
#derive(Eq, Debug)
pub(all) struct MapResponseReader {
  /// Mapping from response-file path (without leading `@`) to file contents.
  files : Map[String, String]
}

///|
/// Construct a `MapResponseReader` from a path-to-content map.
pub fn MapResponseReader::of(files : Map[String, String]) -> MapResponseReader {
  { files, }
}

///|
/// Lookup `path` inside the in-memory response-file map.
pub impl ResponseReader for MapResponseReader with fn read_response(self, path) {
  self.files.get(path.to_owned())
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
fn split_delimited(raw : String, delim : Char?) -> Array[String] {
  match delim {
    None => [raw]
    Some(d) => {
      let out : Array[String] = []
      let cur = StringBuilder()
      for ch in raw {
        if ch == d {
          out.push(cur.to_string())
          cur.reset()
        } else {
          cur.write_char(ch)
        }
      }
      out.push(cur.to_string())
      out
    }
  }
}

///|
fn flag_long_names(f : FlagSpec) -> Array[String] {
  let out : Array[String] = []
  if f.long is Some(l) {
    out.push(l)
  }
  for a in f.aliases {
    out.push(a)
  }
  out
}

///|
fn flag_negation_matches(f : FlagSpec, name : String) -> Bool {
  if !f.negatable || f.count {
    return false
  }
  if name == "no-" + f.long.unwrap_or(f.name) {
    return true
  }
  for a in f.aliases {
    if name == "no-" + a {
      return true
    }
  }
  false
}

///|
fn opt_long_matches(o : OptSpec, name : String) -> Bool {
  o.long == Some(name) || o.aliases.contains(name)
}

///|
fn find_flag_long(flags : Array[FlagSpec], key : String) -> FlagSpec? {
  for f in flags {
    if flag_long_names(f).contains(key) {
      return Some(f)
    }
  }
  None
}

///|
fn find_flag_neg(flags : Array[FlagSpec], key : String) -> FlagSpec? {
  for f in flags {
    if flag_negation_matches(f, key) {
      return Some(f)
    }
  }
  None
}

///|
fn find_opt_long(opts : Array[OptSpec], key : String) -> OptSpec? {
  for o in opts {
    if opt_long_matches(o, key) {
      return Some(o)
    }
  }
  None
}

///|
fn find_flag_short(flags : Array[FlagSpec], ch : Char) -> FlagSpec? {
  for f in flags {
    if f.short == Some(ch) {
      return Some(f)
    }
  }
  None
}

///|
fn find_opt_short(opts : Array[OptSpec], ch : Char) -> OptSpec? {
  for o in opts {
    if o.short == Some(ch) {
      return Some(o)
    }
  }
  None
}

///|
fn find_subcommand(spec : Spec, tok : String) -> Spec? {
  for sc in spec.subcommands {
    if sc.name == tok || sc.aliases.contains(tok) {
      return Some(sc)
    }
  }
  None
}

///|
fn expand_response_rec(
  argv : ArrayView[String],
  reader : &ResponseReader,
  max_depth : Int32,
  depth : Int32,
  dialect : QuoteStyle,
  active_stack : Array[String],
  out : Array[String],
) -> Unit raise Refused {
  let mut past_sep = false
  for tok in argv {
    if tok == "--" {
      past_sep = true
      out.push(tok)
      continue
    }
    if !past_sep && tok.length() > 1 && tok[0] == '@' {
      let path = tok[1:].to_owned()
      if depth >= max_depth || active_stack.contains(path) {
        raise ParseFailed("response file recursion limit exceeded: \{path}")
      }
      match reader.read_response(path[:]) {
        None => raise ParseFailed("response file not found: \{path}")
        Some(content) => {
          let next_stack = [..active_stack, path]
          for raw_line in content.split("\n") {
            let line = raw_line.trim().to_owned()
            if line == "" || line[0] == '#' {
              continue
            }
            let tokens = split_cmdline(line[:], dialect~)
            expand_response_rec(
              tokens[:],
              reader,
              max_depth,
              depth + 1,
              dialect,
              next_stack,
              out,
            )
          }
        }
      }
      continue
    }
    out.push(tok)
  }
}

///|
fn parse_flag_bool_layer(
  raw : String?,
  name : String,
  env_key : String?,
  strict : Bool,
) -> String? raise Refused {
  match raw {
    None => None
    Some(v) =>
      match parse_bool_str(v) {
        Some(bv) => Some(if bv { "true" } else { "false" })
        None =>
          if !strict {
            None
          } else if env_key is Some(ek) {
            raise ParseFailed("invalid boolean for \{ek}: \{v}")
          } else {
            raise InvalidValue(key=name, expected="Bool", got=v)
          }
      }
  }
}

///|
fn resolve_flag_entries(
  spec : Spec,
  g_flags : Array[FlagSpec],
  st : ScanState,
  ctx : ParseCtx,
  p_fc : Map[String, Int32],
  p_fv : Map[String, Bool],
  sub : (String, Resolved)?,
  acc : ResolveAcc,
) -> Unit raise Refused {
  for f in [..spec.flags, ..g_flags] {
    let sens = f.sensitive || is_sensitive_name(f.name, f.env)
    acc.sensitive.set(f.name, sens)
    if f.env is Some(ek) {
      acc.env_keys.set(f.name, ek)
    }
    let cfg_s = parse_flag_bool_layer(
      ctx.config.get(f.config_key.unwrap_or(f.name)),
      f.name,
      None,
      ctx.strict,
    )
    let env_s = parse_flag_bool_layer(
      f.env.bind(fn(ek) { ctx.env.get(ek) }),
      f.name,
      f.env,
      ctx.strict,
    )
    let mut raw_c = st.flag_counts.get(f.name).unwrap_or(0)
    let mut cli_vs : Array[String]? = if st.flag_cli.get(f.name) is Some(true) {
      let b = st.flag_vals.get(f.name).unwrap_or(true)
      Some([if b { "true" } else { "false" }])
    } else if p_fv.get(f.name) is Some(pv) {
      raw_c += p_fc.get(f.name).unwrap_or(0)
      Some([if pv { "true" } else { "false" }])
    } else {
      None
    }
    if f.global && sub is Some((_, sr)) && sr.layer_of(f.name) == Some(Cli) {
      if st.flag_cli.get(f.name) is Some(true) {
        raw_c = sr.count(f.name)
      } else {
        raw_c += sr.count(f.name) - p_fc.get(f.name).unwrap_or(0)
        cli_vs = Some([if sr.flag(f.name) { "true" } else { "false" }])
      }
    }
    let inp : LayerInput = {
      key: f.name,
      env_key: f.env,
      config_key: f.config_key,
      delim: None,
      preset: Some(if f.default_val { "true" } else { "false" }),
      cfg: cfg_s,
      env: env_s,
      cli: cli_vs,
      sensitive: sens,
    }
    if resolve_value_layers(inp, ctx, acc.prov, acc.history) is Some((vs, lay)) {
      acc.flags.set(f.name, vs.length() > 0 && vs[vs.length() - 1] == "true")
      acc.counts.set(f.name, raw_c)
      acc.layers.set(f.name, lay)
    }
  }
}

///|
/// Expand `@file` response-file tokens in `argv` using a Sans-I/O `ResponseReader`.
/// Tokens after `--` are passed through verbatim without response-file expansion.
pub fn expand_response_files(
  argv : ArrayView[String],
  reader : &ResponseReader,
  max_depth~ : Int32 = 8,
  dialect~ : QuoteStyle = Posix,
) -> Array[String] raise Refused {
  let out : Array[String] = []
  expand_response_rec(argv, reader, max_depth, 0, dialect, [], out)
  out
}
