---
name: mooncli
description: "Build zero-IO command-line parsers in MoonBit with moonbitstack/mooncli: 4-layer Preset < Config < Env < Cli precedence via moonknob, ArgGroup constraints, open ValueParser/Completer/ResponseReader contracts, fuzzy suggestions, static/dynamic Bash/Zsh/Fish/Pwsh completions, roff manpages, Markdown docs, REPL cmdline splitting, and #cli.* codegen."
---

# mooncli

```bash
moon add moonbitstack/mooncli
```

Zero-I/O CLI framework over `@moonknob` with zero compiler AST dependency in the root runtime.

## Spec parsing, layers, groups, and provenance

```moonbit
test "cli layers and provenance" {
  let spec = @mooncli.Spec::of(
    "app",
    flags=[
      @mooncli.FlagSpec::of("json", long="json"),
      @mooncli.FlagSpec::of("yaml", long="yaml"),
    ],
    options=[
      @mooncli.OptSpec::of("port", short='p', long="port", env="APP_PORT", default_val="3000"),
    ],
    groups=[@mooncli.ArgGroup::of("fmt", ["json", "yaml"], required=true)],
  )
  match spec.parse(["--json"][:], config={ "port": "4000" }, env={ "APP_PORT": "5000" }) {
    @mooncli.Run(r) => {
      assert_eq(r.get_int("port"), Some(5000))
      assert_eq(r["port"], "5000")
      assert_eq(r.layer_of("port"), Some(@mooncli.Env))
      assert_true(r.explain().contains("port = 5000 [Env]"))
    }
    _ => fail("expected Run")
  }
}
```

## Shell completions, manuals, and cmdline splitting

```moonbit
test "cli completions and docs" {
  let spec = @mooncli.Spec::of(
    "app",
    flags=[@mooncli.FlagSpec::of("verbose", short='v', long="verbose")],
  )
  assert_true(@mooncli.complete(spec, @mooncli.Bash).contains("_app_complete"))
  assert_true(@mooncli.complete_dynamic(spec, @mooncli.Zsh).contains("__complete"))
  assert_true(spec.to_manpage().contains(".SH NAME"))
  assert_true(spec.to_markdown().contains("# `app`"))
  assert_eq(@mooncli.split_cmdline("app -v 'a b'"), ["app", "-v", "a b"])
}
```

## Things to remember

- `Spec::parse(argv, env=..., config=..., wins=..., clash=..., response_reader?=..., completer?=...)` is 100% Sans-I/O: pass argv, env, config, and optional `ResponseReader`/`Completer` explicitly.
- Precedence is `Preset < Config < Env < Cli` (customizable via `@moonknob.{Wins, OnClash}`). Use `layer_of`, `provenance()`, `knob_schema()`, and `explain(redact_env~)` for config auditing.
- `parse` returns `Outcome`: `Run(r)`, `Help(text)`, `Version(text)`, or `Complete(candidates)` (when invoked as `__complete <shell> <words...>`).
- Extend parsing with open traits `ValueParser`, `Completer`, and `ResponseReader`; built-in parsers include `RangedInt`, `RangedDouble`, and `ChoiceParser`.
- `moonbitstack/mooncli/codegen` is isolated from the root runtime and supports `#cli.cmd`, `#cli.sub`/`#cli.subcmd`, `#cli.flag`, `#cli.opt(parser=...)`, `#cli.arg`, `#cli.flatten`, and `#cli.group` via `src/cmd/cligen`.
