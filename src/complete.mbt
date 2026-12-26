// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Target shell dialect for deterministic completion script generation.
#derive(Eq, Debug)
pub(all) enum Shell {
  /// GNU Bash completion through `complete -F`.
  Bash
  /// Zsh completion through a `#compdef` function using `_describe`.
  Zsh
  /// Fish completion through `complete -c` commands.
  Fish
  /// Pwsh completion through `Register-ArgumentCompleter -Native`.
  Pwsh
}

///|
/// Format a shell name.
pub impl Show for Shell with fn output(self, logger) {
  match self {
    Bash => logger.write_string("Bash")
    Zsh => logger.write_string("Zsh")
    Fish => logger.write_string("Fish")
    Pwsh => logger.write_string("Pwsh")
  }
}

///|
fn collect_words(spec : Spec) -> Array[String] {
  let words : Array[String] = []
  for f in spec.flags {
    if f.hidden {
      continue
    }
    match f.long {
      Some(l) => words.push("--" + l)
      None => ()
    }
    match f.short {
      Some(c) => words.push("-" + c.to_string())
      None => ()
    }
  }
  for o in spec.options {
    if o.hidden {
      continue
    }
    match o.long {
      Some(l) => words.push("--" + l)
      None => ()
    }
    match o.short {
      Some(c) => words.push("-" + c.to_string())
      None => ()
    }
  }
  words.push("--help")
  words.push("-h")
  if spec.version is Some(_) {
    words.push("--version")
    words.push("-V")
  }
  for s in spec.subcommands {
    if !s.hidden {
      words.push(s.name)
    }
  }
  words
}

///|
fn shell_quote(s : String) -> String {
  let sb = StringBuilder()
  for ch in s {
    if ch == '\'' {
      sb.write_string("'\"'\"'")
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
fn zsh_action(hint : ValueHint, choices : Array[String]) -> String {
  match hint {
    AnyPath | FilePath => "_files"
    DirPath => "_path_files -/"
    Url => "_urls"
    Hostname => "_hosts"
    CommandName => "_command_names"
    Unknown =>
      if choices.length() > 0 {
        "(" + choices.join(" ") + ")"
      } else {
        ""
      }
  }
}

///|
fn fish_hint_clause(hint : ValueHint, choices : Array[String]) -> String {
  match hint {
    AnyPath | FilePath => " -F"
    DirPath => " -f -a '(__fish_complete_directories)'"
    Url => " -f"
    Hostname => " -f -a '(__fish_print_hostnames)'"
    CommandName => " -f -a '(__fish_complete_command)'"
    Unknown =>
      if choices.length() > 0 {
        " -f -a '\{shell_quote(choices.join(" "))}'"
      } else {
        ""
      }
  }
}

///|
fn render_bash(spec : Spec) -> String {
  let sb = StringBuilder()
  let words = collect_words(spec).join(" ")
  let visible_subs = spec.subcommands.filter(fn(s) { !s.hidden })
  sb.write_string("_" + spec.name + "_complete() {\n")
  sb.write_string("  local cur prev cmd\n")
  sb.write_string("  cur=\"${COMP_WORDS[COMP_CWORD]}\"\n")
  if visible_subs.length() > 0 {
    sb.write_string("  cmd=\"${COMP_WORDS[1]:-}\"\n")
    sb.write_string("  case \"$cmd\" in\n")
    for sub in visible_subs {
      let sub_words = collect_words(sub).join(" ")
      sb.write_string("    \{sub.name})\n")
      sb.write_string(
        "      COMPREPLY=( $(compgen -W '\{sub_words}' -- \"$cur\") )\n",
      )
      sb.write_string("      return 0\n")
      sb.write_string("      ;;\n")
    }
    sb.write_string("  esac\n")
  }
  sb.write_string("  COMPREPLY=( $(compgen -W '\{words}' -- \"$cur\") )\n")
  sb.write_string("}\n")
  sb.write_string("complete -F _\{spec.name}_complete \{spec.name}\n")
  sb.to_string()
}

///|
fn render_zsh(spec : Spec) -> String {
  let sb = StringBuilder()
  sb.write_string("#compdef \{spec.name}\n")
  sb.write_string("_\{spec.name}() {\n")
  sb.write_string("  local -a opts\n")
  sb.write_string("  opts=(\n")
  for f in spec.flags {
    if f.hidden {
      continue
    }
    let desc = shell_quote(f.about)
    match f.long {
      Some(l) => sb.write_string("    '--\{l}[\{desc}]'\n")
      None => ()
    }
    match f.short {
      Some(c) => sb.write_string("    '-\{c}[\{desc}]'\n")
      None => ()
    }
  }
  for o in spec.options {
    if o.hidden {
      continue
    }
    let desc = shell_quote(o.about)
    let act = zsh_action(o.value_hint, o.possible_values)
    match o.long {
      Some(l) => sb.write_string("    '--\{l}=[\{desc}]:value:\{act}'\n")
      None => ()
    }
    match o.short {
      Some(c) => sb.write_string("    '-\{c}[\{desc}]:value:\{act}'\n")
      None => ()
    }
  }
  for s in spec.subcommands {
    if !s.hidden {
      sb.write_string("    '\{s.name}:\{shell_quote(s.about)}'\n")
    }
  }
  sb.write_string("  )\n")
  sb.write_string("  _describe 'option' opts\n")
  sb.write_string("}\n")
  sb.write_string("_\{spec.name} \"$@\"\n")
  sb.to_string()
}

///|
fn render_fish_cmd(
  cmd : String,
  cond : String?,
  spec : Spec,
  sb : StringBuilder,
) -> Unit {
  let visible_subs = spec.subcommands.filter(fn(s) { !s.hidden })
  let c_clause = match cond {
    Some(c) => " -n '\{c}'"
    None =>
      if visible_subs.length() > 0 {
        " -n '__fish_use_subcommand'"
      } else {
        ""
      }
  }
  for f in spec.flags {
    if f.hidden {
      continue
    }
    sb.write_string("complete -c \{cmd}\{c_clause}")
    match f.short {
      Some(c) => sb.write_string(" -s \{c}")
      None => ()
    }
    match f.long {
      Some(l) => sb.write_string(" -l \{l}")
      None => ()
    }
    if f.about != "" {
      sb.write_string(" -d '\{shell_quote(f.about)}'")
    }
    sb.write_char('\n')
  }
  for o in spec.options {
    if o.hidden {
      continue
    }
    sb.write_string("complete -c \{cmd}\{c_clause} -r")
    match o.short {
      Some(c) => sb.write_string(" -s \{c}")
      None => ()
    }
    match o.long {
      Some(l) => sb.write_string(" -l \{l}")
      None => ()
    }
    sb.write_string(fish_hint_clause(o.value_hint, o.possible_values))
    if o.about != "" {
      sb.write_string(" -d '\{shell_quote(o.about)}'")
    }
    sb.write_char('\n')
  }
  for s in visible_subs {
    let about_q = shell_quote(s.about)
    sb.write_string(
      "complete -c \{cmd}\{c_clause} -f -a '\{s.name}' -d '\{about_q}'\n",
    )
    render_fish_cmd(cmd, Some("__fish_seen_subcommand_from \{s.name}"), s, sb)
  }
}

///|
fn render_pwsh(spec : Spec) -> String {
  let sb = StringBuilder()
  let words = collect_words(spec).map(fn(w) { "'" + w + "'" }).join(", ")
  sb.write_string(
    "Register-ArgumentCompleter -Native -CommandName '\{spec.name}' -ScriptBlock {\n",
  )
  sb.write_string("  param($wordToComplete, $commandAst, $cursorPosition)\n")
  sb.write_string(
    "  @(\{words}) | Where-Object { $_ -like \"$wordToComplete*\" } | ForEach-Object {\n",
  )
  sb.write_string(
    "    [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)\n",
  )
  sb.write_string("  }\n")
  sb.write_string("}\n")
  sb.to_string()
}

///|
/// Generate a deterministic completion script for `spec` targeting `shell`.
pub fn complete(spec : Spec, shell : Shell) -> String {
  match shell {
    Bash => render_bash(spec)
    Zsh => render_zsh(spec)
    Fish => {
      let sb = StringBuilder()
      render_fish_cmd(spec.name, None, spec, sb)
      sb.to_string()
    }
    Pwsh => render_pwsh(spec)
  }
}

///|
/// Generate a dynamic completion wrapper script delegating Tab completion to
/// `<command> __complete <shell> <words...>` at runtime.
pub fn complete_dynamic(spec : Spec, shell : Shell) -> String {
  let n = spec.name
  match shell {
    Bash =>
      (
        $|_\{n}_dynamic() {
        $|  local cur words
        $|  cur="${COMP_WORDS[COMP_CWORD]}"
        $|  words=( "${COMP_WORDS[@]:1}" )
        $|  COMPREPLY=( $(compgen -W "$(\{n} __complete bash "${words[@]}")" -- "$cur") )
        $|}
        $|complete -F _\{n}_dynamic \{n}
        $|
      )
    Zsh =>
      (
        $|#compdef \{n}
        $|_\{n}_dynamic() {
        $|  local -a items
        $|  local line val desc
        $|  while IFS=$'\{"\\t"}' read -r val desc; do
        $|    [[ -n "$val" ]] && items+=( "${val}:${desc}" )
        $|  done < <(\{n} __complete zsh "${words[@]:1}")
        $|  _describe 'command' items
        $|}
        $|compdef _\{n}_dynamic \{n}
        $|
      )
    Fish =>
      (
        $|function __\{n}_dynamic_complete
        $|  set -l tokens (commandline -opc)
        $|  set -l cur (commandline -ct)
        $|  \{n} __complete fish $tokens[2..-1] "$cur"
        $|end
        $|complete -c \{n} -f -a '(__\{n}_dynamic_complete)'
        $|
      )
    Pwsh =>
      (
        $|Register-ArgumentCompleter -Native -CommandName '\{n}' -ScriptBlock {
        $|  param($wordToComplete, $commandAst, $cursorPosition)
        $|  $tokens = @($commandAst.CommandElements | Select-Object -Skip 1 | ForEach-Object { $_.ToString() })
        $|  if ($wordToComplete -eq '') { $tokens += '' }
        $|  & '\{n}' __complete pwsh @tokens | ForEach-Object {
        $|    $parts = $_ -split "`t", 2
        $|    $val = $parts[0]
        $|    $desc = if ($parts.Length -gt 1 -and $parts[1]) { $parts[1] } else { $val }
        $|    [System.Management.Automation.CompletionResult]::new($val, $val, 'ParameterValue', $desc)
        $|  }
        $|}
        $|
      )
  }
}
