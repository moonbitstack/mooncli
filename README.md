<p align="center">
  <img src="docs/assets/logo.svg" width="96" height="96" alt="mooncli logo">
</p>
<h1 align="center">mooncli</h1>

<p align="center"><b>Zero-I/O command-line specifications, a strict four-layer resolution lattice, shell completions, and <code>moonast</code> code generation for MoonBit.</b></p>

<p align="center"><sub>The documentation site ships two skins: a daylight model kit and a night-mode light table.</sub></p>

<p align="center">
  <a href="https://moonbitstack.github.io/mooncli/">Homepage</a> ·
  <a href="https://moonbitstack.github.io/mooncli/guide.html">Guide</a> ·
  <a href="https://moonbitstack.github.io/mooncli/api.html">API</a> ·
  <a href="https://moonbitstack.github.io/mooncli/playground.html">Patchbay</a> ·
  <a href="https://mooncakes.io/docs/moonbitstack/mooncli">mooncakes</a>
</p>

---

mooncli declares command-line interfaces once and resolves them without touching the process, environment, or filesystem. Pass argv, an environment map, and a configuration map; receive resolved values, rendered help, or a structured refusal.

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
  @mooncli.Help(_) | @mooncli.Version(_) => ()
}
```

## Features

- Pure root runtime over `moonbitlang/core/argparse` and `@moonknob.Merge`; no compiler AST dependency in command binaries
- Strict four-layer resolution: `Preset < Config < Env < Cli`, with `layer_of` reporting the winning source
- Typed getters for integers, 64-bit integers, doubles, booleans, strings, and repeated values using structured `InvalidValue` and `MissingRequired` diagnostics
- Deterministic completion generation for Bash, Zsh, Fish, and Pwsh through `complete(spec, shell)`
- `moonbitstack/mooncli/codegen` turns `#cli.cmd`, `#cli.flag`, `#cli.opt`, and `#cli.arg` struct attributes into `cli_spec()` builders and `from_resolved()` decoders over `moonast`

## Install

```bash
moon add moonbitstack/mooncli
```

Add `"moonbitstack/mooncli"` to the `import` block of the package that uses it in `moon.pkg`.

## Layer resolution

| Layer | Source | Passed as |
|:--|:--|:--|
| `Preset` | `default_val` on the specification | declared on `FlagSpec`, `OptSpec`, or `ArgSpec` |
| `Config` | configuration record | `config={ ... }` |
| `Env` | environment map | `env={ ... }` |
| `Cli` | command-line tokens | first argument to `parse` |

The highest active layer wins. A value coming from argparse itself as a default never masks `Config` or `Env`.

## Typed values and refusals

```moonbit
let spec = @mooncli.Spec::of(
  "worker",
  options=[@mooncli.OptSpec::of("port", long="port")],
)
match spec.parse(["--port", "fast"][:]) {
  @mooncli.Run(r) => {
    try {
      ignore(r.get_int("port"))
      fail("expected InvalidValue")
    } catch {
      @mooncli.InvalidValue(key~, expected~, got~) => {
        assert_eq(key, "port")
        assert_eq(expected, "Int")
        assert_eq(got, "fast")
      }
      e => fail("unexpected: \{e}")
    }
  }
  _ => fail("expected Run")
}
```

## Shell completions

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
```

## Annotation code generation

Structs annotated with `#cli.cmd`, `#cli.flag`, `#cli.opt`, and `#cli.arg` are translated by the `mooncli/codegen` package through `moonast`. Run the bundled generator from a module that depends on `moonbitstack/mooncli`:

```bash
moon run src/cmd/cligen -- -C . src/args.mbt -o src/args.g.mbt
```

The generated file contains ordinary MoonBit calls to the root runtime: `ServeArgs::cli_spec()` produces a `Spec` and `ServeArgs::from_resolved(r)` fills the annotated struct or raises `Refused`.

## Conformance

- Four-layer precedence (`Preset < Config < Env < Cli`), help layout, and completion generation are checked by `scripts/verify_formal.py` with Z3 and exercised on all four targets.
- The documentation site is generated from the package interfaces; its code blocks compile on every target and the live patchbay runs a JavaScript build of the root library.

## Licence

Apache-2.0. See [LICENSE](LICENSE).
