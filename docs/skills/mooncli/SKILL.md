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
