// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
#derive(Eq, Debug)
struct SemVer {
  major : Int32
  minor : Int32
  patch : Int32
}

///|
impl @mooncli.ValueParser for SemVer with fn parse_value(raw, key~) {
  let parts : Array[String] = []
  for p in raw.to_owned().split(".") {
    parts.push(p.to_owned())
  }
  if parts.length() != 3 {
    raise @mooncli.InvalidValue(
      key~,
      expected="SemVer(x.y.z)",
      got=raw.to_owned(),
    )
  }
  let major = @string.parse_int(parts[0]) catch {
    _ =>
      raise @mooncli.InvalidValue(
        key~,
        expected="SemVer(x.y.z)",
        got=raw.to_owned(),
      )
  }
  let minor = @string.parse_int(parts[1]) catch {
    _ =>
      raise @mooncli.InvalidValue(
        key~,
        expected="SemVer(x.y.z)",
        got=raw.to_owned(),
      )
  }
  let patch = @string.parse_int(parts[2]) catch {
    _ =>
      raise @mooncli.InvalidValue(
        key~,
        expected="SemVer(x.y.z)",
        got=raw.to_owned(),
      )
  }
  { major, minor, patch, }
}

///|
impl @mooncli.ValueParser for SemVer with fn type_name(_) {
  "SemVer"
}

///|
impl @mooncli.ValueParser for SemVer with fn value_hint(_) {
  @mooncli.CommandName
}

///|
struct EnvCompleter {}

///|
impl @mooncli.Completer for EnvCompleter with fn complete_word(_, prefix~, ctx~) {
  let env_name = ctx.get_string("env").unwrap_or("dev")
  let pool = if env_name == "prod" {
    [
      @mooncli.Candidate::of("us-east-prod", description="Primary prod cluster"),
      @mooncli.Candidate::of(
        "eu-west-prod",
        description="Secondary prod cluster",
      ),
    ]
  } else {
    [
      @mooncli.Candidate::of("local-dev", description="Local sandbox"),
      @mooncli.Candidate::of("staging-01", description="Staging cluster"),
    ]
  }
  let pref = prefix.to_owned()
  pool.filter(fn(c) { c.value.has_prefix(pref) })
}

///|
test "CL03 & CL08: Resolved indexing, iter, custom ValueParser, RangedInt/Double, ChoiceParser, ValueHint" {
  let spec = @mooncli.Spec::of(
    "rel",
    flags=[@mooncli.FlagSpec::of("dry", long="dry")],
    options=[
      @mooncli.OptSpec::of("ver", long="ver", value_hint=@mooncli.FilePath),
      @mooncli.OptSpec::of("port", long="port", default_val="8080"),
      @mooncli.OptSpec::of("ratio", long="ratio", default_val="0.75"),
      @mooncli.OptSpec::of("fmt", long="fmt", default_val="JSON"),
      @mooncli.OptSpec::of("dir", long="dir", value_hint=@mooncli.DirPath),
      @mooncli.OptSpec::of("url", long="url", value_hint=@mooncli.Url),
    ],
  )
  match spec.parse(["--dry", "--ver", "1.4.2", "--port", "9090"][:]) {
    @mooncli.Run(r) => {
      // CL03 indexing & iter
      assert_eq(r["port"], "9090")
      assert_eq(r["dry"], "true")
      let mut saw_port = false
      for pair in r.iter() {
        if pair.0 == "port" && pair.1 == ["9090"] {
          saw_port = true
        }
      }
      assert_true(saw_port)
      // CL08 custom ValueParser
      let v : SemVer? = r.get_parsed("ver")
      assert_eq(v, Some({ major: 1, minor: 4, patch: 2, }))
      let req_v : SemVer = r.require_parsed("ver")
      assert_eq(req_v.minor, 4)
      // RangedInt & RangedDouble & ChoiceParser
      let port_range = @mooncli.RangedInt::of(1, 65535)
      assert_eq(
        r.get_with("port", raw => port_range.parse_value(raw, key="port")),
        Some(9090),
      )
      let bad_port = try {
        ignore(port_range.parse_value("70000", key="port"))
        false
      } catch {
        @mooncli.InvalidValue(key="port", expected="Int[1..65535]", got="70000") =>
          true
        _ => false
      }
      assert_true(bad_port)
      let dbl_range = @mooncli.RangedDouble::of(0.0, 1.0)
      assert_eq(
        r.get_with("ratio", raw => dbl_range.parse_value(raw, key="ratio")),
        Some(0.75),
      )
      let cp = @mooncli.ChoiceParser::of(
        ["json", "yaml", "toml"],
        ignore_case=true,
      )
      assert_eq(
        r.get_with("fmt", raw => cp.parse_value(raw, key="fmt")),
        Some("json"),
      )
    }
    _ => fail("expected Run")
  }
  // ValueHint propagates into Zsh and Fish completions
  let zsh = @mooncli.complete(spec, @mooncli.Zsh)
  assert_true(zsh.contains(":value:_files"))
  assert_true(zsh.contains(":value:_path_files -/"))
  assert_true(zsh.contains(":value:_urls"))
  let fish = @mooncli.complete(spec, @mooncli.Fish)
  assert_true(fish.contains("-F"))
  assert_true(fish.contains("__fish_complete_directories"))
}

///|
test "CL04: help_width wrapping, custom headings, and ColorMode ANSI styling" {
  let spec = @mooncli.Spec::of(
    "srv",
    version="2.0.0",
    about="Serve HTTP traffic across multiple workers with graceful shutdown support",
    options=[
      @mooncli.OptSpec::of(
        "host",
        long="host",
        heading="Network Options",
        env="SRV_HOST",
        default_val="127.0.0.1",
        about="Bind address for incoming TCP connections across interfaces",
      ),
      @mooncli.OptSpec::of(
        "format",
        long="format",
        heading="Output Options",
        possible_values=["json", "text"],
        about="Structured log output format",
      ),
    ],
  )
  let plain60 = spec.help_width(width=60, color=@mooncli.Never)
  assert_false(plain60.contains("\u001b["))
  assert_true(plain60.contains("Usage: srv"))
  assert_true(plain60.contains("Network Options:"))
  assert_true(plain60.contains("Output Options:"))
  assert_true(plain60.contains("SRV_HOST"))
  assert_true(plain60.contains("127.0.0.1"))
  let plain120 = spec.help_width(width=120, color=@mooncli.Never)
  assert_true(plain120.contains("[env: SRV_HOST]"))
  assert_true(plain120.contains("[default: 127.0.0.1]"))
  let styled = spec.help_width(width=80, color=@mooncli.Always)
  assert_true(styled.contains("\u001b[1;36m"))
  assert_true(styled.contains("\u001b[1;32m"))
  let auto_no_color = spec.help_width(
    width=80,
    color=@mooncli.Auto,
    env={ "NO_COLOR": "1" },
    is_tty=true,
  )
  assert_false(auto_no_color.contains("\u001b["))
  let auto_tty = spec.help_width(width=80, color=@mooncli.Auto, is_tty=true)
  assert_true(auto_tty.contains("\u001b["))
}

///|
test "CL10: dynamic __complete protocol and four-shell dynamic wrapper scripts" {
  let spec = @mooncli.Spec::of(
    "deployctl",
    options=[
      @mooncli.OptSpec::of("env", short='e', long="env", possible_values=[
        "dev", "prod",
      ]),
    ],
    subcommands=[@mooncli.Spec::of("rollout", about="Roll out service")],
  )
  let comp = EnvCompleter::{ }
  match
    spec.parse(["__complete", "zsh", "--env", "prod", "us-"][:], completer=comp) {
    @mooncli.Complete(cands) => {
      assert_eq(cands.length(), 1)
      assert_eq(cands[0].value, "us-east-prod")
      assert_eq(cands[0].description, "Primary prod cluster")
      let wire = @mooncli.format_candidates(cands[:], @mooncli.Zsh)
      assert_eq(wire, "us-east-prod\tPrimary prod cluster\n")
      let bash_wire = @mooncli.format_candidates(cands[:], @mooncli.Bash)
      assert_eq(bash_wire, "us-east-prod\n")
    }
    _ => fail("expected Complete")
  }
  match
    spec.parse(["__complete", "fish", "--env", "dev", "st"][:], completer=comp) {
    @mooncli.Complete(cands) => {
      assert_eq(cands.length(), 1)
      assert_eq(cands[0].value, "staging-01")
    }
    _ => fail("expected Complete")
  }
  for sh in [@mooncli.Bash, @mooncli.Zsh, @mooncli.Fish, @mooncli.Pwsh] {
    let script = @mooncli.complete_dynamic(spec, sh)
    assert_true(script.contains("__complete"))
    assert_true(script.contains("deployctl"))
  }
}

///|
test "CL11: UNIX roff manpage and recursive Markdown generation" {
  let spec = @mooncli.Spec::of(
    "moontool",
    version="1.2.3",
    about="Deterministic pipeline runner",
    flags=[
      @mooncli.FlagSpec::of(
        "verbose",
        short='v',
        long="verbose",
        about="Verbose",
      ),
    ],
    options=[
      @mooncli.OptSpec::of(
        "port",
        short='p',
        long="port",
        env="TOOL_PORT",
        default_val="8080",
        about="Listen port",
      ),
    ],
    positionals=[@mooncli.ArgSpec::of("input", about="Input file")],
    subcommands=[
      @mooncli.Spec::of("build", aliases=["b"], about="Build artifacts", options=[
        @mooncli.OptSpec::of(
          "jobs",
          short='j',
          long="jobs",
          default_val="4",
          about="Jobs",
        ),
      ]),
    ],
  )
  let man = spec.to_manpage(
    section=1,
    date="2026-12-26",
    source="moontool 1.2.3",
  )
  assert_true(man.contains(".TH \"MOONTOOL\" \"1\" \"2026-12-26\""))
  assert_true(man.contains(".SH NAME"))
  assert_true(man.contains(".SH SYNOPSIS"))
  assert_true(man.contains(".SH OPTIONS"))
  assert_true(man.contains(".SH ARGUMENTS"))
  assert_true(man.contains(".SH SUBCOMMANDS"))
  assert_true(man.contains(".SH ENVIRONMENT"))
  assert_true(man.contains("TOOL_PORT"))
  let md = spec.to_markdown(heading_level=1)
  assert_true(md.contains("# `moontool`"))
  assert_true(md.contains("## `moontool build`"))
  assert_true(md.contains("`TOOL_PORT`"))
  assert_true(md.contains("`8080`"))
  assert_true(md.contains("`-j, --jobs <jobs>`"))
}

///|
test "CL14: split_cmdline POSIX and PowerShell quoting plus exact unclosed column" {
  assert_eq(
    @mooncli.split_cmdline("deploy --msg 'hello world' \"a \\\"b\\\"\" c\\ d"),
    ["deploy", "--msg", "hello world", "a \"b\"", "c d"],
  )
  assert_eq(@mooncli.split_cmdline("foo\"bar baz\"'qux' \"\" ''"), [
    "foobar bazqux", "", "",
  ])
  assert_eq(@mooncli.split_cmdline("a\\nb 'a\\nb' \"a\\nb\""), [
    "anb", "a\\nb", "a\\nb",
  ])
  assert_eq(@mooncli.split_cmdline("--opt=val\\ with\\ space '' \"\""), [
    "--opt=val with space", "", "",
  ])
  assert_eq(@mooncli.split_cmdline("single 'no\\escape\\\\here' end"), [
    "single", "no\\escape\\\\here", "end",
  ])
  let bad_escape = try {
    ignore(@mooncli.split_cmdline("trailing\\"))
    (0, ' ')
  } catch {
    @mooncli.UnclosedQuote(quote~, column~) => (column, quote)
    _ => (0, ' ')
  }
  assert_eq(bad_escape, (9, '\\'))
  assert_eq(
    @mooncli.split_cmdline(
      "echo 'it''s' \"a`\"b`tc\" x` y",
      dialect=@mooncli.PowerShell,
    ),
    ["echo", "it's", "a\"b\tc", "x y"],
  )
  let bad_posix = try {
    ignore(@mooncli.split_cmdline("run --msg \"unclosed"))
    (0, ' ')
  } catch {
    @mooncli.UnclosedQuote(quote~, column~) => (column, quote)
    _ => (0, ' ')
  }
  assert_eq(bad_posix, (11, '"'))
  let bad_ps = try {
    ignore(@mooncli.split_cmdline("run 'open", dialect=@mooncli.PowerShell))
    (0, ' ')
  } catch {
    @mooncli.UnclosedQuote(quote~, column~) => (column, quote)
    _ => (0, ' ')
  }
  assert_eq(bad_ps, (5, '\''))
}

///|
test "CL15: knob_schema, provenance, and explain with sensitive/env redaction" {
  let spec = @mooncli.Spec::of("api", options=[
    @mooncli.OptSpec::of(
      "port",
      long="port",
      env="API_PORT",
      config_key="port",
      default_val="8080",
      about="Port",
    ),
    @mooncli.OptSpec::of(
      "token",
      long="token",
      env="API_TOKEN",
      sensitive=true,
      about="Secret token",
    ),
    @mooncli.OptSpec::of(
      "old",
      long="old",
      deprecated="use --port",
      about="Deprecated",
    ),
  ])
  let schema = spec.knob_schema()
  assert_true(schema.contains("port"))
  assert_true(schema.get("token").unwrap().sensitive)
  assert_eq(schema.get("old").unwrap().deprecated, Some("use --port"))
  match
    spec.parse(["--port", "9200"][:], config={ "port": "9000" }, env={
      "API_PORT": "9100",
      "API_TOKEN": "s3cr3t-xyz",
    }) {
    @mooncli.Run(r) => {
      let prov = r.provenance()
      let port_trace = prov.get("port").unwrap()
      assert_eq(port_trace.winner, @moonknob.Custom("cli"))
      assert_true(port_trace.clashed)
      assert_true(prov.get("token").unwrap().sensitive)
      let report = r.explain(redact_env=false)
      assert_true(report.contains("port = 9200 [Cli]"))
      assert_true(report.contains("Env=9100"))
      assert_true(report.contains("Config=9000"))
      assert_true(report.contains("token = [REDACTED] [Env]"))
      assert_false(report.contains("s3cr3t-xyz"))
      let redacted_env = r.explain(redact_env=true)
      assert_true(redacted_env.contains("Env=[REDACTED]"))
      assert_false(redacted_env.contains("9100"))
    }
    _ => fail("expected Run")
  }
}
