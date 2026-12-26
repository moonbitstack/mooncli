// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn main {
  let spec = @mooncli.Spec::of(
    "greet",
    version="0.1.0",
    about="Demo CLI",
    flags=[
      @mooncli.FlagSpec::of(
        "loud",
        short='l',
        long="loud",
        env="GREET_LOUD",
        about="Uppercase greeting",
      ),
    ],
    options=[
      @mooncli.OptSpec::of(
        "times",
        short='n',
        long="times",
        default_val="1",
        about="Repeat count",
      ),
    ],
    positionals=[
      @mooncli.ArgSpec::of(
        "who",
        default_val="world",
        required=false,
        about="Target name",
      ),
    ],
  )
  try {
    match
      spec.parse(["--times", "2", "moonbit"][:], env={ "GREET_LOUD": "true" }) {
      @mooncli.Run(r) =>
        println(
          "loud=\{r.flag("loud")} times=\{r.get_int("times").unwrap()} who=\{r.require_string("who")}",
        )
      @mooncli.Help(h) => println(h)
      @mooncli.Version(v) => println(v)
      @mooncli.Complete(cands) => println("candidates=\{cands.length()}")
    }
  } catch {
    err => println("error: \{err}")
  }
}
