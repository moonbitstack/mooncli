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
