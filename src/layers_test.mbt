// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn service_spec() -> @mooncli.Spec {
  @mooncli.Spec::of(
    "svc",
    version="1.0.0",
    about="Service with subcommands",
    flags=[
      @mooncli.FlagSpec::of(
        "debug",
        short='d',
        long="debug",
        about="Debug logging",
        env="SVC_DEBUG",
        config_key="debug",
      ),
    ],
    options=[
      @mooncli.OptSpec::of(
        "port",
        short='p',
        long="port",
        about="Listen port",
        env="SVC_PORT",
        config_key="port",
        default_val="80",
      ),
    ],
    subcommands=[
      @mooncli.Spec::of(
        "serve",
        about="Serve traffic",
        flags=[
          @mooncli.FlagSpec::of(
            "tls",
            long="tls",
            about="Enable TLS",
            env="SERVE_TLS",
            config_key="serve_tls",
          ),
        ],
        options=[
          @mooncli.OptSpec::of(
            "workers",
            short='w',
            long="workers",
            about="Worker count",
            env="SERVE_WORKERS",
            config_key="workers",
            default_val="2",
          ),
        ],
        positionals=[
          @mooncli.ArgSpec::of(
            "root",
            about="Document root",
            default_val=".",
            required=false,
          ),
        ],
      ),
      @mooncli.Spec::of("pause", about="Pause traffic"),
    ],
  )
}

///|
fn layered_spec() -> @mooncli.Spec {
  @mooncli.Spec::of(
    "tool",
    version="3.4.5",
    about="Layer probe",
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
        "loud",
        short='l',
        long="loud",
        about="Be loud",
        env="TOOL_LOUD",
        config_key="loud",
      ),
    ],
    options=[
      @mooncli.OptSpec::of(
        "port",
        short='p',
        long="port",
        about="Port",
        env="TOOL_PORT",
        config_key="port",
        default_val="80",
      ),
      @mooncli.OptSpec::of(
        "rate",
        long="rate",
        about="Sampling rate",
        env="TOOL_RATE",
        config_key="rate",
        default_val="1.5",
      ),
      @mooncli.OptSpec::of(
        "big",
        long="big",
        about="Large counter",
        env="TOOL_BIG",
        config_key="big",
        default_val="9000000000",
      ),
      @mooncli.OptSpec::of(
        "mode",
        short='m',
        long="mode",
        about="Mode",
        config_key="mode",
        default_val="safe",
      ),
      @mooncli.OptSpec::of(
        "toggle",
        long="toggle",
        about="Boolean option",
        default_val="on",
      ),
      @mooncli.OptSpec::of("note", long="note", about="Optional note"),
      @mooncli.OptSpec::of(
        "name",
        long="name",
        about="Release name",
        env="TOOL_NAME",
        config_key="name",
        required=true,
      ),
      @mooncli.OptSpec::of(
        "item",
        short='i',
        long="item",
        about="Repeatable item",
        multiple=true,
      ),
    ],
    positionals=[
      @mooncli.ArgSpec::of(
        "src",
        about="Source",
        env="TOOL_SRC",
        config_key="src",
        default_val="stdin",
        required=false,
      ),
      @mooncli.ArgSpec::of(
        "dst",
        about="Destination",
        env="TOOL_DST",
        config_key="dst",
        default_val="out",
        required=false,
      ),
    ],
  )
}

///|
test "preset then config then env then cli layers" {
  let spec = layered_spec()

  // Preset baseline: port, rate, big, mode, toggle, src, and subcommand-free defaults.
  match spec.parse([][:], config={ "name": "alpha", "dst": "out" }) {
    @mooncli.Run(r) => {
      assert_eq(r.get_int("port"), Some(80))
      assert_eq(r.layer_of("port"), Some(@mooncli.Preset))
      assert_false(r.flag("loud"))
      assert_eq(r.layer_of("loud"), Some(@mooncli.Preset))
      assert_eq(r.get_string("src"), Some("stdin"))
      assert_eq(r.layer_of("src"), Some(@mooncli.Preset))
      assert_eq(r.get_string("name"), Some("alpha"))
      assert_eq(r.layer_of("name"), Some(@mooncli.Config))
      assert_eq(r.get_string("dst"), Some("out"))
      assert_eq(r.layer_of("dst"), Some(@mooncli.Config))
      assert_true(r.subcommand() is None)
    }
    _ => fail("expected Run")
  }

  // Config overrides preset, including booleans.
  match
    spec.parse([][:], config={
      "name": "alpha",
      "dst": "out",
      "port": "9000",
      "loud": "yes",
      "src": "config-src",
      "mode": "turbo",
      "item": "one",
    }) {
    @mooncli.Run(r) => {
      assert_eq(r.get_int("port"), Some(9000))
      assert_eq(r.layer_of("port"), Some(@mooncli.Config))
      assert_true(r.flag("loud"))
      assert_eq(r.layer_of("loud"), Some(@mooncli.Config))
      assert_eq(r.get_string("src"), Some("config-src"))
      assert_eq(r.layer_of("src"), Some(@mooncli.Config))
      assert_eq(r.get_string("mode"), Some("turbo"))
      assert_eq(r.get_strings("item"), ["one"][:])
    }
    _ => fail("expected Run")
  }

  // Env overrides config and preset.
  match
    spec.parse(
      [][:],
      config={
        "name": "alpha",
        "dst": "out",
        "port": "9000",
        "loud": "true",
        "mode": "turbo",
      },
      env={
        "TOOL_PORT": "9100",
        "TOOL_LOUD": "no",
        "TOOL_RATE": "2.25",
        "TOOL_BIG": "-9000000000",
        "TOOL_SRC": "env-src",
        "TOOL_NAME": "beta",
      },
    ) {
    @mooncli.Run(r) => {
      assert_eq(r.get_int("port"), Some(9100))
      assert_eq(r.layer_of("port"), Some(@mooncli.Env))
      assert_false(r.flag("loud"))
      assert_eq(r.layer_of("loud"), Some(@mooncli.Env))
      assert_eq(r.get_double("rate"), Some(2.25))
      assert_eq(r.layer_of("rate"), Some(@mooncli.Env))
      assert_eq(r.get_int64("big"), Some(-9000000000L))
      assert_eq(r.layer_of("big"), Some(@mooncli.Env))
      assert_eq(r.get_string("src"), Some("env-src"))
      assert_eq(r.layer_of("src"), Some(@mooncli.Env))
      assert_eq(r.get_string("name"), Some("beta"))
      assert_eq(r.layer_of("name"), Some(@mooncli.Env))
      assert_eq(r.get_string("mode"), Some("turbo"))
      assert_eq(r.layer_of("mode"), Some(@mooncli.Config))
    }
    _ => fail("expected Run")
  }

  // Cli overrides env, config, and preset; repeated options accumulate.
  match
    spec.parse(
      [
        "-vvv", "--port", "9200", "--rate", "3.5", "--big", "123456789012", "--name",
        "cli", "-i", "x", "-i", "y", "src-cli", "dst-cli",
      ][:],
      config={ "name": "alpha", "dst": "out" },
      env={ "TOOL_PORT": "9100", "TOOL_NAME": "beta", "TOOL_SRC": "env-src" },
    ) {
    @mooncli.Run(r) => {
      assert_eq(r.count("verbose"), 3)
      assert_true(r.flag("verbose"))
      assert_eq(r.layer_of("verbose"), Some(@mooncli.Cli))
      assert_eq(r.get_int("port"), Some(9200))
      assert_eq(r.layer_of("port"), Some(@mooncli.Cli))
      assert_eq(r.get_double("rate"), Some(3.5))
      assert_eq(r.get_int64("big"), Some(123456789012L))
      assert_eq(r.get_strings("item"), ["x", "y"][:])
      assert_eq(r.get_string("item"), Some("y"))
      assert_eq(r.get_string("name"), Some("cli"))
      assert_eq(r.get_string("src"), Some("src-cli"))
      assert_eq(r.layer_of("src"), Some(@mooncli.Cli))
      assert_eq(r.get_string("dst"), Some("dst-cli"))
      assert_eq(r.layer_of("dst"), Some(@mooncli.Cli))
      assert_true(r.subcommand() is None)
    }
    _ => fail("expected Run")
  }
}

///|
test "missing required option reports MissingRequired and optional positional stays absent" {
  let spec = layered_spec()
  try {
    ignore(spec.parse([][:]))
    fail("expected MissingRequired(name)")
  } catch {
    @mooncli.MissingRequired("name") => ()
    e => fail("unexpected: \{e}")
  }
  match spec.parse([][:], config={ "name": "alpha" }) {
    @mooncli.Run(r) => {
      assert_eq(r.get_string("dst"), Some("out"))
      assert_eq(r.layer_of("dst"), Some(@mooncli.Preset))
    }
    _ => fail("expected Run with positional preset")
  }
  match spec.parse(["only-one"][:], config={ "name": "alpha" }) {
    @mooncli.Run(r) => {
      assert_eq(r.get_string("src"), Some("only-one"))
      assert_eq(r.layer_of("src"), Some(@mooncli.Cli))
      assert_eq(r.get_string("dst"), Some("out"))
      assert_eq(r.layer_of("dst"), Some(@mooncli.Preset))
    }
    _ => fail("expected Run with single positional")
  }
}

///|
test "invalid booleans and typed conversions raise InvalidValue" {
  let spec = layered_spec()
  try {
    ignore(
      spec.parse([][:], config={
        "name": "alpha",
        "dst": "out",
        "loud": "maybe",
      }),
    )
    fail("expected InvalidValue for config bool")
  } catch {
    @mooncli.InvalidValue(key="loud", expected="Bool", got="maybe") => ()
    e => fail("unexpected: \{e}")
  }
  try {
    ignore(
      spec.parse([][:], config={ "name": "alpha", "dst": "out" }, env={
        "TOOL_LOUD": "sometimes",
      }),
    )
    fail("expected ParseFailed for env bool")
  } catch {
    @mooncli.ParseFailed(msg) => assert_true(msg.contains("sometimes"))
    e => fail("unexpected: \{e}")
  }

  let base_config : Map[String, String] = {
    "name": "alpha",
    "dst": "out",
    "port": "not-int",
    "rate": "not-double",
    "big": "not-int64",
    "toggle": "perhaps",
  }
  match spec.parse([][:], config=base_config) {
    @mooncli.Run(r) => {
      try {
        ignore(r.get_int("port"))
        fail("expected InvalidValue for Int")
      } catch {
        @mooncli.InvalidValue(key="port", expected="Int", got="not-int") => ()
        e => fail("unexpected: \{e}")
      }
      try {
        ignore(r.get_double("rate"))
        fail("expected InvalidValue for Double")
      } catch {
        @mooncli.InvalidValue(key="rate", expected="Double", got="not-double") =>
          ()
        e => fail("unexpected: \{e}")
      }
      try {
        ignore(r.get_int64("big"))
        fail("expected InvalidValue for Int64")
      } catch {
        @mooncli.InvalidValue(key="big", expected="Int64", got="not-int64") =>
          ()
        e => fail("unexpected: \{e}")
      }
      try {
        ignore(r.get_bool("toggle"))
        fail("expected InvalidValue for Bool option")
      } catch {
        @mooncli.InvalidValue(key="toggle", expected="Bool", got="perhaps") =>
          ()
        e => fail("unexpected: \{e}")
      }
      assert_eq(r.get_bool("loud"), Some(false))
      assert_eq(r.get_bool("verbose"), Some(false))
      assert_eq(r.get_string("note"), None)
      assert_eq(r.get_int("note"), None)
      assert_eq(r.get_int64("note"), None)
      assert_eq(r.get_double("note"), None)
      assert_eq(r.get_bool("note"), None)
      try {
        ignore(r.require_string("note"))
        fail("expected MissingRequired(note)")
      } catch {
        @mooncli.MissingRequired("note") => ()
        e => fail("unexpected: \{e}")
      }
    }
    _ => fail("expected Run")
  }
}

///|
test "boolean option accepts all truthy and falsy spellings" {
  let spec = layered_spec()
  let cases : Array[(String, Bool)] = [
    ("true", true),
    ("1", true),
    ("yes", true),
    ("ON", true),
    ("false", false),
    ("0", false),
    ("no", false),
    ("Off", false),
  ]
  for entry in cases {
    match
      spec.parse([][:], config={
        "name": "alpha",
        "dst": "out",
        "toggle": entry.0,
      }) {
      @mooncli.Run(r) => assert_eq(r.get_bool("toggle"), Some(entry.1))
      _ => fail("expected Run")
    }
  }
}

///|
test "unknown arguments raise ParseFailed" {
  let spec = layered_spec()
  try {
    ignore(spec.parse(["--definitely-not-a-flag"][:]))
    fail("expected ParseFailed")
  } catch {
    @mooncli.ParseFailed(msg) =>
      assert_true(msg.contains("--definitely-not-a-flag"))
    e => fail("unexpected: \{e}")
  }
}

///|
test "help and version outcomes match the rendered spec" {
  let spec = layered_spec()
  match spec.parse(["--help"][:]) {
    @mooncli.Help(text) => {
      assert_eq(text.trim_end().to_owned(), spec.help().trim_end().to_owned())
      assert_true(text.contains("Usage: tool"))
      assert_true(text.contains("Layer probe"))
      assert_true(text.contains("--port"))
      assert_true(text.contains("TOOL_PORT"))
    }
    _ => fail("expected Help")
  }
  match spec.parse(["--version"][:]) {
    @mooncli.Version(text) => assert_eq(text.trim_end().to_owned(), "3.4.5")
    _ => fail("expected Version")
  }
  match service_spec().parse(["serve", "--help"][:]) {
    @mooncli.Help(text) => {
      assert_true(text.contains("serve"))
      assert_true(text.contains("--workers"))
    }
    _ => fail("expected Help for subcommand")
  }
}

///|
test "single-dash short flags and attached values match cli layer" {
  let spec = layered_spec()
  match spec.parse(["-p9200", "-vv", "--name=short", "a", "b"][:]) {
    @mooncli.Run(r) => {
      assert_eq(r.get_int("port"), Some(9200))
      assert_eq(r.layer_of("port"), Some(@mooncli.Cli))
      assert_eq(r.count("verbose"), 2)
      assert_eq(r.get_string("name"), Some("short"))
      assert_eq(r.get_string("src"), Some("a"))
      assert_eq(r.get_string("dst"), Some("b"))
    }
    _ => fail("expected Run")
  }
}

///|
test "subcommand resolves its own layers and keeps root layers independent" {
  let spec = service_spec()
  match
    spec.parse(
      ["--port", "7000", "serve", "--workers", "7"][:],
      config={ "port": "6000", "serve_tls": "false", "workers": "4" },
      env={
        "SVC_PORT": "6500",
        "SERVE_WORKERS": "8",
        "SERVE_TLS": "true",
        "SVC_DEBUG": "1",
      },
    ) {
    @mooncli.Run(r) => {
      assert_eq(r.get_int("port"), Some(7000))
      assert_eq(r.layer_of("port"), Some(@mooncli.Cli))
      assert_true(r.flag("debug"))
      assert_eq(r.layer_of("debug"), Some(@mooncli.Env))
      match r.subcommand() {
        Some(("serve", sr)) => {
          assert_eq(sr.get_int("workers"), Some(7))
          assert_eq(sr.layer_of("workers"), Some(@mooncli.Cli))
          assert_true(sr.flag("tls"))
          assert_eq(sr.layer_of("tls"), Some(@mooncli.Env))
          assert_eq(sr.get_string("root"), Some("."))
          assert_eq(sr.layer_of("root"), Some(@mooncli.Preset))
        }
        _ => fail("expected serve subcommand")
      }
    }
    _ => fail("expected Run")
  }
  match spec.parse(["pause"][:], config={ "serve_tls": "true" }) {
    @mooncli.Run(r) =>
      match r.subcommand() {
        Some(("pause", sr)) => {
          assert_eq(sr.get_int("workers"), None)
          assert_true(sr.subcommand() is None)
        }
        _ => fail("expected pause subcommand")
      }
    _ => fail("expected Run")
  }
  match spec.parse([][:], config={ "workers": "4" }) {
    @mooncli.Run(r) => {
      assert_eq(r.get_int("port"), Some(80))
      assert_eq(r.layer_of("port"), Some(@mooncli.Preset))
      assert_true(r.subcommand() is None)
    }
    _ => fail("expected Run")
  }
}
