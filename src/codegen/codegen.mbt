// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Generator translating `#cli.cmd`, `#cli.flag`, `#cli.opt`, and `#cli.arg`
/// struct annotations into strongly typed `@mooncli.Spec` builders and `Resolved` decoders.
pub(all) struct CliGenerator {}

///|
/// Construct a generator for `#cli.cmd`, `#cli.flag`, `#cli.opt`, and `#cli.arg`.
pub fn CliGenerator::new() -> CliGenerator {
  CliGenerator::{ }
}

///|
/// Report the generator name used by `moonast` dispatch.
pub impl @gen.Generator for CliGenerator with fn name(_) {
  "mooncli"
}

///|
fn opt_str_expr(opt : String?) -> @quote.Code {
  match opt {
    Some(s) =>
      @quote.expr("Some($val)").set("val", @quote.string(s)).render() catch {
        _ => abort("unreachable quote expr")
      }
    None =>
      @quote.expr("None").render() catch {
        _ => abort("unreachable None expr")
      }
  }
}

///|
fn opt_char_expr(opt : String?) -> @quote.Code raise {
  match opt {
    Some(s) => {
      if s.length() != 1 {
        fail("short flag must be a single character, got \{s}")
      }
      let ch = s[0].to_int().unsafe_to_char()
      @quote.expr("Some('\{ch}')").render()
    }
    None => @quote.expr("None").render()
  }
}

///|
fn render_field_decoder(
  field : @gen.Field,
  key : String,
  default_bool : Bool,
) -> @quote.Code raise {
  let ty = field.ty.trim().to_owned()
  let expr = if ty == "Bool" {
    @quote.expr("$r.get_bool($k).unwrap_or($def)")
    .set("r", @quote.ident("r"))
    .set("k", @quote.string(key))
    .set("def", @quote.bool(default_bool))
    .render()
  } else if ty == "Int" {
    let tmpl =
      #|match $r.get_int($k) {
      #|  Some(v) => v
      #|  None => raise @mooncli.MissingRequired($k)
      #|}
    @quote.expr(tmpl)
    .set("r", @quote.ident("r"))
    .set("k", @quote.string(key))
    .render()
  } else if ty == "Int?" {
    @quote.expr("$r.get_int($k)")
    .set("r", @quote.ident("r"))
    .set("k", @quote.string(key))
    .render()
  } else if ty == "Int64" {
    let tmpl =
      #|match $r.get_int64($k) {
      #|  Some(v) => v
      #|  None => raise @mooncli.MissingRequired($k)
      #|}
    @quote.expr(tmpl)
    .set("r", @quote.ident("r"))
    .set("k", @quote.string(key))
    .render()
  } else if ty == "Int64?" {
    @quote.expr("$r.get_int64($k)")
    .set("r", @quote.ident("r"))
    .set("k", @quote.string(key))
    .render()
  } else if ty == "Double" {
    let tmpl =
      #|match $r.get_double($k) {
      #|  Some(v) => v
      #|  None => raise @mooncli.MissingRequired($k)
      #|}
    @quote.expr(tmpl)
    .set("r", @quote.ident("r"))
    .set("k", @quote.string(key))
    .render()
  } else if ty == "Double?" {
    @quote.expr("$r.get_double($k)")
    .set("r", @quote.ident("r"))
    .set("k", @quote.string(key))
    .render()
  } else if ty == "String" {
    @quote.expr("$r.require_string($k)")
    .set("r", @quote.ident("r"))
    .set("k", @quote.string(key))
    .render()
  } else if ty == "String?" {
    @quote.expr("$r.get_string($k)")
    .set("r", @quote.ident("r"))
    .set("k", @quote.string(key))
    .render()
  } else if ty == "Array[String]" {
    @quote.expr("$r.get_strings($k).to_owned()")
    .set("r", @quote.ident("r"))
    .set("k", @quote.string(key))
    .render()
  } else {
    fail("unsupported CLI field type on \{field.name}: \{ty}")
  }
  @quote.fields("$label: $val")
  .set("label", @quote.ident(field.name))
  .set("val", expr)
  .render()
}

///|
/// Translate annotated structs into `cli_spec()` and `from_resolved()` definitions.
pub impl @gen.Generator for CliGenerator with fn generate(_, decls) {
  let cmd_schema = @attr.Spec::new("cli.cmd")
    .optional("name", Str)
    .optional("about", Str)
    .optional("version", Str)
  let flag_schema = @attr.Spec::new("cli.flag")
    .optional("short", Str)
    .optional("long", Str)
    .optional("about", Str)
    .optional("env", Str)
    .optional("config", Str)
    .optional("count", Bool)
    .optional("global", Bool)
  let opt_schema = @attr.Spec::new("cli.opt")
    .optional("short", Str)
    .optional("long", Str)
    .optional("about", Str)
    .optional("env", Str)
    .optional("config", Str)
    .optional("default", Str)
    .optional("required", Bool)
    .optional("multiple", Bool)
    .optional("global", Bool)
  let arg_schema = @attr.Spec::new("cli.arg")
    .optional("about", Str)
    .optional("env", Str)
    .optional("config", Str)
    .optional("default", Str)
    .optional("required", Bool)
    .optional("multiple", Bool)
  let subcmd_schema = @attr.Spec::new("cli.subcmd")
    .optional("name", Str)
    .optional("about", Str)
    .optional("args", Type)

  let out : Array[@quote.Code] = []
  for decl in decls {
    if decl is Enum(name~, cases~, attrs~, file~, ..) {
      let bad = @attr.malformed(attrs, "cli")
      if bad.length() > 0 {
        fail("malformed #cli annotation in \{file}: \{bad[0].raw}")
      }
      guard @attr.find(attrs, "cli.cmd") is Some(cmd_attr) else { continue }
      let cmd_args = cmd_schema.bind(cmd_attr, file~)
      let cmd_name = match cmd_args.str("name") {
        Some(s) => s
        None => name.to_lower()
      }
      let about_str = cmd_args.str("about").unwrap_or("")
      let version_code = opt_str_expr(cmd_args.str("version"))
      let sub_exprs : Array[@quote.Code] = []
      let arm_codes : Array[@quote.Code] = []
      for c in cases {
        let mut sub_name = c.name.to_lower()
        let mut sub_about = ""
        let mut payload_ty : String? = None
        match @attr.find(c.attrs, "cli.subcmd") {
          Some(sa) => {
            let sargs = subcmd_schema.bind(sa, file~)
            if sargs.str("name") is Some(sn) {
              sub_name = sn
            }
            sub_about = sargs.str("about").unwrap_or("")
            payload_ty = sargs.str("args")
          }
          None => ()
        }
        match c.payload {
          Empty => {
            let sub_spec = @quote.expr(
                "@mooncli.Spec::of($sname, about=$sabout)",
              )
              .set("sname", @quote.string(sub_name))
              .set("sabout", @quote.string(sub_about))
              .render()
            sub_exprs.push(sub_spec)
            let arm = @quote.cases("Some(($sname, _)) => $V")
              .set("sname", @quote.string(sub_name))
              .set("V", @quote.ident(c.name))
              .render()
            arm_codes.push(arm)
          }
          Tuple(arity=1) => {
            let ty_name = payload_ty.unwrap_or(c.name + "Args")
            let sub_spec = @quote.expr("$Sub::cli_spec()")
              .set("Sub", @quote.ident(ty_name))
              .render()
            sub_exprs.push(sub_spec)
            let arm = @quote.cases(
                "Some(($sname, sub_r)) => $V($Sub::from_resolved(sub_r))",
              )
              .set("sname", @quote.string(sub_name))
              .set("V", @quote.ident(c.name))
              .set("Sub", @quote.ident(ty_name))
              .render()
            arm_codes.push(arm)
          }
          Record(fields=[single]) => {
            let ty_name = payload_ty.unwrap_or(single.ty.trim().to_owned())
            let sub_spec = @quote.expr("$Sub::cli_spec()")
              .set("Sub", @quote.ident(ty_name))
              .render()
            sub_exprs.push(sub_spec)
            let arm = @quote.cases(
                "Some(($sname, sub_r)) => $V($fname=$Sub::from_resolved(sub_r))",
              )
              .set("sname", @quote.string(sub_name))
              .set("V", @quote.ident(c.name))
              .set("fname", @quote.ident(single.name))
              .set("Sub", @quote.ident(ty_name))
              .render()
            arm_codes.push(arm)
          }
          _ => fail("unsupported #cli.subcmd variant payload on \{c.name}")
        }
      }
      arm_codes.push(
        @quote.cases("_ => raise @mooncli.MissingRequired(\"subcommand\")").render(),
      )
      let enum_tmpl =
        #|///|
        #|/// Declarative subcommand CLI specification generated from `#cli.cmd` and `#cli.subcmd`.
        #|pub fn $T::cli_spec() -> @mooncli.Spec {
        #|  @mooncli.Spec::of(
        #|    $cname,
        #|    version?=$cver,
        #|    about=$cabout,
        #|    subcommands=[$subs*],
        #|  )
        #|}
        #|
        #|///|
        #|/// Dispatch a resolved subcommand into its strongly typed enum variant.
        #|pub fn $T::from_resolved(r : @mooncli.Resolved) -> $T raise @mooncli.Refused {
        #|  match r.subcommand() {
        #|    $arms* => ()
        #|  }
        #|}
      let enum_code = @quote.items(enum_tmpl)
        .set("T", @quote.ident(name))
        .set("cname", @quote.string(cmd_name))
        .set("cver", version_code)
        .set("cabout", @quote.string(about_str))
        .splice("subs", sub_exprs)
        .splice("arms", arm_codes)
        .render()
      out.push(enum_code)
      continue
    }
    guard decl is Struct(name~, fields~, attrs~, file~, ..) else { continue }
    let bad = @attr.malformed(attrs, "cli")
    if bad.length() > 0 {
      fail("malformed #cli annotation in \{file}: \{bad[0].raw}")
    }
    guard @attr.find(attrs, "cli.cmd") is Some(cmd_attr) else { continue }
    let cmd_args = cmd_schema.bind(cmd_attr, file~)
    let cmd_name = match cmd_args.str("name") {
      Some(s) => s
      None => name.to_lower()
    }
    let about_str = cmd_args.str("about").unwrap_or("")
    let version_code = opt_str_expr(cmd_args.str("version"))

    let flag_exprs : Array[@quote.Code] = []
    let opt_exprs : Array[@quote.Code] = []
    let arg_exprs : Array[@quote.Code] = []
    let record_fields : Array[@quote.Code] = []

    for f in fields {
      let mut handled = false
      match @attr.find(f.attrs, "cli.flag") {
        Some(a) => {
          handled = true
          let args = flag_schema.bind(a, file~)
          let long_str = match args.str("long") {
            Some(l) => Some(l)
            None => Some(f.name)
          }
          let flag_expr = @quote.expr(
              "@mooncli.FlagSpec::of($fname, short?=$short, long?=$long, about=$about, env?=$env, config_key?=$cfg, count=$cnt, global=$glob)",
            )
            .set("fname", @quote.string(f.name))
            .set("short", opt_char_expr(args.str("short")))
            .set("long", opt_str_expr(long_str))
            .set("about", @quote.string(args.str("about").unwrap_or("")))
            .set("env", opt_str_expr(args.str("env")))
            .set("cfg", opt_str_expr(args.str("config")))
            .set("cnt", @quote.bool(args.bool("count").unwrap_or(false)))
            .set("glob", @quote.bool(args.bool("global").unwrap_or(false)))
            .render()
          flag_exprs.push(flag_expr)
          record_fields.push(render_field_decoder(f, f.name, false))
        }
        None => ()
      }
      match @attr.find(f.attrs, "cli.opt") {
        Some(a) => {
          handled = true
          let args = opt_schema.bind(a, file~)
          let long_str = match args.str("long") {
            Some(l) => Some(l)
            None => Some(f.name)
          }
          let opt_expr = @quote.expr(
              "@mooncli.OptSpec::of($oname, short?=$short, long?=$long, about=$about, env?=$env, config_key?=$cfg, default_val?=$def, required=$req, multiple=$mult, global=$glob)",
            )
            .set("oname", @quote.string(f.name))
            .set("short", opt_char_expr(args.str("short")))
            .set("long", opt_str_expr(long_str))
            .set("about", @quote.string(args.str("about").unwrap_or("")))
            .set("env", opt_str_expr(args.str("env")))
            .set("cfg", opt_str_expr(args.str("config")))
            .set("def", opt_str_expr(args.str("default")))
            .set("req", @quote.bool(args.bool("required").unwrap_or(false)))
            .set("mult", @quote.bool(args.bool("multiple").unwrap_or(false)))
            .set("glob", @quote.bool(args.bool("global").unwrap_or(false)))
            .render()
          opt_exprs.push(opt_expr)
          record_fields.push(render_field_decoder(f, f.name, false))
        }
        None => ()
      }
      match @attr.find(f.attrs, "cli.arg") {
        Some(a) => {
          handled = true
          let args = arg_schema.bind(a, file~)
          let arg_expr = @quote.expr(
              "@mooncli.ArgSpec::of($aname, about=$about, env?=$env, config_key?=$cfg, default_val?=$def, required=$req, multiple=$mult)",
            )
            .set("aname", @quote.string(f.name))
            .set("about", @quote.string(args.str("about").unwrap_or("")))
            .set("env", opt_str_expr(args.str("env")))
            .set("cfg", opt_str_expr(args.str("config")))
            .set("def", opt_str_expr(args.str("default")))
            .set("req", @quote.bool(args.bool("required").unwrap_or(true)))
            .set("mult", @quote.bool(args.bool("multiple").unwrap_or(false)))
            .render()
          arg_exprs.push(arg_expr)
          record_fields.push(render_field_decoder(f, f.name, false))
        }
        None => ()
      }
      if !handled {
        // Unannotated option field defaults to a long option with its field name.
        let opt_expr = @quote.expr("@mooncli.OptSpec::of($oname, long?=$long)")
          .set("oname", @quote.string(f.name))
          .set("long", opt_str_expr(Some(f.name)))
          .render()
        opt_exprs.push(opt_expr)
        record_fields.push(render_field_decoder(f, f.name, false))
      }
    }

    let tmpl =
      #|///|
      #|/// Declarative CLI specification generated from `#cli` attributes.
      #|pub fn $T::cli_spec() -> @mooncli.Spec {
      #|  @mooncli.Spec::of(
      #|    $cname,
      #|    version?=$cver,
      #|    about=$cabout,
      #|    flags=[$flags*],
      #|    options=[$opts*],
      #|    positionals=[$args*],
      #|  )
      #|}
      #|
      #|///|
      #|/// Materialize struct from resolved CLI, Env, Config, and Preset layers.
      #|pub fn $T::from_resolved(r : @mooncli.Resolved) -> $T raise @mooncli.Refused {
      #|  $T::{ $rec* }
      #|}
    let spec_fn = @quote.items(tmpl)
      .set("T", @quote.ident(name))
      .set("cname", @quote.string(cmd_name))
      .set("cver", version_code)
      .set("cabout", @quote.string(about_str))
      .splice("flags", flag_exprs)
      .splice("opts", opt_exprs)
      .splice("args", arg_exprs)
      .splice("rec", record_fields)
      .render()
    out.push(spec_fn)
  }
  @quote.join(out)
}
