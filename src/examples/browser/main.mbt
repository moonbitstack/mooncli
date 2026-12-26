// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn jstr(value : String?) -> Json {
  match value {
    Some(v) => Json::string(v)
    None => Json::null()
  }
}

///|
fn jlayer(layer : @mooncli.Layer?) -> Json {
  match layer {
    Some(@mooncli.Preset) => Json::string("Preset")
    Some(@mooncli.Config) => Json::string("Config")
    Some(@mooncli.Env) => Json::string("Env")
    Some(@mooncli.Cli) => Json::string("Cli")
    None => Json::null()
  }
}

///|
fn demo_spec() -> @mooncli.Spec {
  @mooncli.Spec::of(
    "mooncli",
    version="0.1.0",
    about="Ship a service with layered configuration",
    flags=[
      @mooncli.FlagSpec::of(
        "verbose",
        short='v',
        long="verbose",
        about="Increase log verbosity (repeatable)",
        count=true,
        global=true,
      ),
      @mooncli.FlagSpec::of(
        "dry_run",
        long="dry-run",
        about="Preview without applying changes",
        env="MOONCLI_DRY",
        config_key="dry_run",
      ),
    ],
    options=[
      @mooncli.OptSpec::of(
        "port",
        short='p',
        long="port",
        about="Port to bind",
        env="MOONCLI_PORT",
        config_key="port",
        default_val="8080",
      ),
      @mooncli.OptSpec::of(
        "region",
        short='r',
        long="region",
        about="Deployment region",
        env="MOONCLI_REGION",
        config_key="region",
        default_val="us-east",
      ),
      @mooncli.OptSpec::of(
        "tag",
        short='t',
        long="tag",
        about="Attach a release tag",
        multiple=true,
      ),
      @mooncli.OptSpec::of(
        "token",
        long="token",
        about="API token for the control plane",
        env="MOONCLI_TOKEN",
        config_key="token",
        required=true,
      ),
    ],
    positionals=[
      @mooncli.ArgSpec::of(
        "service",
        about="Service name",
        env="MOONCLI_SERVICE",
        config_key="service",
        default_val="gateway",
        required=false,
      ),
    ],
    subcommands=[
      @mooncli.Spec::of(
        "deploy",
        about="Ship a release to an environment",
        flags=[
          @mooncli.FlagSpec::of(
            "force",
            short='f',
            long="force",
            about="Skip safety checks",
            env="MOONCLI_FORCE",
            config_key="force",
          ),
        ],
        options=[
          @mooncli.OptSpec::of(
            "replicas",
            short='n',
            long="replicas",
            about="Replica count",
            env="MOONCLI_REPLICAS",
            config_key="replicas",
            default_val="3",
          ),
          @mooncli.OptSpec::of(
            "wait",
            long="wait",
            about="Seconds to wait for readiness",
            config_key="wait",
            default_val="30",
          ),
        ],
        positionals=[
          @mooncli.ArgSpec::of(
            "target",
            about="Target environment",
            env="MOONCLI_TARGET",
            config_key="target",
            default_val="staging",
            required=false,
          ),
        ],
      ),
      @mooncli.Spec::of(
        "rollback",
        about="Return to a previous release",
        flags=[
          @mooncli.FlagSpec::of(
            "yes",
            short='y',
            long="yes",
            about="Skip confirmation",
          ),
        ],
        options=[
          @mooncli.OptSpec::of(
            "revision",
            long="revision",
            about="Revision to restore",
            default_val="1",
          ),
        ],
      ),
      @mooncli.Spec::of("status", about="Show rollout status", flags=[
        @mooncli.FlagSpec::of(
          "json",
          long="json",
          about="Emit JSON output",
          env="MOONCLI_STATUS_JSON",
        ),
      ]),
    ],
  )
}

///|
fn spec_to_json(spec : @mooncli.Spec) -> Json {
  let flags = spec.flags.map(fn(f) {
    Json::object({
      "name": Json::string(f.name),
      "short": jstr(f.short.map(fn(c) { c.to_string() })),
      "long": jstr(f.long),
      "about": Json::string(f.about),
      "env": jstr(f.env),
      "config_key": jstr(f.config_key),
      "default_val": Json::boolean(f.default_val),
      "count": Json::boolean(f.count),
      "global": Json::boolean(f.global),
    })
  })
  let options = spec.options.map(fn(o) {
    Json::object({
      "name": Json::string(o.name),
      "short": jstr(o.short.map(fn(c) { c.to_string() })),
      "long": jstr(o.long),
      "about": Json::string(o.about),
      "env": jstr(o.env),
      "config_key": jstr(o.config_key),
      "default_val": jstr(o.default_val),
      "required": Json::boolean(o.required),
      "multiple": Json::boolean(o.multiple),
      "global": Json::boolean(o.global),
    })
  })
  let positionals = spec.positionals.map(fn(a) {
    Json::object({
      "name": Json::string(a.name),
      "about": Json::string(a.about),
      "env": jstr(a.env),
      "config_key": jstr(a.config_key),
      "default_val": jstr(a.default_val),
      "required": Json::boolean(a.required),
      "multiple": Json::boolean(a.multiple),
    })
  })
  let subcommands = spec.subcommands.map(fn(s) { spec_to_json(s) })
  Json::object({
    "name": Json::string(spec.name),
    "version": jstr(spec.version),
    "about": Json::string(spec.about),
    "flags": Json::array(flags),
    "options": Json::array(options),
    "positionals": Json::array(positionals),
    "subcommands": Json::array(subcommands),
  })
}

///|
fn find_sub(spec : @mooncli.Spec, name : String) -> @mooncli.Spec? {
  for s in spec.subcommands {
    if s.name == name {
      return Some(s)
    }
  }
  None
}

///|
fn resolved_to_json(spec : @mooncli.Spec, r : @mooncli.Resolved) -> Json {
  let flags = spec.flags.map(fn(f) {
    Json::object({
      "name": Json::string(f.name),
      "value": Json::boolean(r.flag(f.name)),
      "count": Json::number(r.count(f.name).to_double()),
      "layer": jlayer(r.layer_of(f.name)),
    })
  })
  let options = spec.options.map(fn(o) {
    let values = r.get_strings(o.name).map(fn(v) { Json::string(v) })
    Json::object({
      "name": Json::string(o.name),
      "values": Json::array(values),
      "present": Json::boolean(r.get_string(o.name) is Some(_)),
      "layer": jlayer(r.layer_of(o.name)),
    })
  })
  let positionals = spec.positionals.map(fn(a) {
    let values = r.get_strings(a.name).map(fn(v) { Json::string(v) })
    Json::object({
      "name": Json::string(a.name),
      "values": Json::array(values),
      "present": Json::boolean(r.get_string(a.name) is Some(_)),
      "layer": jlayer(r.layer_of(a.name)),
    })
  })
  let sub_json = match r.subcommand() {
    Some((name, sub_r)) =>
      match find_sub(spec, name) {
        Some(sub_spec) =>
          Json::object({
            "name": Json::string(name),
            "resolved": resolved_to_json(sub_spec, sub_r),
          })
        None => Json::null()
      }
    None => Json::null()
  }
  Json::object({
    "flags": Json::array(flags),
    "options": Json::array(options),
    "positionals": Json::array(positionals),
    "subcommand": sub_json,
  })
}

///|
fn parse_kv(text : String) -> Map[String, String] {
  let map : Map[String, String] = Map([])
  for raw in text.split("\n") {
    let line = raw.to_owned().trim()
    if line == "" || line.contains("#") {
      continue
    }
    match line.split_once("=") {
      Some((key, value)) => {
        let k = key.trim().to_owned()
        let v = value.trim().to_owned()
        if k != "" {
          map.set(k, v)
        }
      }
      None => ()
    }
  }
  map
}

///|
fn split_argv(line : String) -> Array[String] {
  let out : Array[String] = []
  let mut sb = StringBuilder()
  let mut quote : Char? = None
  let mut in_token = false
  for ch in line {
    match quote {
      Some(q) => if ch == q { quote = None } else { sb.write_char(ch) }
      None =>
        if ch == '\'' || ch == '"' {
          quote = Some(ch)
          in_token = true
        } else if ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' {
          if in_token {
            out.push(sb.to_string())
            sb = StringBuilder()
            in_token = false
          }
        } else {
          sb.write_char(ch)
          in_token = true
        }
    }
  }
  if in_token {
    out.push(sb.to_string())
  }
  out
}

///|
fn error_json(
  code : String,
  message : String,
  hint : String,
  extra : Map[String, Json],
) -> Json {
  let payload : Map[String, Json] = {
    "code": Json::string(code),
    "message": Json::string(message),
    "hint": Json::string(hint),
  }
  for entry in extra {
    payload.set(entry.0, entry.1)
  }
  Json::object({ "kind": Json::string("error"), "error": Json::object(payload) })
}

///|
fn validate_typed(r : @mooncli.Resolved) -> Unit raise @mooncli.Refused {
  let _ = r.get_int("port")
  match r.subcommand() {
    Some(("deploy", sub_r)) => {
      let _ = sub_r.get_int("replicas")
      let _ = sub_r.get_int("wait")
    }
    Some(("rollback", sub_r)) => {
      let _ = sub_r.get_int("revision")
    }
    _ => ()
  }
}

///|
fn outcome_to_json(
  spec : @mooncli.Spec,
  argv : Array[String],
  env : Map[String, String],
  config : Map[String, String],
) -> Json {
  let argv_view : ArrayView[String] = argv[:]
  try {
    match spec.parse(argv_view, env~, config~) {
      @mooncli.Run(r) => {
        validate_typed(r)
        Json::object({
          "kind": Json::string("run"),
          "argv": Json::array(argv.map(fn(a) { Json::string(a) })),
          "resolved": resolved_to_json(spec, r),
        })
      }
      @mooncli.Help(text) =>
        Json::object({
          "kind": Json::string("help"),
          "argv": Json::array(argv.map(fn(a) { Json::string(a) })),
          "help": Json::string(text),
        })
      @mooncli.Version(text) =>
        Json::object({
          "kind": Json::string("version"),
          "argv": Json::array(argv.map(fn(a) { Json::string(a) })),
          "version": Json::string(text),
        })
      @mooncli.Complete(cands) =>
        Json::object({
          "kind": Json::string("complete"),
          "argv": Json::array(argv.map(fn(a) { Json::string(a) })),
          "candidates": Json::array(
            cands.map(fn(c) {
              Json::object({
                "value": Json::string(c.value),
                "description": Json::string(c.description),
              })
            }),
          ),
        })
    }
  } catch {
    @mooncli.ParseFailed(msg) =>
      error_json(
        "ParseFailed",
        msg,
        "Check the form of each flag and option against the help text.",
        {},
      )
    @mooncli.InvalidValue(key~, expected~, got~) =>
      error_json(
        "InvalidValue",
        "InvalidValue(key=\"\{key}\", expected=\"\{expected}\", got=\"\{got}\")",
        "Provide a value of type \{expected} for \{key} on the command line, in the environment, or in the config file.",
        {
          "key": Json::string(key),
          "expected": Json::string(expected),
          "got": Json::string(got),
        },
      )
    @mooncli.MissingRequired(name) =>
      error_json(
        "MissingRequired",
        "MissingRequired(\"\{name}\")",
        "Provide a value for \{name} on the command line, in the environment, or in the config file.",
        { "key": Json::string(name) },
      )
    @mooncli.GroupConflict(group~, members~) =>
      error_json(
        "GroupConflict",
        "GroupConflict(group=\"\{group}\", members=[\{members.join(", ")}])",
        "Pass at most one conflicting option from this group.",
        { "group": Json::string(group) },
      )
    @mooncli.MissingGroup(group~, candidates~) =>
      error_json(
        "MissingGroup",
        "MissingGroup(group=\"\{group}\", candidates=[\{candidates.join(", ")}])",
        "Provide at least one required member from this group.",
        { "group": Json::string(group) },
      )
    @mooncli.UnclosedQuote(quote~, column~) =>
      error_json(
        "UnclosedQuote",
        "UnclosedQuote(quote='\{quote}', column=\{column})",
        "Close the quote starting at column \{column}.",
        { "column": Json::number(column.to_double()) },
      )
  }
}

///|
/// The demo command specification as JSON, read straight from `Spec` fields.
#export_name("cli_spec")
pub fn cli_spec(_unused : String) -> String {
  let json = Json::object({ "spec": spec_to_json(demo_spec()) })
  json.stringify()
}

///|
/// Parse a command line plus `KEY=VALUE` environment and config blocks.
#export_name("cli_parse")
pub fn cli_parse(
  line : String,
  env_text : String,
  config_text : String,
) -> String {
  let spec = demo_spec()
  let argv = @mooncli.split_cmdline(line[:]) catch {
    @mooncli.UnclosedQuote(quote~, column~) =>
      return error_json(
        "UnclosedQuote",
        "UnclosedQuote(quote='\{quote}', column=\{column})",
        "Close the quote starting at column \{column}.",
        { "column": Json::number(column.to_double()) },
      ).stringify()
    _ => split_argv(line)
  }
  let env = parse_kv(env_text)
  let config = parse_kv(config_text)
  outcome_to_json(spec, argv, env, config).stringify()
}

///|
/// Deterministic completion scripts for all four shells, generated by `complete`.
#export_name("cli_completions")
pub fn cli_completions(_unused : String) -> String {
  let spec = demo_spec()
  let scripts : Map[String, Json] = {
    "bash": Json::string(@mooncli.complete(spec, @mooncli.Bash)),
    "zsh": Json::string(@mooncli.complete(spec, @mooncli.Zsh)),
    "fish": Json::string(@mooncli.complete(spec, @mooncli.Fish)),
    "pwsh": Json::string(@mooncli.complete(spec, @mooncli.Pwsh)),
  }
  Json::object(scripts).stringify()
}
