// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn sample_spec() -> @mooncli.Spec {
  @mooncli.Spec::of(
    "moontool",
    version="1.2.3",
    about="Deterministic pipeline runner",
    flags=[
      @mooncli.FlagSpec::of(
        "verbose",
        short='v',
        long="verbose",
        about="Increase verbosity",
        count=true,
        global=true,
      ),
      @mooncli.FlagSpec::of(
        "dry_run",
        long="dry-run",
        env="TOOL_DRY",
        config_key="dry_run",
        about="Do not mutate state",
      ),
    ],
    options=[
      @mooncli.OptSpec::of(
        "port",
        short='p',
        long="port",
        env="TOOL_PORT",
        config_key="port",
        default_val="8080",
        about="Listen port",
      ),
      @mooncli.OptSpec::of(
        "tag",
        short='t',
        long="tag",
        multiple=true,
        about="Filter tags",
      ),
    ],
    positionals=[
      @mooncli.ArgSpec::of(
        "input",
        default_val="stdin",
        required=false,
        about="Input path",
      ),
    ],
    subcommands=[
      @mooncli.Spec::of("build", about="Compile artifacts", options=[
        @mooncli.OptSpec::of(
          "jobs",
          short='j',
          long="jobs",
          env="TOOL_JOBS",
          default_val="4",
          about="Parallel jobs",
        ),
      ]),
    ],
  )
}

///|
test "4-layer precedence Preset < Config < Env < Cli" {
  let spec = sample_spec()

  // Layer 1: Preset wins when nothing else is supplied.
  match spec.parse([][:]) {
    @mooncli.Run(r) => {
      assert_eq(r.get_int("port"), Some(8080))
      assert_eq(r.layer_of("port"), Some(@mooncli.Preset))
      assert_eq(r.get_string("input"), Some("stdin"))
    }
    _ => fail("expected Run")
  }

  // Layer 2: Config overrides Preset (must NOT be masked by argparse Default!).
  match spec.parse([][:], config={ "port": "9000", "dry_run": "true" }) {
    @mooncli.Run(r) => {
      assert_eq(r.get_int("port"), Some(9000))
      assert_eq(r.layer_of("port"), Some(@mooncli.Config))
      assert_true(r.flag("dry_run"))
      assert_eq(r.layer_of("dry_run"), Some(@mooncli.Config))
    }
    _ => fail("expected Run")
  }

  // Layer 3: Env overrides Config and Preset.
  match
    spec.parse([][:], config={ "port": "9000" }, env={ "TOOL_PORT": "9100" }) {
    @mooncli.Run(r) => {
      assert_eq(r.get_int("port"), Some(9100))
      assert_eq(r.layer_of("port"), Some(@mooncli.Env))
    }
    _ => fail("expected Run")
  }

  // Layer 4: CLI overrides Env, Config, and Preset, plus subcommand & count flags.
  match
    spec.parse(
      ["-vvv", "--port", "9200", "-t", "fast", "-t", "z3", "build", "-j", "16"][:],
      config={ "port": "9000", "jobs": "2" },
      env={ "TOOL_PORT": "9100", "TOOL_JOBS": "8" },
    ) {
    @mooncli.Run(r) => {
      assert_eq(r.count("verbose"), 3)
      assert_true(r.flag("verbose"))
      assert_eq(r.get_int("port"), Some(9200))
      assert_eq(r.layer_of("port"), Some(@mooncli.Cli))
      assert_eq(r.get_strings("tag"), ["fast", "z3"][:])
      match r.subcommand() {
        Some(("build", sub_r)) => {
          assert_eq(sub_r.get_int("jobs"), Some(16))
          assert_eq(sub_r.layer_of("jobs"), Some(@mooncli.Cli))
        }
        _ => fail("expected build subcommand")
      }
    }
    _ => fail("expected Run")
  }
}

///|
test "Help, Version, and typed conversion error paths" {
  let spec = sample_spec()
  assert_true(spec.parse(["--help"][:]) is @mooncli.Help(_))
  assert_true(spec.parse(["--version"][:]) is @mooncli.Version(_))

  try {
    let _ = match spec.parse(["--port", "not-a-number"][:]) {
      @mooncli.Run(r) => r.get_int("port")
      _ => None
    }
    fail("expected InvalidValue")
  } catch {
    @mooncli.InvalidValue(key="port", expected="Int", got="not-a-number") => ()
    e => fail("unexpected: \{e}")
  }
}

///|
test "Deterministic completion scripts for Bash, Zsh, Fish, Pwsh" {
  let spec = sample_spec()
  let bash = @mooncli.complete(spec, @mooncli.Bash)
  assert_true(bash.contains("_moontool_complete()"))
  assert_true(bash.contains("--port"))
  assert_true(bash.contains("build)"))

  let zsh = @mooncli.complete(spec, @mooncli.Zsh)
  assert_true(zsh.contains("#compdef moontool"))
  assert_true(zsh.contains("--verbose"))

  let fish = @mooncli.complete(spec, @mooncli.Fish)
  assert_true(fish.contains("complete -c moontool"))
  assert_true(fish.contains("__fish_seen_subcommand_from build"))

  let pwsh = @mooncli.complete(spec, @mooncli.Pwsh)
  assert_true(
    pwsh.contains("Register-ArgumentCompleter -Native -CommandName 'moontool'"),
  )
}

///|
test "negatable --no-<flag>, validate_choices, and help_width wrapping" {
  let spec = sample_spec()
  // --no-dry-run overrides Env/Config true back to false at Layer::Cli
  match
    spec.parse(["--no-dry-run"][:], config={ "dry_run": "true" }, env={
      "TOOL_DRY": "true",
    }) {
    @mooncli.Run(r) => {
      assert_false(r.flag("dry_run"))
      assert_eq(r.layer_of("dry_run"), Some(@mooncli.Cli))
    }
    _ => fail("expected Run")
  }
  // validate_choices accepts valid choice and rejects invalid choice
  match spec.parse(["-t", "fast"][:]) {
    @mooncli.Run(r) => {
      spec.validate_choices(r, { "tag": ["fast", "safe"] })
      let refused = try {
        spec.validate_choices(r, { "tag": ["safe", "strict"] })
        false
      } catch {
        @mooncli.InvalidValue(key="tag", got="fast", ..) => true
        _ => false
      }
      assert_true(refused)
    }
    _ => fail("expected Run")
  }
  let wrapped = spec.help_width(width=40)
  assert_true(wrapped.contains("moontool"))
}
