// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "CliGenerator renders every attribute option and unannotated fields" {
  let src =
    #|#cli.cmd(name="release", about="Cut a release", version="0.2.0")
    #|pub struct ReleaseArgs {
    #|  #cli.flag(short="n", long="dry-run", about="Preview", env="REL_DRY", config="dry_run", count=true, global=true)
    #|  dry_run : Bool
    #|  #cli.opt(short="p", long="port", about="Port", env="REL_PORT", config="port", default="8080", required=true, multiple=true, global=true)
    #|  port : Array[String]
    #|  #cli.opt(about="Retries")
    #|  retries : Int?
    #|  #cli.arg(about="Tag", env="REL_TAG", config="tag", default="latest", required=false, multiple=true)
    #|  tag : String
    #|  #cli.arg(about="Target")
    #|  target : String?
    #|  plain : Double
    #|  count : Int64
    #|}
  let rendered = @gen.render(@codegen.CliGenerator::new(), [("args.mbt", src)])
  assert_true(rendered.contains("ReleaseArgs::cli_spec()"))
  assert_true(rendered.contains("release"))
  assert_true(rendered.contains("Cut a release"))
  assert_true(rendered.contains("version?=Some(\"0.2.0\")"))
  assert_true(
    rendered.contains(
      (
        #|      @mooncli.FlagSpec::of(
        #|        "dry_run",
        #|        short?=Some('n'),
        #|        long?=Some("dry-run"),
        #|        about="Preview",
        #|        env?=Some("REL_DRY"),
        #|        config_key?=Some("dry_run"),
        #|        count=true,
        #|        global=true,
        #|      ),
      ),
    ),
  )
  assert_true(
    rendered.contains(
      (
        #|      @mooncli.OptSpec::of(
        #|        "port",
        #|        short?=Some('p'),
        #|        long?=Some("port"),
        #|        about="Port",
        #|        env?=Some("REL_PORT"),
        #|        config_key?=Some("port"),
        #|        default_val?=Some("8080"),
        #|        required=true,
        #|        multiple=true,
        #|        global=true,
        #|      ),
      ),
    ),
  )
  assert_true(rendered.contains("\"retries\","))
  assert_true(rendered.contains("long?=Some(\"retries\")"))
  assert_true(
    rendered.contains(
      (
        #|      @mooncli.ArgSpec::of(
        #|        "tag",
        #|        about="Tag",
        #|        env?=Some("REL_TAG"),
        #|        config_key?=Some("tag"),
        #|        default_val?=Some("latest"),
        #|        required=false,
        #|        multiple=true,
        #|      ),
      ),
    ),
  )
  assert_true(
    rendered.contains(
      (
        #|      @mooncli.ArgSpec::of(
        #|        "target",
        #|        about="Target",
        #|        env?=None,
        #|        config_key?=None,
        #|        default_val?=None,
        #|        required=true,
        #|        multiple=false,
        #|      ),
      ),
    ),
  )
  assert_true(
    rendered.contains("@mooncli.OptSpec::of(\"plain\", long?=Some(\"plain\"))"),
  )
  assert_true(rendered.contains("port: r.get_strings(\"port\").to_owned()"))
  assert_true(rendered.contains("plain: match r.get_double(\"plain\")"))
  assert_true(rendered.contains("count: match r.get_int64(\"count\")"))
  assert_true(rendered.contains("retries: r.get_int(\"retries\")"))
  assert_true(rendered.contains("tag: r.require_string(\"tag\")"))
  assert_true(rendered.contains("target: r.get_string(\"target\")"))
  assert_true(
    rendered.contains("dry_run: r.get_bool(\"dry_run\").unwrap_or(false)"),
  )
  assert_true(rendered.contains("MissingRequired(\"plain\")"))
  assert_true(rendered.contains("MissingRequired(\"count\")"))
}

///|
test "CliGenerator skips structs without #cli.cmd and handles several commands" {
  let src =
    #|pub struct Plain {
    #|  field : String
    #|}
    #|#cli.cmd
    #|pub struct First {
    #|  value : String
    #|}
    #|#cli.cmd(version="1.0.0")
    #|pub struct Second {
    #|  flag : Bool
    #|}
  let rendered = @gen.render(@codegen.CliGenerator::new(), [("multi.mbt", src)])
  assert_false(rendered.contains("Plain"))
  assert_true(rendered.contains("First::cli_spec()"))
  assert_true(rendered.contains("First::from_resolved"))
  assert_true(rendered.contains("Second::cli_spec()"))
  assert_true(rendered.contains("version?=Some(\"1.0.0\")"))
  assert_true(rendered.contains("@mooncli.Spec::of(\n    \"second\","))
  assert_true(rendered.contains("@mooncli.Spec::of(\n    \"first\","))
}

///|
test "CliGenerator rejects unsupported field types with a diagnostic" {
  let src =
    #|#cli.cmd(name="bad")
    #|pub struct Bad {
    #|  thing : Bytes
    #|}
  try {
    ignore(@gen.render(@codegen.CliGenerator::new(), [("bad.mbt", src)]))
    fail("expected unsupported field type failure")
  } catch {
    e => assert_true(e.to_string().contains("unsupported CLI field type"))
  }
}
