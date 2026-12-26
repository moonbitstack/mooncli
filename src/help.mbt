// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Terminal ANSI color rendering policy for generated help text.
#derive(Eq, Debug)
pub(all) enum ColorMode {
  /// Use ANSI styling only when `is_tty` is true and `NO_COLOR` is absent (or `CLICOLOR_FORCE` is non-zero).
  Auto
  /// Always emit ANSI escape codes for headings, flags, and annotations.
  Always
  /// Never emit ANSI escape codes (plain text).
  Never
}

///|
/// Format a `ColorMode` variant name.
pub impl Show for ColorMode with fn output(self, logger) {
  match self {
    Auto => logger.write_string("Auto")
    Always => logger.write_string("Always")
    Never => logger.write_string("Never")
  }
}

///|
fn ansi_wrap(text : String, code : String, enabled : Bool) -> String {
  if !enabled {
    text
  } else {
    "\u001b[\{code}m\{text}\u001b[0m"
  }
}

///|
fn use_color(
  mode : ColorMode,
  env : Map[String, String],
  is_tty : Bool,
) -> Bool {
  match mode {
    Always => true
    Never => false
    Auto => {
      if env.get("CLICOLOR_FORCE") is Some(v) && v != "" && v != "0" {
        return true
      }
      !env.contains("NO_COLOR") && is_tty
    }
  }
}

///|
fn short_long_label(
  name : String,
  short : Char?,
  long : String?,
  value_placeholder : Bool,
) -> String {
  let parts : Array[String] = []
  if short is Some(c) {
    parts.push("-" + c.to_string())
  }
  if long is Some(l) {
    parts.push("--" + l)
  }
  let base = if parts.is_empty() { "--" + name } else { parts.join(", ") }
  if value_placeholder {
    "\{base} <\{name}>"
  } else {
    base
  }
}

///|
fn flag_label(f : FlagSpec) -> String {
  short_long_label(f.name, f.short, f.long, false)
}

///|
fn opt_label(o : OptSpec) -> String {
  short_long_label(o.name, o.short, o.long, true)
}

///|
fn usage_summary(spec : Spec) -> String {
  let parts : Array[String] = ["Usage:", spec.name]
  let mut has_opt_flag = spec.flags.iter().any(fn(f) { !f.hidden }) ||
    spec.version is Some(_)
  for o in spec.options {
    if !o.hidden {
      if o.required {
        let lbl = match o.long {
          Some(l) => "--" + l
          None =>
            match o.short {
              Some(c) => "-" + c.to_string()
              None => "--" + o.name
            }
        }
        parts.push("\{lbl} <\{o.name}>")
      } else {
        has_opt_flag = true
      }
    }
  }
  if has_opt_flag {
    parts.push("[options]")
  }
  for a in spec.positionals {
    if a.hidden {
      continue
    }
    let suffix = if a.multiple { "..." } else { "" }
    parts.push(
      if a.required && a.default_val is None {
        "<\{a.name}>\{suffix}"
      } else {
        "[\{a.name}]\{suffix}"
      },
    )
  }
  if spec.subcommands.iter().any(fn(sc) { !sc.hidden }) {
    parts.push("[command]")
  }
  parts.join(" ")
}

///|
fn format_meta_tags(
  env : String?,
  default_val : String?,
  aliases : Array[String],
  possible_values : Array[String],
  deprecated : String?,
) -> String {
  let tags : Array[String] = []
  if env is Some(e) {
    tags.push("[env: \{e}]")
  }
  if default_val is Some(d) {
    tags.push("[default: \{d}]")
  }
  if possible_values.length() > 0 {
    tags.push("[possible values: \{possible_values.join(", ")}]")
  }
  if aliases.length() > 0 {
    tags.push("[aliases: \{aliases.join(", ")}]")
  }
  if deprecated is Some(msg) {
    tags.push(if msg == "" { "[deprecated]" } else { "[deprecated: \{msg}]" })
  }
  tags.join(" ")
}

///|
fn wrap_words(text : String, max_w : Int32) -> Array[String] {
  if max_w < 10 || text.length() <= max_w {
    return [text]
  }
  let words : Array[String] = []
  let cur = StringBuilder()
  for ch in text {
    if ch == ' ' {
      if !cur.is_empty() {
        words.push(cur.to_string())
        cur.reset()
      }
    } else {
      cur.write_char(ch)
    }
  }
  if !cur.is_empty() {
    words.push(cur.to_string())
  }
  if words.is_empty() {
    return [text]
  }
  let out : Array[String] = []
  let line = StringBuilder()
  line.write_string(words[0])
  for i = 1; i < words.length(); i = i + 1 {
    let w = words[i]
    if line.to_string().length() + 1 + w.length() > max_w {
      out.push(line.to_string())
      line.reset()
      line.write_string(w)
    } else {
      line.write_char(' ')
      line.write_string(w)
    }
  }
  out.push(line.to_string())
  out
}

///|
fn render_section_rows(
  title : String,
  rows : Array[(String, String, String)],
  width : Int32,
  styled : Bool,
  out : Array[String],
) -> Unit {
  if rows.is_empty() {
    return
  }
  out.push("")
  out.push(ansi_wrap(title, "1;36", styled))
  let mut max_left = 0
  for r in rows {
    if r.0.length() > max_left {
      max_left = r.0.length()
    }
  }
  let col_start = 2 + max_left + 2
  let eff_width = if width < 20 { 20 } else { width }
  let desc_w = if eff_width > col_start + 12 {
    eff_width - col_start
  } else {
    20
  }
  let cont_pad = String::make(col_start, ' ')
  for r in rows {
    let (left, desc, meta) = r
    let gap = String::make(max_left - left.length() + 2, ' ')
    let full = if desc == "" {
      meta
    } else if meta == "" {
      desc
    } else {
      "\{desc} \{meta}"
    }
    let styled_left = ansi_wrap(left, "1;32", styled)
    if full == "" {
      out.push("  \{styled_left}")
    } else {
      let wrapped = wrap_words(full, desc_w)
      let first = if styled && meta != "" && wrapped.length() == 1 {
        if desc == "" {
          ansi_wrap(meta, "2", styled)
        } else {
          "\{desc} \{ansi_wrap(meta, "2", styled)}"
        }
      } else {
        wrapped[0]
      }
      out.push("  \{styled_left}\{gap}\{first}")
      for i = 1; i < wrapped.length(); i = i + 1 {
        out.push("\{cont_pad}\{wrapped[i]}")
      }
    }
  }
}

///|
fn push_heading_row(
  heading : String?,
  row : (String, String, String),
  opt_rows : Array[(String, String, String)],
  order : Array[String],
  groups : Map[String, Array[(String, String, String)]],
) -> Unit {
  match heading {
    None => opt_rows.push(row)
    Some(h) => {
      if !groups.contains(h) {
        order.push(h)
        groups.set(h, [])
      }
      groups.get(h).unwrap().push(row)
    }
  }
}

///|
fn render_help_doc(spec : Spec, width : Int32, styled : Bool) -> String {
  let out : Array[String] = [ansi_wrap(usage_summary(spec), "1;36", styled)]
  if spec.about != "" {
    out.push("")
    for ln in wrap_words(spec.about, if width < 20 { 20 } else { width }) {
      out.push(ln)
    }
  }
  if spec.deprecated is Some(msg) {
    let note = if msg == "" { "[deprecated]" } else { "[deprecated: \{msg}]" }
    out.push(ansi_wrap(note, "1;33", styled))
  }
  let cmd_rows : Array[(String, String, String)] = []
  for sc in spec.subcommands {
    if !sc.hidden {
      let meta = format_meta_tags(None, None, sc.aliases, [], sc.deprecated)
      cmd_rows.push((sc.name, sc.about, meta))
    }
  }
  if cmd_rows.length() > 0 {
    cmd_rows.push(("help", "Print help for the subcommand(s).", ""))
    render_section_rows("Commands:", cmd_rows, width, styled, out)
  }
  let arg_rows : Array[(String, String, String)] = []
  for a in spec.positionals {
    if !a.hidden {
      let m = format_meta_tags(
        a.env,
        a.default_val,
        [],
        a.possible_values,
        a.deprecated,
      )
      arg_rows.push((a.name, a.about, m))
    }
  }
  render_section_rows("Arguments:", arg_rows, width, styled, out)
  let opt_rows : Array[(String, String, String)] = [
    ("-h, --help", "Show help information.", ""),
  ]
  if spec.version is Some(_) {
    opt_rows.push(("-V, --version", "Show version information.", ""))
  }
  let h_order : Array[String] = []
  let h_groups : Map[String, Array[(String, String, String)]] = Map([])
  for f in spec.flags {
    if !f.hidden {
      let def_s : String? = if f.default_val { Some("true") } else { None }
      let m = format_meta_tags(f.env, def_s, f.aliases, [], f.deprecated)
      push_heading_row(
        f.heading,
        (flag_label(f), f.about, m),
        opt_rows,
        h_order,
        h_groups,
      )
    }
  }
  for o in spec.options {
    if !o.hidden {
      let m = format_meta_tags(
        o.env,
        o.default_val,
        o.aliases,
        o.possible_values,
        o.deprecated,
      )
      push_heading_row(
        o.heading,
        (opt_label(o), o.about, m),
        opt_rows,
        h_order,
        h_groups,
      )
    }
  }
  render_section_rows("Options:", opt_rows, width, styled, out)
  for h in h_order {
    let title = if h.has_suffix(":") { h } else { h + ":" }
    render_section_rows(title, h_groups.get(h).unwrap(), width, styled, out)
  }
  out.join("\n") + "\n"
}

///|
/// Render generated help text for this command specification.
pub fn Spec::help(self : Spec) -> String {
  render_help_doc(self, 1000, false)
}

///|
/// Render help text wrapped to a terminal column `width` (minimum 20 columns).
///
/// Pass `color=Always` for ANSI headings and metadata, `color=Never` for plain text,
/// or `color=Auto` with `env`/`is_tty` for terminal-aware styling.
pub fn Spec::help_width(
  self : Spec,
  width~ : Int32 = 80,
  color~ : ColorMode = Never,
  env~ : Map[String, String] = Map([]),
  is_tty~ : Bool = false,
) -> String {
  render_help_doc(self, width, use_color(color, env, is_tty))
}
