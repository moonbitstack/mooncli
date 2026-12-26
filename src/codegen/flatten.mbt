// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct StructDef {
  name : String
  fields : Array[@gen.Field]
  decl : @gen.Decl
  file : String
}

///|
priv struct UsedKeys {
  names : Map[String, String]
  longs : Map[String, String]
  shorts : Map[String, String]
}

///|
fn UsedKeys::new() -> UsedKeys {
  { names: Map([]), longs: Map([]), shorts: Map([]), }
}

///|
fn UsedKeys::claim(
  self : UsedKeys,
  owner : String,
  key : String,
  long_opt : String?,
  short_opt : String?,
) -> Unit raise {
  if self.names.get(key) is Some(prev) {
    fail("duplicate CLI key '\{key}' in \{owner} (already defined in \{prev})")
  }
  self.names.set(key, owner)
  if long_opt is Some(l) {
    if self.longs.get(l) is Some(prev) {
      fail(
        "duplicate CLI flag '--\{l}' in \{owner} (already defined in \{prev})",
      )
    }
    self.longs.set(l, owner)
  }
  if short_opt is Some(s) {
    if self.shorts.get(s) is Some(prev) {
      fail(
        "duplicate CLI short flag '-\{s}' in \{owner} (already defined in \{prev})",
      )
    }
    self.shorts.set(s, owner)
  }
}

///|
fn split_csv_items(raw : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for item in raw {
    for part in item.split(",") {
      let t = part.trim().to_owned()
      if t != "" {
        out.push(t)
      }
    }
  }
  out
}

///|
fn str_array_expr(items : Array[String]) -> @quote.Code raise {
  @quote.expr("[$xs*]")
  .splice("xs", items.map(fn(s) { @quote.string(s) }))
  .render()
}

///|
fn collect_struct_defs(decls : Array[@gen.Decl]) -> Map[String, StructDef] {
  let map : Map[String, StructDef] = Map([])
  for d in decls {
    if d is Struct(name~, fields~, file~, ..) {
      map.set(name, { name, fields, decl: d, file, })
    }
  }
  map
}

///|
fn sub_attr_schema(tag : String) -> @attr.Spec {
  @attr.Spec::new(tag)
  .optional("name", Str)
  .optional("about", Str)
  .optional("args", Type)
  .many("aliases", Str)
}

///|
fn add_field_group(
  field_groups : Map[String, Array[String]],
  group_opt : String?,
  fname : String,
) -> Unit {
  if group_opt is Some(g) {
    match field_groups.get(g) {
      Some(a) => a.push(fname)
      None => field_groups.set(g, [fname])
    }
  }
}

///|
fn collect_struct_groups(
  decl : @gen.Decl,
  file : String,
  group_exprs : Array[@quote.Code],
) -> Unit raise {
  let gschema = @attr.Spec::new("cli.group")
    .required("name", Str)
    .many("members", Str)
    .optional("required", Bool)
    .optional("multiple", Bool)
    .many("conflicts_with", Str)
    .many("requires", Str)
  for ga in @attr.all(decl.attrs(), "cli.group") {
    let args = gschema.bind(ga, file~)
    let gname = args.str("name").unwrap_or("")
    let members = split_csv_items(args.strs("members"))
    let req = args.bool("required").unwrap_or(false)
    let mult = args.bool("multiple").unwrap_or(false)
    let conf = split_csv_items(args.strs("conflicts_with"))
    let reqs = split_csv_items(args.strs("requires"))
    let extra = if conf.is_empty() && reqs.is_empty() {
      ""
    } else {
      ", conflicts_with=\{str_array_expr(conf)}, requires=\{str_array_expr(reqs)}"
    }
    group_exprs.push(
      @quote.expr(
        "@mooncli.ArgGroup::of($gname, $mems, required=$req, multiple=$mult\{extra})",
      )
      .set("gname", @quote.string(gname))
      .set("mems", str_array_expr(members))
      .set("req", @quote.bool(req))
      .set("mult", @quote.bool(mult))
      .render(),
    )
  }
}

///|
fn render_custom_parser_decoder(
  field : @gen.Field,
  key : String,
  parser_spec : String,
) -> @quote.Code raise {
  let ty = field.ty.trim().to_owned()
  let is_opt = ty.has_suffix("?")
  let base_ty = if is_opt { ty[:ty.length() - 1].to_owned() } else { ty }
  let expr = if parser_spec.contains("(") {
    let tmpl = if is_opt {
      "$r.get_with($k, raw => ($p).parse_value(raw, key=$k))"
    } else {
      "($p).parse_value($r.require_string($k)[:], key=$k)"
    }
    @quote.expr(tmpl)
    .set("r", @quote.ident("r"))
    .set("k", @quote.string(key))
    .set("p", @quote.expr(parser_spec[:]).render())
    .render()
  } else if parser_spec == base_ty {
    @quote.expr(
      if is_opt {
        "$r.get_parsed($k)"
      } else {
        "$r.require_parsed($k)"
      },
    )
    .set("r", @quote.ident("r"))
    .set("k", @quote.string(key))
    .render()
  } else {
    let tmpl = if is_opt {
      "$r.get_with($k, raw => $p(raw, key=$k))"
    } else {
      "$p($r.require_string($k)[:], key=$k)"
    }
    @quote.expr(tmpl)
    .set("r", @quote.ident("r"))
    .set("k", @quote.string(key))
    .set("p", @quote.expr("\{parser_spec}::parse_value").render())
    .render()
  }
  @quote.fields("$label: $val")
  .set("label", @quote.ident(field.name))
  .set("val", expr)
  .render()
}

///|
fn render_enum_cmd(
  name : String,
  cases : Array[@gen.Case],
  cmd_args : @attr.Args,
  file : String,
) -> @quote.Code raise {
  let sub_exprs : Array[@quote.Code] = []
  let arm_codes : Array[@quote.Code] = []
  for c in cases {
    let mut sub_name = c.name.to_lower()
    let mut sub_about = ""
    let mut payload_ty : String? = None
    let mut sub_aliases : Array[String] = []
    let bound : @attr.Args? = match
      (@attr.find(c.attrs, "cli.sub"), @attr.find(c.attrs, "cli.subcmd")) {
      (Some(sa), _) => Some(sub_attr_schema("cli.sub").bind(sa, file~))
      (None, Some(sa)) => Some(sub_attr_schema("cli.subcmd").bind(sa, file~))
      (None, None) => None
    }
    if bound is Some(sargs) {
      sub_name = sargs.str("name").unwrap_or(sub_name)
      sub_about = sargs.str("about").unwrap_or("")
      payload_ty = sargs.str("args")
      sub_aliases = split_csv_items(sargs.strs("aliases"))
    }
    match c.payload {
      Empty => {
        let extra = if sub_aliases.is_empty() {
          ""
        } else {
          ", aliases=\{str_array_expr(sub_aliases)}"
        }
        sub_exprs.push(
          @quote.expr("@mooncli.Spec::of($sname, about=$sabout\{extra})")
          .set("sname", @quote.string(sub_name))
          .set("sabout", @quote.string(sub_about))
          .render(),
        )
        arm_codes.push(
          @quote.cases("Some(($sname, _)) => $V")
          .set("sname", @quote.string(sub_name))
          .set("V", @quote.ident(c.name))
          .render(),
        )
      }
      Tuple(arity=1) => {
        let ty_name = payload_ty.unwrap_or(c.name + "Args")
        sub_exprs.push(
          @quote.expr("$Sub::cli_spec()")
          .set("Sub", @quote.ident(ty_name))
          .render(),
        )
        arm_codes.push(
          @quote.cases(
            "Some(($sname, sub_r)) => $V($Sub::from_resolved(sub_r))",
          )
          .set("sname", @quote.string(sub_name))
          .set("V", @quote.ident(c.name))
          .set("Sub", @quote.ident(ty_name))
          .render(),
        )
      }
      Record(fields=[single]) => {
        let ty_name = payload_ty.unwrap_or(single.ty.trim().to_owned())
        sub_exprs.push(
          @quote.expr("$Sub::cli_spec()")
          .set("Sub", @quote.ident(ty_name))
          .render(),
        )
        arm_codes.push(
          @quote.cases(
            "Some(($sname, sub_r)) => $V($fname=$Sub::from_resolved(sub_r))",
          )
          .set("sname", @quote.string(sub_name))
          .set("V", @quote.ident(c.name))
          .set("fname", @quote.ident(single.name))
          .set("Sub", @quote.ident(ty_name))
          .render(),
        )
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
  @quote.items(enum_tmpl)
  .set("T", @quote.ident(name))
  .set("cname", @quote.string(cmd_args.str("name").unwrap_or(name.to_lower())))
  .set("cver", opt_str_expr(cmd_args.str("version")))
  .set("cabout", @quote.string(cmd_args.str("about").unwrap_or("")))
  .splice("subs", sub_exprs)
  .splice("arms", arm_codes)
  .render()
}

///|
fn expand_struct_fields(
  owner : StructDef,
  structs : Map[String, StructDef],
  stack : Array[String],
  used : UsedKeys,
  flag_exprs : Array[@quote.Code],
  opt_exprs : Array[@quote.Code],
  arg_exprs : Array[@quote.Code],
  group_exprs : Array[@quote.Code],
  field_groups : Map[String, Array[String]],
) -> Array[@quote.Code] raise {
  collect_struct_groups(owner.decl, owner.file, group_exprs)
  let record_fields : Array[@quote.Code] = []
  for f in owner.fields {
    let bad = @attr.malformed(f.attrs, "cli")
    if bad.length() > 0 {
      fail("malformed #cli annotation in \{owner.file}: \{bad[0].raw}")
    }
    if @attr.find(f.attrs, "cli.flatten") is Some(_) {
      let target_ty = f.ty.trim().to_owned()
      if stack.contains(target_ty) {
        fail("cyclic #cli.flatten detected involving '\{target_ty}'")
      }
      match structs.get(target_ty) {
        None =>
          fail(
            "cannot flatten unknown struct type '\{target_ty}' on field '\{f.name}'",
          )
        Some(inner_def) => {
          let inner_rec = expand_struct_fields(
            inner_def,
            structs,
            [..stack, target_ty],
            used,
            flag_exprs,
            opt_exprs,
            arg_exprs,
            group_exprs,
            field_groups,
          )
          let nested = @quote.expr("$Sub::{ $rec* }")
            .set("Sub", @quote.ident(target_ty))
            .splice("rec", inner_rec)
            .render()
          record_fields.push(
            @quote.fields("$label: $val")
            .set("label", @quote.ident(f.name))
            .set("val", nested)
            .render(),
          )
        }
      }
      continue
    }
    record_fields.push(
      emit_leaf_field(
        owner.name,
        owner.file,
        f,
        used,
        flag_exprs,
        opt_exprs,
        arg_exprs,
        field_groups,
      ),
    )
  }
  record_fields
}
