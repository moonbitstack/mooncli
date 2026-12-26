// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Shell completion hint describing the semantic kind of an option or positional value.
#derive(Eq, Debug)
pub(all) enum ValueHint {
  /// No special shell completion hint.
  Unknown
  /// Any filesystem path (file or directory).
  AnyPath
  /// Regular file path.
  FilePath
  /// Directory path.
  DirPath
  /// Uniform Resource Locator.
  Url
  /// Network hostname.
  Hostname
  /// Executable command name.
  CommandName
}

///|
/// Format a `ValueHint` variant name.
pub impl Show for ValueHint with fn output(self, logger) {
  match self {
    Unknown => logger.write_string("Unknown")
    AnyPath => logger.write_string("AnyPath")
    FilePath => logger.write_string("FilePath")
    DirPath => logger.write_string("DirPath")
    Url => logger.write_string("Url")
    Hostname => logger.write_string("Hostname")
    CommandName => logger.write_string("CommandName")
  }
}

///|
/// Single completion candidate produced by static analysis or a dynamic `Completer`.
#derive(Eq, Debug)
pub(all) struct Candidate {
  /// Token value inserted into the shell command line.
  value : String
  /// Short description displayed alongside `value` by shells that support descriptions.
  description : String
}

///|
/// Construct a completion `Candidate` with an optional human-readable description.
pub fn Candidate::of(value : String, description~ : String = "") -> Candidate {
  { value, description, }
}

///|
/// Format a completion candidate for diagnostics.
pub impl Show for Candidate with fn output(self, logger) {
  if self.description == "" {
    logger.write_string(self.value)
  } else {
    logger.write_string("\{self.value}\t\{self.description}")
  }
}

///|
/// Open dynamic completion callback invoked when `Spec::parse` receives `__complete <shell> <words...>`.
pub(open) trait Completer {
  /// Compute dynamic candidates matching `prefix` given the partial command context `ctx`.
  fn complete_word(Self, prefix~ : StringView, ctx~ : Resolved) -> Array[
    Candidate,
  ]
}

///|
fn find_opt_by_token(spec : Spec, tok : String) -> OptSpec? {
  if tok.length() > 2 && tok.has_prefix("--") {
    return find_opt_long(spec.options, tok[2:].to_owned())
  }
  if tok.length() == 2 && tok[0] == '-' {
    return find_opt_short(spec.options, tok[1].to_int().unsafe_to_char())
  }
  None
}

///|
fn push_if_prefix(
  out : Array[Candidate],
  prefix : String,
  value : String,
  description : String,
) -> Unit {
  if value.has_prefix(prefix) {
    out.push(Candidate::of(value, description~))
  }
}

///|
fn static_candidates(
  spec : Spec,
  prev_tok : String?,
  prefix : String,
) -> Array[Candidate] {
  let out : Array[Candidate] = []
  if prev_tok is Some(prev) && find_opt_by_token(spec, prev) is Some(o) {
    for v in o.possible_values {
      push_if_prefix(out, prefix, v, o.about)
    }
    return out
  }
  if prefix.has_prefix("-") {
    for f in spec.flags {
      if f.hidden {
        continue
      }
      if f.long is Some(l) {
        push_if_prefix(out, prefix, "--" + l, f.about)
        if f.negatable && !f.count {
          push_if_prefix(out, prefix, "--no-" + l, "Disable " + l)
        }
      }
      if f.short is Some(c) {
        push_if_prefix(out, prefix, "-" + c.to_string(), f.about)
      }
    }
    for o in spec.options {
      if o.hidden {
        continue
      }
      if o.long is Some(l) {
        push_if_prefix(out, prefix, "--" + l, o.about)
      }
      if o.short is Some(c) {
        push_if_prefix(out, prefix, "-" + c.to_string(), o.about)
      }
    }
    push_if_prefix(out, prefix, "--help", "Show help information.")
    if spec.version is Some(_) {
      push_if_prefix(out, prefix, "--version", "Show version information.")
    }
  } else {
    for sc in spec.subcommands {
      if !sc.hidden {
        push_if_prefix(out, prefix, sc.name, sc.about)
      }
    }
  }
  out
}

///|
fn resolve_active_spec(spec : Spec, prior : ArrayView[String]) -> Spec {
  let mut cur = spec
  let mut i = 0
  while i < prior.length() {
    let tok = prior[i]
    if tok == "--" {
      break
    }
    if find_opt_by_token(cur, tok) is Some(_) {
      i += 2
      continue
    }
    if !tok.has_prefix("-") && find_subcommand(cur, tok) is Some(next_sc) {
      cur = next_sc
    }
    i += 1
  }
  cur
}

///|
fn parse_best_effort(
  spec : Spec,
  argv : ArrayView[String],
  env : Map[String, String],
  config : Map[String, String],
) -> Resolved {
  let empty : Resolved = {
    flags: Map([]),
    counts: Map([]),
    values: Map([]),
    layers: Map([]),
    history: Map([]),
    sensitive: Map([]),
    env_keys: Map([]),
    prov: @moonknob.Provenance::new(),
    sub: None,
  }
  let ctx : ParseCtx = {
    env,
    config,
    wins: Extra,
    clash: Ignore,
    strict: false,
  }
  try {
    match resolve_spec(spec, argv, ctx, [], [], Map([]), Map([]), Map([])) {
      Run(r) => r
      _ => empty
    }
  } catch {
    _ => empty
  }
}

///|
/// Compute static and optional dynamic completion candidates for a partial command line `words`.
pub fn Spec::complete_words(
  self : Spec,
  words : ArrayView[String],
  env~ : Map[String, String] = Map([]),
  config~ : Map[String, String] = Map([]),
  completer? : &Completer,
) -> Array[Candidate] {
  let n = words.length()
  let prefix = if n > 0 { words[n - 1] } else { "" }
  let prior : Array[String] = []
  for i = 0; i + 1 < n; i = i + 1 {
    prior.push(words[i])
  }
  let prev_tok : String? = if prior.length() > 0 {
    Some(prior[prior.length() - 1])
  } else {
    None
  }
  let active_spec = resolve_active_spec(self, prior[:])
  let ctx = parse_best_effort(self, prior[:], env, config)
  let out : Array[Candidate] = []
  let seen : Map[String, Bool] = Map([])
  if completer is Some(cb) {
    for cand in cb.complete_word(prefix=prefix[:], ctx~) {
      if cand.value.has_prefix(prefix) && !seen.contains(cand.value) {
        seen.set(cand.value, true)
        out.push(cand)
      }
    }
  }
  for cand in static_candidates(active_spec, prev_tok, prefix) {
    if !seen.contains(cand.value) {
      seen.set(cand.value, true)
      out.push(cand)
    }
  }
  out
}

///|
/// Format `Candidate` items in the line protocol expected by `complete_dynamic(spec, shell)`.
pub fn format_candidates(
  candidates : ArrayView[Candidate],
  shell : Shell,
) -> String {
  let lines : Array[String] = []
  for c in candidates {
    match shell {
      Bash => lines.push(c.value)
      Zsh | Fish | Pwsh =>
        lines.push(
          if c.description == "" {
            c.value
          } else {
            "\{c.value}\t\{c.description}"
          },
        )
    }
  }
  if lines.is_empty() {
    ""
  } else {
    lines.join("\n") + "\n"
  }
}
