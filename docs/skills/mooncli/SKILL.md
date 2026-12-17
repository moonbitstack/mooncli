---
name: mooncli
description: "Build zero-IO command-line parsers in MoonBit with moonbitstack/mooncli, resolving Preset < Config < Env < Cli precedence via moonknob, emitting Bash/Zsh/Fish/Pwsh completion scripts, and generating typed decoders from #cli struct attributes."
---

# mooncli

```bash
moon add moonbitstack/mooncli
```

Zero-I/O CLI framework over `moonbitlang/core/argparse` and `moonknob`.

## Spec parsing and layer precedence

```moonbit
test "cli layers" {
  let spec = @mooncli.Spec::of(
    "app",
    options=[@mooncli.OptSpec::of("port", short='p', long="port", env="APP_PORT", default_val="3000")],
  )
  match spec.parse([][:], config={ "port": "4000" }, env={ "APP_PORT": "5000" }) {
    @mooncli.Run(r) => {
      assert_eq(r.get_int("port"), Some(5000))
      assert_eq(r.layer_of("port"), Some(@mooncli.Env))
    }
    _ => fail("expected Run")
  }
}
```

## Shell completions

```moonbit
test "cli completions" {
  let spec = @mooncli.Spec::of("app", flags=[@mooncli.FlagSpec::of("verbose", short='v', long="verbose")])
  let bash = @mooncli.complete(spec, @mooncli.Bash)
  assert_true(bash.contains("_app_complete"))
}
```

## Things to remember

- `Spec::parse(argv, env=..., config=...)` is pure: it never reads the process environment, filesystem, or argv. Build the maps yourself.
- The precedence lattice is `Preset < Config < Env < Cli`. Use `layer_of` when an application needs to explain where a value came from.
- `parse` returns `Outcome`: `Run(r)`, `Help(text)`, or `Version(text)`. Typed getters (`get_int`, `get_strings`, and others) raise `Refused` with `InvalidValue` or `MissingRequired`; they are not thrown from `parse`.
- `moonbitstack/mooncli/codegen` is a separate package using `moonast`; the root runtime has no compiler dependency. Generate decoders with the bundled `cmd/cligen` executable.
