// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "CL13: #cli.sub alias, two-level #cli.flatten, #cli.group, and #cli.opt(parser=...)" {
  let src =
    #|pub struct TlsConfig {
    #|  #cli.opt(long="cert", about="TLS certificate")
    #|  cert : String?
    #|}
    #|pub struct NetConfig {
    #|  #cli.opt(short="p", long="port", default="8080", parser="@mooncli.RangedInt::of(1, 65535)")
    #|  port : Int
    #|  #cli.flatten
    #|  tls : TlsConfig
    #|}
    #|#cli.cmd(name="serve", about="Run server", aliases=["s"])
    #|#cli.group(name="fmt", members=["json", "yaml"], required=true, multiple=false)
    #|pub struct ServeArgs {
    #|  #cli.flag(long="json", about="JSON output")
    #|  json : Bool
    #|  #cli.flag(long="yaml", about="YAML output")
    #|  yaml : Bool
    #|  #cli.opt(long="ver", parser="SemVer")
    #|  ver : SemVer?
    #|  #cli.flatten
    #|  net : NetConfig
    #|}
    #|#cli.cmd(name="app", version="0.4.0")
    #|pub enum AppCmd {
    #|  #cli.sub(name="serve", args="ServeArgs", aliases=["s"])
    #|  Serve(ServeArgs)
    #|  #cli.sub(name="ping", about="Health check", aliases=["p"])
    #|  Ping
    #|}
  let rendered = @gen.render(@codegen.CliGenerator::new(), [("app.mbt", src)])
  @gen.verify_generated_source(rendered)
  assert_true(rendered.contains("ServeArgs::cli_spec()"))
  assert_true(rendered.contains("\"cert\""))
  assert_true(rendered.contains("\"port\""))
  assert_true(rendered.contains("ArgGroup::of"))
  assert_true(rendered.contains("\"fmt\""))
  assert_true(rendered.contains("[\"json\", \"yaml\"]"))
  assert_true(rendered.contains("RangedInt::of(1, 65535)"))
  assert_true(rendered.contains("r.get_parsed(\"ver\")"))
  assert_true(rendered.contains("NetConfig::{"))
  assert_true(rendered.contains("TlsConfig::{"))
  assert_true(rendered.contains("AppCmd::cli_spec()"))
  assert_true(rendered.contains("aliases=[\"p\"]"))
}

///|
test "CL13: compile-time duplicate flag detection across #cli.flatten" {
  let src =
    #|pub struct Common {
    #|  #cli.opt(short="p", long="port")
    #|  port : Int
    #|}
    #|#cli.cmd(name="dup")
    #|pub struct DupCmd {
    #|  #cli.opt(short="p", long="other")
    #|  other : Int
    #|  #cli.flatten
    #|  common : Common
    #|}
  let failed = try {
    ignore(@gen.render(@codegen.CliGenerator::new(), [("dup.mbt", src)]))
    false
  } catch {
    e => e.to_string().contains("duplicate CLI short flag '-p'")
  }
  assert_true(failed)
}

///|
test "CL13: cyclic #cli.flatten fails at codegen time" {
  let src =
    #|#cli.cmd(name="cyc")
    #|pub struct CycA {
    #|  #cli.flatten
    #|  b : CycB
    #|}
    #|pub struct CycB {
    #|  #cli.flatten
    #|  a : CycA
    #|}
  let failed = try {
    ignore(@gen.render(@codegen.CliGenerator::new(), [("cyc.mbt", src)]))
    false
  } catch {
    e => e.to_string().contains("cyclic #cli.flatten")
  }
  assert_true(failed)
}
