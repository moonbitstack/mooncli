// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "CL01: aliases, hidden items, and deprecated metadata" {
  let spec = @mooncli.Spec::of(
    "ctl",
    version="1.0.0",
    about="Control plane",
    flags=[
      @mooncli.FlagSpec::of(
        "verbose",
        short='v',
        long="verbose",
        aliases=["verb", "loud"],
        about="Verbose output",
      ),
      @mooncli.FlagSpec::of(
        "secret_dbg",
        long="secret-dbg",
        hidden=true,
        about="Internal debug",
      ),
      @mooncli.FlagSpec::of(
        "legacy",
        long="legacy",
        deprecated="use --v2 instead",
        about="Old flag",
      ),
    ],
    options=[
      @mooncli.OptSpec::of(
        "output",
        short='o',
        long="output",
        aliases=["out"],
        about="Output path",
      ),
    ],
    subcommands=[
      @mooncli.Spec::of("build", aliases=["b", "bld"], about="Compile target", flags=[
        @mooncli.FlagSpec::of("release", long="release", about="Release"),
      ]),
      @mooncli.Spec::of("internal", hidden=true, about="Hidden subcommand"),
    ],
  )
  match spec.parse(["--verb", "--out", "dist", "bld", "--release"][:]) {
    @mooncli.Run(r) => {
      assert_true(r.flag("verbose"))
      assert_eq(r.get_string("output"), Some("dist"))
      match r.subcommand() {
        Some(("build", sr)) => assert_true(sr.flag("release"))
        _ => fail("expected canonical subcommand name build")
      }
    }
    _ => fail("expected Run")
  }
  // Hidden flag still parses if passed explicitly, but stays hidden from help & completions.
  match spec.parse(["--secret-dbg", "internal"][:]) {
    @mooncli.Run(r) => {
      assert_true(r.flag("secret_dbg"))
      assert_true(r.subcommand() is Some(("internal", _)))
    }
    _ => fail("expected Run")
  }
  let help = spec.help()
  assert_false(help.contains("--secret-dbg"))
  assert_false(help.contains("internal"))
  assert_true(help.contains("[deprecated: use --v2 instead]"))
  assert_true(help.contains("[aliases: b, bld]"))
  let bash = @mooncli.complete(spec, @mooncli.Bash)
  assert_false(bash.contains("secret-dbg"))
  assert_false(bash.contains("internal"))
}

///|
test "CL02: POSIX clustering, --opt=val, -- tail, persistent globals, and moonknob Wins/OnClash" {
  let spec = @mooncli.Spec::of(
    "pkg",
    flags=[
      @mooncli.FlagSpec::of("a", short='a', long="alpha"),
      @mooncli.FlagSpec::of("b", short='b', long="beta"),
      @mooncli.FlagSpec::of(
        "v",
        short='v',
        long="verbose",
        count=true,
        global=true,
      ),
    ],
    options=[
      @mooncli.OptSpec::of(
        "file",
        short='f',
        long="file",
        env="PKG_FILE",
        config_key="file",
        default_val="default.txt",
        global=true,
      ),
    ],
    positionals=[@mooncli.ArgSpec::of("args", required=false, multiple=true)],
    subcommands=[
      @mooncli.Spec::of("run", about="Execute", positionals=[
        @mooncli.ArgSpec::of("rest", required=false, multiple=true),
      ]),
    ],
  )
  // POSIX short clustering `-vvf out` and `-ab`
  match
    spec.parse(["-ab", "-vvf", "out.bin", "--", "-a", "--file", "--help"][:]) {
    @mooncli.Run(r) => {
      assert_true(r.flag("a"))
      assert_true(r.flag("b"))
      assert_eq(r.count("v"), 2)
      assert_eq(r.get_string("file"), Some("out.bin"))
      assert_eq(r.get_strings("args"), ["-a", "--file", "--help"][:])
    }
    _ => fail("expected Run")
  }
  // Global persistent flags work after subcommand too
  match spec.parse(["run", "-vv", "--file=sub.txt", "--", "-x"][:]) {
    @mooncli.Run(r) => {
      assert_eq(r.count("v"), 2)
      assert_eq(r.get_string("file"), Some("sub.txt"))
      match r.subcommand() {
        Some(("run", sr)) => {
          assert_eq(sr.count("v"), 2)
          assert_eq(sr.get_string("file"), Some("sub.txt"))
          assert_eq(sr.get_strings("rest"), ["-x"][:])
        }
        _ => fail("expected run subcommand")
      }
    }
    _ => fail("expected Run")
  }
  // @moonknob.Wins::Base reverses explicit-layer precedence (Config wins over Env)
  match
    spec.parse(
      [][:],
      config={ "file": "cfg.txt" },
      env={ "PKG_FILE": "env.txt" },
      wins=@moonknob.Base,
    ) {
    @mooncli.Run(r) => {
      assert_eq(r.get_string("file"), Some("cfg.txt"))
      assert_eq(r.layer_of("file"), Some(@mooncli.Config))
    }
    _ => fail("expected Run")
  }
  // @moonknob.OnClash::Warn captures clash description
  let warnings : Array[String] = []
  match
    spec.parse(
      ["--file=cli.txt"][:],
      env={ "PKG_FILE": "env.txt" },
      clash=@moonknob.Warn(fn(msg) { warnings.push(msg) }),
    ) {
    @mooncli.Run(r) => {
      assert_eq(r.get_string("file"), Some("cli.txt"))
      assert_true(warnings.length() == 1 && warnings[0].contains("file"))
    }
    _ => fail("expected Run")
  }
  // @moonknob.OnClash::Handle arbitrates custom winner
  match
    spec.parse(
      ["--file=cli.txt"][:],
      env={ "PKG_FILE": "env.txt" },
      clash=@moonknob.Handle(fn(c) { c.base }),
    ) {
    @mooncli.Run(r) => assert_eq(r.get_string("file"), Some("env.txt"))
    _ => fail("expected Run")
  }
}

///|
test "panic CL02: OnClash::Panic aborts when explicit layers disagree" {
  let spec = @mooncli.Spec::of("p", options=[
    @mooncli.OptSpec::of("port", long="port", env="P_PORT"),
  ])
  ignore(
    spec.parse(
      ["--port", "9000"][:],
      env={ "P_PORT": "8000" },
      clash=@moonknob.Panic,
    ),
  ) catch {
    _ => ()
  }
}

///|
test "CL07: ArgGroup mutex, required group, conflicts_with, requires, and requires_if" {
  let spec = @mooncli.Spec::of(
    "export",
    flags=[
      @mooncli.FlagSpec::of("json", long="json"),
      @mooncli.FlagSpec::of("yaml", long="yaml"),
      @mooncli.FlagSpec::of("tls", long="tls", requires=["cert"]),
      @mooncli.FlagSpec::of("quiet", long="quiet", conflicts_with=["debug"]),
      @mooncli.FlagSpec::of("debug", long="debug"),
    ],
    options=[
      @mooncli.OptSpec::of("cert", long="cert"),
      @mooncli.OptSpec::of("auth", long="auth", requires_if=[("mtls", "cert")]),
    ],
    groups=[
      @mooncli.ArgGroup::of(
        "format",
        ["json", "yaml"],
        required=true,
        multiple=false,
      ),
    ],
  )
  // Valid single choice
  assert_true(spec.parse(["--json"][:]) is @mooncli.Run(_))
  // Missing required group
  let missing_ok = try {
    ignore(spec.parse([][:]))
    false
  } catch {
    @mooncli.MissingGroup(group="format", candidates~) =>
      candidates == ["json", "yaml"]
    _ => false
  }
  assert_true(missing_ok)
  // Mutually exclusive conflict names both members
  let conflict_ok = try {
    ignore(spec.parse(["--json", "--yaml"][:]))
    false
  } catch {
    @mooncli.GroupConflict(group="format", members~) =>
      members == ["json", "yaml"]
    _ => false
  }
  assert_true(conflict_ok)
  // Item-level conflicts_with
  let item_conf = try {
    ignore(spec.parse(["--json", "--quiet", "--debug"][:]))
    false
  } catch {
    @mooncli.GroupConflict(members~, ..) =>
      members.contains("quiet") && members.contains("debug")
    _ => false
  }
  assert_true(item_conf)
  // Item-level requires
  let item_req = try {
    ignore(spec.parse(["--json", "--tls"][:]))
    false
  } catch {
    @mooncli.MissingGroup(group="tls", candidates=["cert"]) => true
    _ => false
  }
  assert_true(item_req)
  assert_true(
    spec.parse(["--json", "--tls", "--cert", "c.pem"][:]) is @mooncli.Run(_),
  )
  // Conditional requires_if
  assert_true(spec.parse(["--json", "--auth", "basic"][:]) is @mooncli.Run(_))
  let req_if_fail = try {
    ignore(spec.parse(["--json", "--auth", "mtls"][:]))
    false
  } catch {
    @mooncli.MissingGroup(group="auth=mtls", candidates=["cert"]) => true
    _ => false
  }
  assert_true(req_if_fail)
}

///|
test "CL09: Damerau-Levenshtein distance and fuzzy spelling suggestions" {
  // True Damerau-Levenshtein metric checks (including adjacent transposition & triangle inequality)
  assert_eq(@mooncli.edit_distance("--verbsoe", "--verbose"), 1)
  assert_eq(@mooncli.edit_distance("--verbose", "--verbsoe"), 1)
  assert_eq(@mooncli.edit_distance("biuld", "build"), 1)
  assert_eq(@mooncli.edit_distance("ca", "abc"), 2)
  assert_true(
    @mooncli.edit_distance("ca", "abc") <=
    @mooncli.edit_distance("ca", "ac") + @mooncli.edit_distance("ac", "abc"),
  )
  // Distance <= 2 matches; distance > 2 returns None (zero false suggestions)
  assert_eq(
    @mooncli.suggest("--verbsoe", ["--verbose", "--quiet"][:]),
    Some("--verbose"),
  )
  assert_eq(@mooncli.suggest("--zzzzzzzzz", ["--verbose", "--quiet"][:]), None)
  assert_true(
    @mooncli.format_suggestion(
      "--verbsoe",
      Some("--verbose"),
      example="app --verbose",
    ).contains("did you mean '--verbose'?"),
  )
  let spec = @mooncli.Spec::of(
    "app",
    flags=[@mooncli.FlagSpec::of("verbose", long="verbose")],
    options=[
      @mooncli.OptSpec::of("mode", long="mode", possible_values=[
        "fast", "strict",
      ]),
    ],
    subcommands=[@mooncli.Spec::of("build", about="Build project")],
  )
  // Unknown flag typo triggers suggestion
  let flag_hint = try {
    ignore(spec.parse(["--verbsoe"][:]))
    ""
  } catch {
    @mooncli.ParseFailed(msg) => msg
    _ => ""
  }
  assert_true(flag_hint.contains("did you mean '--verbose'?"))
  // Unrelated flag has zero suggestion
  let no_hint = try {
    ignore(spec.parse(["--completely-unknown-xyz"][:]))
    ""
  } catch {
    @mooncli.ParseFailed(msg) => msg
    _ => ""
  }
  assert_false(no_hint.contains("did you mean"))
  // Subcommand typo triggers suggestion
  let sub_hint = try {
    ignore(spec.parse(["biuld"][:]))
    ""
  } catch {
    @mooncli.ParseFailed(msg) => msg
    _ => ""
  }
  assert_true(sub_hint.contains("did you mean 'build'?"))
  // Enum choice typo triggers suggestion
  let choice_hint = try {
    ignore(spec.parse(["--mode", "fsat"][:]))
    ""
  } catch {
    @mooncli.InvalidValue(expected~, ..) => expected
    _ => ""
  }
  assert_true(choice_hint.contains("did you mean 'fast'?"))
}

///|
test "CL12: negatable flags, delimiter multi-values, and Sans-I/O ResponseReader" {
  let spec = @mooncli.Spec::of(
    "cc",
    flags=[
      @mooncli.FlagSpec::of(
        "color",
        long="color",
        env="CC_COLOR",
        negatable=true,
      ),
      @mooncli.FlagSpec::of("strict", long="strict", negatable=false),
    ],
    options=[
      @mooncli.OptSpec::of(
        "tag",
        short='t',
        long="tag",
        delimiter=',',
        env="CC_TAGS",
      ),
    ],
    positionals=[@mooncli.ArgSpec::of("files", required=false, multiple=true)],
  )
  // --no-color flips Env true -> false at Cli layer
  match spec.parse(["--no-color"][:], env={ "CC_COLOR": "true" }) {
    @mooncli.Run(r) => {
      assert_false(r.flag("color"))
      assert_eq(r.layer_of("color"), Some(@mooncli.Cli))
    }
    _ => fail("expected Run")
  }
  // negatable=false rejects --no-strict
  let neg_refused = try {
    ignore(spec.parse(["--no-strict"][:]))
    false
  } catch {
    @mooncli.ParseFailed(_) => true
    _ => false
  }
  assert_true(neg_refused)
  // Delimiter splitting on CLI and Env
  match spec.parse(["--tag", "a,b,c"][:]) {
    @mooncli.Run(r) => assert_eq(r.get_strings("tag"), ["a", "b", "c"][:])
    _ => fail("expected Run")
  }
  match spec.parse([][:], env={ "CC_TAGS": "x,y" }) {
    @mooncli.Run(r) => assert_eq(r.get_strings("tag"), ["x", "y"][:])
    _ => fail("expected Run")
  }
  // ResponseReader expands @args.rsp (nested + comments + quotes) and respects `--`
  let reader = @mooncli.MapResponseReader::of({
    "args.rsp": "# comment line\n--color\n@more.rsp\n\"hello world.c\"",
    "more.rsp": "-t alpha,beta",
    "loop.rsp": "@loop.rsp",
  })
  match
    spec.parse(["@args.rsp", "--", "@not-expanded"][:], response_reader=reader) {
    @mooncli.Run(r) => {
      assert_true(r.flag("color"))
      assert_eq(r.get_strings("tag"), ["alpha", "beta"][:])
      assert_eq(r.get_strings("files"), ["hello world.c", "@not-expanded"][:])
    }
    _ => fail("expected Run")
  }
  // Missing or cyclic response file refuses cleanly
  let cycle_refused = try {
    ignore(spec.parse(["@loop.rsp"][:], response_reader=reader))
    false
  } catch {
    @mooncli.ParseFailed(msg) => msg.contains("recursion")
    _ => false
  }
  assert_true(cycle_refused)
}
