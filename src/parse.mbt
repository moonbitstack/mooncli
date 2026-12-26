// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct ScanState {
  flag_counts : Map[String, Int32]
  flag_vals : Map[String, Bool]
  flag_cli : Map[String, Bool]
  opt_vals : Map[String, Array[String]]
  pos_tokens : Array[String]
  mut sub_match : (Spec, Array[String])?
  mut early : Outcome?
}

///|
fn record_opt_cli(st : ScanState, o : OptSpec, raw : String) -> Unit {
  let arr = match st.opt_vals.get(o.name) {
    Some(existing) if o.multiple || o.delimiter is Some(_) => existing
    _ => []
  }
  for p in split_delimited(raw, o.delimiter) {
    arr.push(p)
  }
  st.opt_vals.set(o.name, arr)
}

///|
fn record_flag_cli(st : ScanState, name : String, val : Bool) -> Unit {
  st.flag_counts.set(
    name,
    if val {
      st.flag_counts.get(name).unwrap_or(0) + 1
    } else {
      0
    },
  )
  st.flag_vals.set(name, val)
  st.flag_cli.set(name, true)
}

///|
fn scan_long_token(
  spec : Spec,
  tok : String,
  argv : ArrayView[String],
  idx : Int32,
  all_flags : Array[FlagSpec],
  all_opts : Array[OptSpec],
  strict : Bool,
  st : ScanState,
) -> Int32 raise Refused {
  let body = tok[2:].to_owned()
  let (key, iv) = match body.split_once("=") {
    Some((k, v)) => (k.to_owned(), Some(v.to_owned()))
    None => (body, None)
  }
  if key == "help" && iv is None && find_flag_long(all_flags, "help") is None {
    st.early = Some(Help(spec.help()))
    return idx + 1
  }
  if key == "version" &&
    iv is None &&
    spec.version is Some(v) &&
    find_flag_long(all_flags, "version") is None {
    st.early = Some(Version(v))
    return idx + 1
  }
  let matched = match find_flag_long(all_flags, key) {
    Some(f) => Some((f, true))
    None => find_flag_neg(all_flags, key).map(fn(f) { (f, false) })
  }
  if matched is Some((f, bv)) {
    if iv is Some(v) {
      if strict {
        raise ParseFailed("flag '--\{key}' does not accept value '\{v}'")
      }
    } else {
      record_flag_cli(st, f.name, bv)
    }
    return idx + 1
  }
  if find_opt_long(all_opts, key) is Some(o) {
    if iv is Some(v) {
      record_opt_cli(st, o, v)
      return idx + 1
    }
    if idx + 1 < argv.length() {
      record_opt_cli(st, o, argv[idx + 1])
      return idx + 2
    }
    if strict {
      raise ParseFailed("option '--\{key}' requires a value")
    }
    return idx + 1
  }
  if strict {
    let sug = match suggest_flag(spec, "--" + key) {
      Some(s) => "; did you mean '\{s}'?"
      None => ""
    }
    raise ParseFailed("unknown flag '--\{key}'\{sug}")
  }
  idx + 1
}

///|
fn scan_short_cluster(
  spec : Spec,
  tok : String,
  argv : ArrayView[String],
  idx : Int32,
  all_flags : Array[FlagSpec],
  all_opts : Array[OptSpec],
  strict : Bool,
  st : ScanState,
) -> Int32 raise Refused {
  let chars = tok.to_array()
  for j = 1; j < chars.length(); j = j + 1 {
    let ch = chars[j]
    if ch == 'h' &&
      find_flag_short(all_flags, 'h') is None &&
      find_opt_short(all_opts, 'h') is None {
      st.early = Some(Help(spec.help()))
      return idx + 1
    }
    if ch == 'V' &&
      spec.version is Some(v) &&
      find_flag_short(all_flags, 'V') is None &&
      find_opt_short(all_opts, 'V') is None {
      st.early = Some(Version(v))
      return idx + 1
    }
    if find_flag_short(all_flags, ch) is Some(f) {
      record_flag_cli(st, f.name, true)
      continue
    }
    if find_opt_short(all_opts, ch) is Some(o) {
      if j + 1 < chars.length() {
        record_opt_cli(st, o, tok[j + 1:].to_owned())
        return idx + 1
      }
      if idx + 1 < argv.length() {
        record_opt_cli(st, o, argv[idx + 1])
        return idx + 2
      }
      if strict {
        raise ParseFailed("option '-\{ch}' requires a value")
      }
      return idx + 1
    }
    if strict {
      raise ParseFailed("unknown flag '-\{ch}'")
    }
  }
  idx + 1
}

///|
fn scan_argv(
  spec : Spec,
  argv : ArrayView[String],
  g_flags : Array[FlagSpec],
  g_opts : Array[OptSpec],
  strict : Bool,
) -> ScanState raise Refused {
  let st : ScanState = {
    flag_counts: Map([]),
    flag_vals: Map([]),
    flag_cli: Map([]),
    opt_vals: Map([]),
    pos_tokens: [],
    sub_match: None,
    early: None,
  }
  let all_flags = [..spec.flags, ..g_flags]
  let all_opts = [..spec.options, ..g_opts]
  let n = argv.length()
  let mut i = 0
  let mut past_sep = false
  while i < n {
    let tok = argv[i]
    if past_sep {
      st.pos_tokens.push(tok)
      i += 1
    } else if tok == "--" {
      past_sep = true
      i += 1
    } else if tok.length() > 2 && tok.has_prefix("--") {
      i = scan_long_token(spec, tok, argv, i, all_flags, all_opts, strict, st)
      if st.early is Some(_) {
        return st
      }
    } else if tok.length() >= 2 && tok[0] == '-' {
      i = scan_short_cluster(
        spec, tok, argv, i, all_flags, all_opts, strict, st,
      )
      if st.early is Some(_) {
        return st
      }
    } else if st.pos_tokens.is_empty() && spec.subcommands.length() > 0 {
      if tok == "help" && find_subcommand(spec, "help") is None {
        let target = if i + 1 < n {
          find_subcommand(spec, argv[i + 1]).unwrap_or(spec)
        } else {
          spec
        }
        st.early = Some(Help(target.help()))
        return st
      }
      if find_subcommand(spec, tok) is Some(sc) {
        st.sub_match = Some((sc, argv[i + 1:].to_owned()))
        return st
      }
      if spec.positionals.is_empty() && strict {
        let sug = match suggest_subcommand(spec, tok) {
          Some(s) => "; did you mean '\{s}'?"
          None => ""
        }
        raise ParseFailed("unknown subcommand '\{tok}'\{sug}")
      }
      st.pos_tokens.push(tok)
      i += 1
    } else {
      st.pos_tokens.push(tok)
      i += 1
    }
  }
  st
}

///|
fn resolve_spec(
  spec : Spec,
  argv : ArrayView[String],
  ctx : ParseCtx,
  g_flags : Array[FlagSpec],
  g_opts : Array[OptSpec],
  p_fc : Map[String, Int32],
  p_fv : Map[String, Bool],
  p_ov : Map[String, Array[String]],
) -> Outcome raise Refused {
  let st = scan_argv(spec, argv, g_flags, g_opts, ctx.strict)
  if st.early is Some(out) {
    return out
  }
  let acc = ResolveAcc::new()
  let next_gf = [..g_flags]
  let c_fc : Map[String, Int32] = Map([])
  let c_fv : Map[String, Bool] = Map([])
  for f in spec.flags {
    if f.global {
      next_gf.push(f)
      if st.flag_cli.get(f.name) is Some(true) {
        c_fc.set(f.name, st.flag_counts.get(f.name).unwrap_or(0))
        c_fv.set(f.name, st.flag_vals.get(f.name).unwrap_or(true))
      }
    }
  }
  let next_go = [..g_opts]
  let c_ov : Map[String, Array[String]] = Map([])
  for o in spec.options {
    if o.global {
      next_go.push(o)
      if st.opt_vals.get(o.name) is Some(vs) {
        c_ov.set(o.name, vs)
      }
    }
  }
  let sub : (String, Resolved)? = match st.sub_match {
    Some((sc, rest)) =>
      match resolve_spec(sc, rest[:], ctx, next_gf, next_go, c_fc, c_fv, c_ov) {
        Run(sr) => Some((sc.name, sr))
        other => return other
      }
    None => None
  }
  resolve_flag_entries(spec, g_flags, st, ctx, p_fc, p_fv, sub, acc)
  for o in [..spec.options, ..g_opts] {
    let mut cli_v = match st.opt_vals.get(o.name) {
      Some(v) => Some(v)
      None => p_ov.get(o.name)
    }
    if o.global &&
      st.opt_vals.get(o.name) is None &&
      sub is Some((_, sr)) &&
      sr.layer_of(o.name) == Some(Cli) {
      cli_v = Some(sr.get_strings(o.name).to_owned())
    }
    bind_value_item(
      {
        key: o.name,
        env_key: o.env,
        config_key: o.config_key,
        delim: o.delimiter,
        preset: o.default_val,
        cfg: ctx.config.get(o.config_key.unwrap_or(o.name)),
        env: o.env.bind(fn(ek) { ctx.env.get(ek) }),
        cli: cli_v,
        sensitive: o.sensitive || is_sensitive_name(o.name, o.env),
      },
      o.required,
      o.possible_values,
      ctx,
      acc,
    )
  }
  let mut p_idx = 0
  for a in spec.positionals {
    let cli_v : Array[String]? = if a.multiple && p_idx < st.pos_tokens.length() {
      let rest = st.pos_tokens[p_idx:].to_owned()
      p_idx = st.pos_tokens.length()
      Some(rest)
    } else if !a.multiple && p_idx < st.pos_tokens.length() {
      let tok = st.pos_tokens[p_idx]
      p_idx += 1
      Some([tok])
    } else {
      None
    }
    bind_value_item(
      {
        key: a.name,
        env_key: a.env,
        config_key: a.config_key,
        delim: None,
        preset: a.default_val,
        cfg: ctx.config.get(a.config_key.unwrap_or(a.name)),
        env: a.env.bind(fn(ek) { ctx.env.get(ek) }),
        cli: cli_v,
        sensitive: a.sensitive || is_sensitive_name(a.name, a.env),
      },
      a.required,
      a.possible_values,
      ctx,
      acc,
    )
  }
  if ctx.strict && p_idx < st.pos_tokens.length() {
    raise ParseFailed("unexpected argument '\{st.pos_tokens[p_idx]}'")
  }
  let res = acc.finish(sub)
  if ctx.strict {
    spec.validate_groups(res)
  }
  Run(res)
}

///|
/// Parse command-line arguments and merge `Preset < Config < Env < Cli` without I/O.
/// Boolean flags automatically accept `--no-<long>` to explicitly negate Env/Config
/// defaults at the `Cli` precedence layer.
///
/// Supports POSIX short flag clustering (`-vvf out`), `--opt=val`, `--` verbatim tails,
/// `@file` response-file expansion via `response_reader`, dynamic `__complete` callbacks,
/// `ArgGroup` validation, and custom `@moonknob.{Wins, OnClash}` layer arbitration.
pub fn Spec::parse(
  self : Spec,
  argv : ArrayView[String],
  env~ : Map[String, String] = Map([]),
  config~ : Map[String, String] = Map([]),
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[Array[String]] = Ignore,
  response_reader? : &ResponseReader,
  completer? : &Completer,
) -> Outcome raise Refused {
  if argv.length() >= 1 && argv[0] == "__complete" {
    let words = if argv.length() >= 2 { argv[2:] } else { [][:] }
    return Complete(self.complete_words(words, env~, config~, completer?))
  }
  let expanded : Array[String] = match response_reader {
    Some(reader) => expand_response_files(argv, reader)
    None => argv.to_owned()
  }
  let ctx : ParseCtx = { env, config, wins, clash, strict: true, }
  resolve_spec(self, expanded[:], ctx, [], [], Map([]), Map([]), Map([]))
}
