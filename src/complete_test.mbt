// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn completion_spec() -> @mooncli.Spec {
  @mooncli.Spec::of(
    "app",
    version="2.0.0",
    about="Completion probe",
    flags=[
      @mooncli.FlagSpec::of(
        "verbose",
        short='v',
        long="verbose",
        about="Log more",
        count=true,
        global=true,
      ),
      @mooncli.FlagSpec::of("quiet", short='q', about="Don't be loud"),
    ],
    options=[
      @mooncli.OptSpec::of(
        "output",
        short='o',
        long="output",
        about="Write here",
        required=true,
      ),
      @mooncli.OptSpec::of(
        "draft",
        long="draft",
        about="Only list options",
        multiple=true,
      ),
    ],
    positionals=[@mooncli.ArgSpec::of("file", about="Input file")],
    subcommands=[
      @mooncli.Spec::of(
        "run",
        about="Run it",
        flags=[@mooncli.FlagSpec::of("fast", long="fast", about="Skip checks")],
        subcommands=[@mooncli.Spec::of("inner", about="Nested command")],
      ),
    ],
  )
}

///|
test "bash completion renders every flag, option, version and subcommand" {
  let script = @mooncli.complete(completion_spec(), @mooncli.Bash)
  let expected =
    #|_app_complete() {
    #|  local cur prev cmd
    #|  cur="${COMP_WORDS[COMP_CWORD]}"
    #|  cmd="${COMP_WORDS[1]:-}"
    #|  case "$cmd" in
    #|    run)
    #|      COMPREPLY=( $(compgen -W '--fast --help -h inner' -- "$cur") )
    #|      return 0
    #|      ;;
    #|  esac
    #|  COMPREPLY=( $(compgen -W '--verbose -v -q --output -o --draft --help -h --version -V run' -- "$cur") )
    #|}
    #|complete -F _app_complete app
    #|
  assert_eq(script, expected)
  assert_eq(script, @mooncli.complete(completion_spec(), @mooncli.Bash))
}

///|
test "zsh completion quotes descriptions and marks option values" {
  let script = @mooncli.complete(completion_spec(), @mooncli.Zsh)
  let expected =
    #|#compdef app
    #|_app() {
    #|  local -a opts
    #|  opts=(
    #|    '--verbose[Log more]'
    #|    '-v[Log more]'
    #|    '-q[Don'"'"'t be loud]'
    #|    '--output=[Write here]:value:'
    #|    '-o[Write here]:value:'
    #|    '--draft=[Only list options]:value:'
    #|    'run:Run it'
    #|  )
    #|  _describe 'option' opts
    #|}
    #|_app "$@"
    #|
  assert_eq(script, expected)
}

///|
test "fish completion nests subcommands and marks value-taking options" {
  let script = @mooncli.complete(completion_spec(), @mooncli.Fish)
  let expected =
    #|complete -c app -n '__fish_use_subcommand' -s v -l verbose -d 'Log more'
    #|complete -c app -n '__fish_use_subcommand' -s q -d 'Don'"'"'t be loud'
    #|complete -c app -n '__fish_use_subcommand' -r -s o -l output -d 'Write here'
    #|complete -c app -n '__fish_use_subcommand' -r -l draft -d 'Only list options'
    #|complete -c app -n '__fish_use_subcommand' -f -a 'run' -d 'Run it'
    #|complete -c app -n '__fish_seen_subcommand_from run' -l fast -d 'Skip checks'
    #|complete -c app -n '__fish_seen_subcommand_from run' -f -a 'inner' -d 'Nested command'
    #|
  assert_eq(script, expected)
}

///|
test "pwsh completion registers all words without duplicates" {
  let script = @mooncli.complete(completion_spec(), @mooncli.Pwsh)
  let expected =
    #|Register-ArgumentCompleter -Native -CommandName 'app' -ScriptBlock {
    #|  param($wordToComplete, $commandAst, $cursorPosition)
    #|  @('--verbose', '-v', '-q', '--output', '-o', '--draft', '--help', '-h', '--version', '-V', 'run') | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
    #|    [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
    #|  }
    #|}
    #|
  assert_eq(script, expected)
}

///|
test "completion for a command without version or subcommands omits those words" {
  let spec = @mooncli.Spec::of("solo", about="Alone", options=[
    @mooncli.OptSpec::of("level", short='l', long="level"),
  ])
  let bash = @mooncli.complete(spec, @mooncli.Bash)
  assert_true(bash.contains("-W '--level -l --help -h'"))
  assert_false(bash.contains("--version"))
  assert_false(bash.contains("case \"$cmd\""))
  let zsh = @mooncli.complete(spec, @mooncli.Zsh)
  assert_true(zsh.contains("'--level=[]:value:'"))
  let fish = @mooncli.complete(spec, @mooncli.Fish)
  let expected_fish =
    #|complete -c solo -r -s l -l level
    #|
  assert_eq(fish, expected_fish)
  let pwsh = @mooncli.complete(spec, @mooncli.Pwsh)
  assert_true(pwsh.contains("@('--level', '-l', '--help', '-h')"))
}
