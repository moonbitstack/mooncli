// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "CliGenerator renders spec and typed struct decoder from #cli attributes" {
  let src =
    #|#cli.cmd(name="serve", about="HTTP worker", version="0.1.0")
    #|pub struct ServeArgs {
    #|  #cli.flag(short="v", about="Verbose logging")
    #|  verbose : Bool
    #|  #cli.opt(short="p", default="8080", env="SERVE_PORT", about="Port")
    #|  port : Int
    #|  #cli.arg(about="Root directory")
    #|  root : String
    #|}
  let rendered = @gen.render(@codegen.CliGenerator::new(), [("args.mbt", src)])
  assert_true(rendered.contains("ServeArgs::cli_spec()"))
  assert_true(rendered.contains("FlagSpec::of"))
  assert_true(rendered.contains("\"verbose\""))
  assert_true(rendered.contains("OptSpec::of"))
  assert_true(rendered.contains("\"port\""))
  assert_true(rendered.contains("ArgSpec::of"))
  assert_true(rendered.contains("ServeArgs::from_resolved"))
  assert_true(rendered.contains("require_string(\"root\")"))
}

///|
test "CliGenerator renders enum subcommand router from #cli.subcmd" {
  let src =
    #|#cli.cmd(name="tool", version="0.3.0", about="Multi-command CLI")
    #|pub enum ToolCmd {
    #|  #cli.subcmd(name="serve", args="ServeArgs")
    #|  Serve(ServeArgs)
    #|  #cli.subcmd(name="status", about="Show daemon status")
    #|  Status
    #|}
  let rendered = @gen.render(@codegen.CliGenerator::new(), [("cmd.mbt", src)])
  assert_true(rendered.contains("ToolCmd::cli_spec()"))
  assert_true(rendered.contains("ServeArgs::cli_spec()"))
  assert_true(rendered.contains("\"status\""))
  assert_true(rendered.contains("ToolCmd::from_resolved"))
  assert_true(rendered.contains("Serve(ServeArgs::from_resolved(sub_r))"))
  assert_true(rendered.contains("MissingRequired(\"subcommand\")"))
}
