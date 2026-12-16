<h1 align="center">mooncli</h1>

<p align="center"><b>Zero-IO CLI specifications, 4-layer configuration resolution, shell completions, and <code>moonast</code> derive codegen for MoonBit.</b></p>

---

```moonbit
// Define a CLI without performing process or filesystem IO.
let spec = @mooncli.Spec::of(
  "worker",
  version="0.1.0",
  about="Task runner",
  flags=[@mooncli.FlagSpec::of("dry_run", long="dry-run", env="WORKER_DRY")],
  options=[@mooncli.OptSpec::of("port", short='p', long="port", env="WORKER_PORT", default_val="8080")],
)
match spec.parse(["--port", "9090"][:], config={ "port": "8000" }, env={ "WORKER_PORT": "8500" }) {
  @mooncli.Run(r) => {
    assert_eq(r.get_int("port"), Some(9090))
    assert_eq(r.layer_of("port"), Some(@mooncli.Cli))
  }
  @mooncli.Help(_) | @mooncli.Version(_) => ()
}
```

## Features

- Pure root runtime over `moonbitlang/core/argparse` + `@moonknob.Merge` (zero compiler AST overhead in CLI binaries)
- Strict 4-layer resolution lattice: `Preset < Config < Env < Cli` (`Default` in `argparse` never overrides `Config`)
- Deterministic shell completion generation for `Bash`, `Zsh`, `Fish`, and `Pwsh`
- `moonbitstack/mooncli/codegen` (`#cli.cmd`, `#cli.flag`, `#cli.opt`, `#cli.arg`) via `moonast`

## Install

```bash
moon add moonbitstack/mooncli
```

## Conformance

- 4-layer config precedence (`Preset < Config < Env < Cli`), help layout, and shell completion generation verified with Z3 (`scripts/verify_formal.py`) and 4-target tests.

## Licence

Apache-2.0. See [LICENSE](LICENSE).
