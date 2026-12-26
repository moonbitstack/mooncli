<p align="center">
  <img src="docs/assets/logo.svg" width="96" height="96" alt="mooncli logo">
</p>
<h1 align="center">mooncli</h1>

<p align="center"><b>Zero-I/O command-line specifications, a strict four-layer resolution lattice, dynamic completions, manuals, and <code>moonast</code> code generation for MoonBit.</b></p>

<p align="center"><sub>The documentation site ships two skins: a daylight model kit and a night-mode light table.</sub></p>

<p align="center">
  <a href="https://moonbitstack.github.io/mooncli/">Homepage</a> ·
  <a href="https://moonbitstack.github.io/mooncli/guide.html">Guide</a> ·
  <a href="https://moonbitstack.github.io/mooncli/api.html">API</a> ·
  <a href="https://moonbitstack.github.io/mooncli/playground.html">Patchbay</a> ·
  <a href="https://mooncakes.io/docs/moonbitstack/mooncli">mooncakes</a>
</p>

---

mooncli declares command-line interfaces once and resolves them without touching the process, environment, or filesystem. Pass argv, an environment map, and a configuration map; receive resolved values, rendered help, dynamic completion candidates, or a structured refusal.

```moonbit
// Define a CLI without performing process or filesystem IO.
let spec = @mooncli.Spec::of(
  "worker",
  version="0.1.0",
  about="Task runner",
  flags=[@mooncli.FlagSpec::of("dry_run", long="dry-run", env="WORKER_DRY")],
  options=[
    @mooncli.OptSpec::of(
      "port",
      short='p',
      long="port",
      env="WORKER_PORT",
      default_val="8080",
    ),
  ],
)
match
  spec.parse(["--port", "9090"][:], config={ "port": "8000" }, env={
    "WORKER_PORT": "8500",
  }) {
  @mooncli.Run(r) => {
    assert_eq(r.get_int("port"), Some(9090))
    assert_eq(r.layer_of("port"), Some(@mooncli.Cli))
  }
  @mooncli.Help(_) | @mooncli.Version(_) | @mooncli.Complete(_) => ()
}
```

## Features

- Pure Sans-I/O root runtime over `@moonknob` with zero `moonast`, parser, or async dependency in command binaries
- Full POSIX short flag clustering (`-vvf out`), `--opt=val`, `--` verbatim tails, persistent `global=true` flags, aliases, hidden items, deprecation notices, negatable `--no-<flag>`, multi-value `delimiter`, and Sans-I/O `@args.txt` response-file expansion (`ResponseReader`)
- Strict four-layer resolution: `Preset < Config < Env < Cli`, with configurable `@moonknob.{Wins, OnClash}` arbitration, `Spec::knob_schema()`, `Resolved::provenance()`, and `Resolved::explain(redact_env~)` provenance audit tables
- Argument relationship constraints (`ArgGroup`, `conflicts_with`, `requires`, `requires_if`), Damerau-Levenshtein spelling suggestions (`<= 2` edit distance), and width-aware ANSI-styled help (`ColorMode`)
- Open `ValueParser` contract (`get_parsed`, `require_parsed`, `RangedInt`, `RangedDouble`, `ChoiceParser`, `ValueHint`), plus `Resolved` indexing (`r["port"]`) and `iter()`
- Static and `__complete` dynamic shell completions (`Completer`, `complete`, `complete_dynamic`) for Bash, Zsh, Fish, and Pwsh, UNIX `roff` `man(1)` (`to_manpage`) and recursive Markdown (`to_markdown`) generation, plus `split_cmdline` for POSIX and PowerShell REPL tokenization
- `moonbitstack/mooncli/codegen` translates `#cli.cmd`, `#cli.sub`/`#cli.subcmd`, `#cli.flag`, `#cli.opt(parser=...)`, `#cli.arg`, `#cli.flatten`, and `#cli.group` into `cli_spec()` builders and `from_resolved()` decoders over `moonast`

## Install

```bash
moon add moonbitstack/mooncli
```

Add `"moonbitstack/mooncli"` to the `import` block of the package that uses it in `moon.pkg`.

## Layer resolution and configuration precedence

| Layer | Source | Passed as |
|:--|:--|:--|
| `Preset` | `default_val` on the specification | declared on `FlagSpec`, `OptSpec`, or `ArgSpec` |
| `Config` | configuration record | `config={ ... }` |
| `Env` | environment map | `env={ ... }` |
| `Cli` | command-line tokens | first argument to `parse` |

By default (`wins=@moonknob.Extra`, `clash=@moonknob.Ignore`), the highest active layer wins: `Preset < Config < Env < Cli`. Pass `wins=@moonknob.Base` to prefer earlier explicit layers or `clash=@moonknob.Warn(...)` / `@moonknob.Handle(...)` / `@moonknob.Panic` to arbitrate disagreements. Inspect effective origins and redacted values with `r.explain(redact_env=true)`.

## Typed values, groups, and refusals

```moonbit
let spec = @mooncli.Spec::of(
  "worker",
  flags=[
    @mooncli.FlagSpec::of("json", long="json"),
    @mooncli.FlagSpec::of("yaml", long="yaml"),
  ],
  options=[@mooncli.OptSpec::of("port", long="port", default_val="8080")],
  groups=[@mooncli.ArgGroup::of("fmt", ["json", "yaml"], required=true)],
)
match spec.parse(["--json", "--port", "9090"][:]) {
  @mooncli.Run(r) => {
    assert_eq(r["port"], "9090")
    let port = r.get_with("port", raw => @mooncli.RangedInt::of(1, 65535).parse_value(raw, key="port"))
    assert_eq(port, Some(9090))
    assert_true(r.explain().contains("port = 9090 [Cli]"))
  }
  _ => fail("expected Run")
}
```

## Shell completions, manuals, and REPL splitting

```moonbit
let spec = @mooncli.Spec::of(
  "worker",
  options=[
    @mooncli.OptSpec::of("port", short='p', long="port", about="Listen port"),
  ],
  subcommands=[@mooncli.Spec::of("check", about="Validate only")],
)
let bash = @mooncli.complete(spec, @mooncli.Bash)
let zsh = @mooncli.complete(spec, @mooncli.Zsh)
let fish = @mooncli.complete(spec, @mooncli.Fish)
let pwsh = @mooncli.complete(spec, @mooncli.Pwsh)
assert_true(bash.contains("_worker_complete()"))
assert_true(zsh.contains("#compdef worker"))
assert_true(fish.contains("complete -c worker"))
assert_true(pwsh.contains("Register-ArgumentCompleter -Native -CommandName 'worker'"))
assert_true(@mooncli.complete_dynamic(spec, @mooncli.Bash).contains("__complete"))
assert_true(spec.to_manpage().contains(".SH OPTIONS"))
assert_true(spec.to_markdown().contains("# `worker`"))
assert_eq(@mooncli.split_cmdline("check --port '9090'"), ["check", "--port", "9090"])
```

## Annotation code generation

Structs and subcommand enums annotated with `#cli.cmd`, `#cli.sub`/`#cli.subcmd`, `#cli.flag`, `#cli.opt`, `#cli.arg`, `#cli.flatten`, and `#cli.group` are translated by `mooncli/codegen` through `moonast`:

```bash
moon run src/cmd/cligen -- -C . src/args.mbt -o src/args.g.mbt
```

The generated file contains ordinary MoonBit calls to the root runtime: `ServeArgs::cli_spec()` produces a `Spec` and `ServeArgs::from_resolved(r)` fills the annotated struct (including nested `#cli.flatten` configs and custom `ValueParser` options) or raises `Refused`.

## Conformance

- Four-layer precedence (`Preset < Config < Env < Cli`), `ArgGroup` mutual exclusion, and Damerau-Levenshtein metric laws are formally verified by Z3 in `src/laws` (`moon prove src/laws`) and `scripts/verify_formal.py`, and tested on all four targets.
- The documentation site is generated from the package interfaces; its code blocks compile on every target and the live patchbay runs a JavaScript build of the root library.

## Licence

Apache-2.0. See [LICENSE](LICENSE).
