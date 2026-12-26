// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn roff_escape(s : String) -> String {
  let sb = StringBuilder()
  for ch in s {
    if ch == '\\' {
      sb.write_string("\\\\")
    } else if ch == '-' {
      sb.write_string("\\-")
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
fn roff_quote(s : String) -> String {
  let sb = StringBuilder()
  for ch in s {
    if ch == '"' {
      sb.write_string("\"\"")
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
fn collect_env_entries(spec : Spec, out : Array[(String, String)]) -> Unit {
  for f in spec.flags {
    if !f.hidden {
      match f.env {
        Some(e) => out.push((e, f.about))
        None => ()
      }
    }
  }
  for o in spec.options {
    if !o.hidden {
      match o.env {
        Some(e) => out.push((e, o.about))
        None => ()
      }
    }
  }
  for a in spec.positionals {
    if !a.hidden {
      match a.env {
        Some(e) => out.push((e, a.about))
        None => ()
      }
    }
  }
}

///|
fn render_roff_options(spec : Spec, sb : StringBuilder) -> Unit {
  sb.write_string(
    ".TP\n\\fB\\-h\\fR, \\fB\\-\\-help\\fR\nShow help information.\n",
  )
  if spec.version is Some(_) {
    sb.write_string(
      ".TP\n\\fB\\-V\\fR, \\fB\\-\\-version\\fR\nShow version information.\n",
    )
  }
  for f in spec.flags {
    if f.hidden {
      continue
    }
    let meta = format_meta_tags(
      f.env,
      if f.default_val {
        Some("true")
      } else {
        None
      },
      f.aliases,
      [],
      f.deprecated,
    )
    sb.write_string(".TP\n\\fB\{roff_escape(flag_label(f))}\\fR\n")
    let desc = if meta == "" {
      f.about
    } else if f.about == "" {
      meta
    } else {
      "\{f.about} \{meta}"
    }
    sb.write_string("\{roff_escape(desc)}\n")
  }
  for o in spec.options {
    if o.hidden {
      continue
    }
    let meta = format_meta_tags(
      o.env,
      o.default_val,
      o.aliases,
      o.possible_values,
      o.deprecated,
    )
    sb.write_string(".TP\n\\fB\{roff_escape(opt_label(o))}\\fR\n")
    let desc = if meta == "" {
      o.about
    } else if o.about == "" {
      meta
    } else {
      "\{o.about} \{meta}"
    }
    sb.write_string("\{roff_escape(desc)}\n")
  }
}

///|
/// Render a UNIX `roff` `man(7)` manual page for this command specification.
pub fn Spec::to_manpage(
  self : Spec,
  section~ : Int32 = 1,
  date~ : String = "",
  source~ : String = "",
) -> String {
  let sb = StringBuilder()
  let upper = self.name.to_upper()
  let src_lbl = if source != "" {
    source
  } else {
    match self.version {
      Some(v) => "\{self.name} \{v}"
      None => self.name
    }
  }
  sb.write_string(
    ".TH \"\{roff_quote(upper)}\" \"\{section}\" \"\{roff_quote(date)}\" \"\{roff_quote(src_lbl)}\" \"\{roff_quote(upper)} Manual\"\n",
  )
  sb.write_string(".SH NAME\n")
  if self.about != "" {
    sb.write_string(
      "\{roff_escape(self.name)} \\- \{roff_escape(self.about)}\n",
    )
  } else {
    sb.write_string("\{roff_escape(self.name)}\n")
  }
  sb.write_string(".SH SYNOPSIS\n")
  let usage = usage_summary(self)
  let trimmed = if usage.has_prefix("Usage: ") {
    usage[7:].to_owned()
  } else {
    usage
  }
  sb.write_string(".B \{roff_escape(trimmed)}\n")
  if self.about != "" {
    sb.write_string(".SH DESCRIPTION\n\{roff_escape(self.about)}\n")
  }
  sb.write_string(".SH OPTIONS\n")
  render_roff_options(self, sb)
  let vis_args = self.positionals.filter(fn(a) { !a.hidden })
  if vis_args.length() > 0 {
    sb.write_string(".SH ARGUMENTS\n")
    for a in vis_args {
      let meta = format_meta_tags(
        a.env,
        a.default_val,
        [],
        a.possible_values,
        a.deprecated,
      )
      sb.write_string(".TP\n\\fI\{roff_escape(a.name)}\\fR\n")
      let desc = if meta == "" {
        a.about
      } else if a.about == "" {
        meta
      } else {
        "\{a.about} \{meta}"
      }
      sb.write_string("\{roff_escape(desc)}\n")
    }
  }
  let vis_subs = self.subcommands.filter(fn(s) { !s.hidden })
  if vis_subs.length() > 0 {
    sb.write_string(".SH SUBCOMMANDS\n")
    for sc in vis_subs {
      sb.write_string(".TP\n\\fB\{roff_escape(sc.name)}\\fR\n")
      sb.write_string("\{roff_escape(sc.about)}\n")
    }
  }
  let env_entries : Array[(String, String)] = []
  collect_env_entries(self, env_entries)
  if env_entries.length() > 0 {
    sb.write_string(".SH ENVIRONMENT\n")
    for pair in env_entries {
      sb.write_string(".TP\n\\fB\{roff_escape(pair.0)}\\fR\n")
      sb.write_string("\{roff_escape(pair.1)}\n")
    }
  }
  sb.to_string()
}

///|
fn md_cell(s : String) -> String {
  let sb = StringBuilder()
  for ch in s {
    if ch == '|' {
      sb.write_string("\\|")
    } else if ch == '\n' {
      sb.write_char(' ')
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
fn render_markdown_rec(
  spec : Spec,
  path : String,
  level : Int32,
  sb : StringBuilder,
) -> Unit {
  let lvl = if level < 1 { 1 } else if level > 6 { 6 } else { level }
  let hashes = String::make(lvl, '#')
  sb.write_string("\{hashes} `\{path}`\n\n")
  if spec.about != "" {
    sb.write_string("\{spec.about}\n\n")
  }
  if spec.version is Some(v) {
    sb.write_string("Version: `\{v}`\n\n")
  }
  if spec.aliases.length() > 0 {
    let al = spec.aliases.map(fn(a) { "`\{a}`" }).join(", ")
    sb.write_string("Aliases: \{al}\n\n")
  }
  let usage = usage_summary(spec)
  let body = if usage.has_prefix("Usage: ") {
    usage[7:].to_owned()
  } else {
    usage
  }
  sb.write_string("```text\n\{body}\n```\n\n")
  let vis_flags = spec.flags.filter(fn(f) { !f.hidden })
  let vis_opts = spec.options.filter(fn(o) { !o.hidden })
  if vis_flags.length() > 0 || vis_opts.length() > 0 {
    sb.write_string("| Option | Env | Default | Description |\n")
    sb.write_string("|:--:|:--:|:--:|:--:|\n")
    for f in vis_flags {
      let env_col = match f.env {
        Some(e) => "`\{e}`"
        None => "-"
      }
      let def_col = if f.default_val { "`true`" } else { "`false`" }
      sb.write_string(
        "| `\{md_cell(flag_label(f))}` | \{env_col} | \{def_col} | \{md_cell(f.about)} |\n",
      )
    }
    for o in vis_opts {
      let env_col = match o.env {
        Some(e) => "`\{e}`"
        None => "-"
      }
      let def_col = match o.default_val {
        Some(d) => "`\{md_cell(d)}`"
        None => "-"
      }
      sb.write_string(
        "| `\{md_cell(opt_label(o))}` | \{env_col} | \{def_col} | \{md_cell(o.about)} |\n",
      )
    }
    sb.write_char('\n')
  }
  let vis_args = spec.positionals.filter(fn(a) { !a.hidden })
  if vis_args.length() > 0 {
    sb.write_string("| Argument | Env | Default | Description |\n")
    sb.write_string("|:--:|:--:|:--:|:--:|\n")
    for a in vis_args {
      let env_col = match a.env {
        Some(e) => "`\{e}`"
        None => "-"
      }
      let def_col = match a.default_val {
        Some(d) => "`\{md_cell(d)}`"
        None => "-"
      }
      sb.write_string(
        "| `\{md_cell(a.name)}` | \{env_col} | \{def_col} | \{md_cell(a.about)} |\n",
      )
    }
    sb.write_char('\n')
  }
  for sc in spec.subcommands {
    if !sc.hidden {
      render_markdown_rec(sc, "\{path} \{sc.name}", lvl + 1, sb)
    }
  }
}

///|
/// Render recursive Markdown CLI reference documentation covering the command tree,
/// options, positionals, environment bindings, and defaults.
pub fn Spec::to_markdown(self : Spec, heading_level~ : Int32 = 1) -> String {
  let sb = StringBuilder()
  render_markdown_rec(self, self.name, heading_level, sb)
  sb.to_string()
}
