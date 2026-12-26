// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Generator translating `#cli.cmd`, `#cli.flag`, `#cli.opt`, and `#cli.arg`
/// struct annotations into strongly typed `@mooncli.Spec` builders and `Resolved` decoders.
///
/// Also supports `#cli.sub` / `#cli.subcmd` enum dispatch, `#cli.flatten` nested config
/// structs with compile-time duplicate flag detection, `#cli.group`, and `#cli.opt(parser=...)`.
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
fn require_match_expr(method_name : String, key : String) -> @quote.Code raise {
  let tmpl =
    #|match $r.$m($k) {
    #|  Some(v) => v
    #|  None => raise @mooncli.MissingRequired($k)
    #|}
  @quote.expr(tmpl)
  .set("r", @quote.ident("r"))
  .set("m", @quote.ident(method_name))
  .set("k", @quote.string(key))
  .render()
}

///|
fn opt_get_expr(method_name : String, key : String) -> @quote.Code raise {
  @quote.expr("$r.$m($k)")
  .set("r", @quote.ident("r"))
  .set("m", @quote.ident(method_name))
  .set("k", @quote.string(key))
  .render()
}

///|
fn render_field_decoder(
  field : @gen.Field,
  key : String,
  default_bool : Bool,
) -> @quote.Code raise {
  let ty = field.ty.trim().to_owned()
  let expr = match ty {
    "Bool" =>
      @quote.expr("$r.get_bool($k).unwrap_or($def)")
      .set("r", @quote.ident("r"))
      .set("k", @quote.string(key))
      .set("def", @quote.bool(default_bool))
      .render()
    "Int" | "Int32" => require_match_expr("get_int", key)
    "Int?" | "Int32?" => opt_get_expr("get_int", key)
    "Int64" => require_match_expr("get_int64", key)
    "Int64?" => opt_get_expr("get_int64", key)
    "Double" => require_match_expr("get_double", key)
    "Double?" => opt_get_expr("get_double", key)
    "String" => opt_get_expr("require_string", key)
    "String?" => opt_get_expr("get_string", key)
    "Array[String]" =>
      @quote.expr("$r.get_strings($k).to_owned()")
      .set("r", @quote.ident("r"))
      .set("k", @quote.string(key))
      .render()
    _ => fail("unsupported CLI field type on \{field.name}: \{ty}")
  }
  @quote.fields("$label: $val")
  .set("label", @quote.ident(field.name))
  .set("val", expr)
  .render()
}

///|
fn with_common_item_attrs(spec : @attr.Spec) -> @attr.Spec {
  spec
  .optional("short", Str)
  .optional("long", Str)
  .optional("about", Str)
  .optional("env", Str)
  .optional("config", Str)
  .optional("global", Bool)
  .many("aliases", Str)
  .optional("hidden", Bool)
  .optional("deprecated", Str)
  .optional("heading", Str)
  .many("conflicts_with", Str)
  .many("requires", Str)
  .optional("sensitive", Bool)
  .optional("group", Str)
}

///|
fn flag_attr_schema() -> @attr.Spec {
  with_common_item_attrs(@attr.Spec::new("cli.flag"))
  .optional("count", Bool)
  .optional("negatable", Bool)
}

///|
fn opt_attr_schema() -> @attr.Spec {
  with_common_item_attrs(@attr.Spec::new("cli.opt"))
  .optional("default", Str)
  .optional("required", Bool)
  .optional("multiple", Bool)
  .optional("delimiter", Str)
  .optional("parser", Str)
}

///|
fn arg_attr_schema() -> @attr.Spec {
  @attr.Spec::new("cli.arg")
  .optional("about", Str)
  .optional("env", Str)
  .optional("config", Str)
  .optional("default", Str)
  .optional("required", Bool)
  .optional("multiple", Bool)
  .optional("group", Str)
}

///|
fn common_extras_tail(
  args : @attr.Args,
  include_neg : Bool,
  include_delim : Bool,
) -> String raise {
  let extras : Array[String] = []
  if include_neg && args.bool("negatable") is Some(nv) {
    extras.push(", negatable=\{nv}")
  }
  let aliases = split_csv_items(args.strs("aliases"))
  if aliases.length() > 0 {
    extras.push(", aliases=\{str_array_expr(aliases)}")
  }
  if args.bool("hidden") is Some(true) {
    extras.push(", hidden=true")
  }
  if args.str("deprecated") is Some(d) {
    extras.push(", deprecated=\{@quote.string(d)}")
  }
  if args.str("heading") is Some(h) {
    extras.push(", heading=\{@quote.string(h)}")
  }
  if include_delim && args.str("delimiter") is Some(ds) {
    extras.push(", delimiter?=\{opt_char_expr(Some(ds))}")
  }
  let conf = split_csv_items(args.strs("conflicts_with"))
  if conf.length() > 0 {
    extras.push(", conflicts_with=\{str_array_expr(conf)}")
  }
  let reqs = split_csv_items(args.strs("requires"))
  if reqs.length() > 0 {
    extras.push(", requires=\{str_array_expr(reqs)}")
  }
  if args.bool("sensitive") is Some(true) {
    extras.push(", sensitive=true")
  }
  extras.join("")
}

///|
fn emit_leaf_field(
  owner : String,
  file : String,
  f : @gen.Field,
  used : UsedKeys,
  flag_exprs : Array[@quote.Code],
  opt_exprs : Array[@quote.Code],
  arg_exprs : Array[@quote.Code],
  field_groups : Map[String, Array[String]],
) -> @quote.Code raise {
  if @attr.find(f.attrs, "cli.flag") is Some(a) {
    let args = flag_attr_schema().bind(a, file~)
    let long_str = Some(args.str("long").unwrap_or(f.name))
    used.claim(owner, f.name, long_str, args.str("short"))
    add_field_group(field_groups, args.str("group"), f.name)
    let tail = common_extras_tail(args, true, false)
    flag_exprs.push(
      @quote.expr(
        "@mooncli.FlagSpec::of($fname, short?=$short, long?=$long, about=$about, env?=$env, config_key?=$cfg, count=$cnt, global=$glob\{tail})",
      )
      .set("fname", @quote.string(f.name))
      .set("short", opt_char_expr(args.str("short")))
      .set("long", opt_str_expr(long_str))
      .set("about", @quote.string(args.str("about").unwrap_or("")))
      .set("env", opt_str_expr(args.str("env")))
      .set("cfg", opt_str_expr(args.str("config")))
      .set("cnt", @quote.bool(args.bool("count").unwrap_or(false)))
      .set("glob", @quote.bool(args.bool("global").unwrap_or(false)))
      .render(),
    )
    return render_field_decoder(f, f.name, false)
  }
  if @attr.find(f.attrs, "cli.opt") is Some(a) {
    let args = opt_attr_schema().bind(a, file~)
    let long_str = Some(args.str("long").unwrap_or(f.name))
    used.claim(owner, f.name, long_str, args.str("short"))
    add_field_group(field_groups, args.str("group"), f.name)
    let tail = common_extras_tail(args, false, true)
    opt_exprs.push(
      @quote.expr(
        "@mooncli.OptSpec::of($oname, short?=$short, long?=$long, about=$about, env?=$env, config_key?=$cfg, default_val?=$def, required=$req, multiple=$mult, global=$glob\{tail})",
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
      .render(),
    )
    return match args.str("parser") {
      Some(p) => render_custom_parser_decoder(f, f.name, p)
      None => render_field_decoder(f, f.name, false)
    }
  }
  if @attr.find(f.attrs, "cli.arg") is Some(a) {
    let args = arg_attr_schema().bind(a, file~)
    used.claim(owner, f.name, None, None)
    add_field_group(field_groups, args.str("group"), f.name)
    arg_exprs.push(
      @quote.expr(
        "@mooncli.ArgSpec::of($aname, about=$about, env?=$env, config_key?=$cfg, default_val?=$def, required=$req, multiple=$mult)",
      )
      .set("aname", @quote.string(f.name))
      .set("about", @quote.string(args.str("about").unwrap_or("")))
      .set("env", opt_str_expr(args.str("env")))
      .set("cfg", opt_str_expr(args.str("config")))
      .set("def", opt_str_expr(args.str("default")))
      .set("req", @quote.bool(args.bool("required").unwrap_or(true)))
      .set("mult", @quote.bool(args.bool("multiple").unwrap_or(false)))
      .render(),
    )
    return render_field_decoder(f, f.name, false)
  }
  used.claim(owner, f.name, Some(f.name), None)
  opt_exprs.push(
    @quote.expr("@mooncli.OptSpec::of($oname, long?=$long)")
    .set("oname", @quote.string(f.name))
    .set("long", opt_str_expr(Some(f.name)))
    .render(),
  )
  render_field_decoder(f, f.name, false)
}

///|
/// Translate annotated structs into `cli_spec()` and `from_resolved()` definitions.
pub impl @gen.Generator for CliGenerator with fn generate(_, decls) {
  let cmd_schema = @attr.Spec::new("cli.cmd")
    .optional("name", Str)
    .optional("about", Str)
    .optional("version", Str)
    .many("aliases", Str)
    .optional("hidden", Bool)
    .optional("deprecated", Str)
  let structs = collect_struct_defs(decls)
  let out : Array[@quote.Code] = []
  for decl in decls {
    if decl is Enum(name~, cases~, attrs~, file~, ..) {
      let bad = @attr.malformed(attrs, "cli")
      if bad.length() > 0 {
        fail("malformed #cli annotation in \{file}: \{bad[0].raw}")
      }
      guard @attr.find(attrs, "cli.cmd") is Some(cmd_attr) else { continue }
      out.push(
        render_enum_cmd(name, cases, cmd_schema.bind(cmd_attr, file~), file),
      )
      continue
    }
    guard decl is Struct(name~, fields~, attrs~, file~, ..) else { continue }
    let bad = @attr.malformed(attrs, "cli")
    if bad.length() > 0 {
      fail("malformed #cli annotation in \{file}: \{bad[0].raw}")
    }
    guard @attr.find(attrs, "cli.cmd") is Some(cmd_attr) else { continue }
    let cmd_args = cmd_schema.bind(cmd_attr, file~)
    let flag_exprs : Array[@quote.Code] = []
    let opt_exprs : Array[@quote.Code] = []
    let arg_exprs : Array[@quote.Code] = []
    let group_exprs : Array[@quote.Code] = []
    let field_groups : Map[String, Array[String]] = Map([])
    let def : StructDef = { name, fields, decl, file, }
    let record_fields = expand_struct_fields(
      def,
      structs,
      [name],
      UsedKeys::new(),
      flag_exprs,
      opt_exprs,
      arg_exprs,
      group_exprs,
      field_groups,
    )
    for gname, mems in field_groups {
      group_exprs.push(
        @quote.expr("@mooncli.ArgGroup::of($gname, $mems)")
        .set("gname", @quote.string(gname))
        .set("mems", str_array_expr(mems))
        .render(),
      )
    }
    let cmd_aliases = split_csv_items(cmd_args.strs("aliases"))
    let extra_tail = if group_exprs.length() > 0 || cmd_aliases.length() > 0 {
      let grps = group_exprs.map(fn(c) { c.to_string() }).join(", ")
      ", aliases=\{str_array_expr(cmd_aliases)}, groups=[\{grps}]"
    } else {
      ""
    }
    let tmpl =
      $|///|
      $|/// Declarative CLI specification generated from `#cli` attributes.
      $|pub fn $T::cli_spec() -> @mooncli.Spec {
      $|  @mooncli.Spec::of(
      $|    $cname,
      $|    version?=$cver,
      $|    about=$cabout,
      $|    flags=[$flags*],
      $|    options=[$opts*],
      $|    positionals=[$args*]\{extra_tail},
      $|  )
      $|}
      $|
      $|///|
      $|/// Materialize struct from resolved CLI, Env, Config, and Preset layers.
      $|pub fn $T::from_resolved(r : @mooncli.Resolved) -> $T raise @mooncli.Refused {
      $|  $T::{ $rec* }
      $|}
    out.push(
      @quote.items(tmpl)
      .set("T", @quote.ident(name))
      .set(
        "cname",
        @quote.string(cmd_args.str("name").unwrap_or(name.to_lower())),
      )
      .set("cver", opt_str_expr(cmd_args.str("version")))
      .set("cabout", @quote.string(cmd_args.str("about").unwrap_or("")))
      .splice("flags", flag_exprs)
      .splice("opts", opt_exprs)
      .splice("args", arg_exprs)
      .splice("rec", record_fields)
      .render(),
    )
  }
  @quote.join(out)
}
