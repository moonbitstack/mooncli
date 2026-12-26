// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn is_sensitive_name(key : String, env_key : String?) -> Bool {
  let needles = [
    "token", "secret", "password", "passwd", "api_key", "apikey", "private_key",
    "credential", "auth",
  ]
  let low_key = key.to_lower()
  for n in needles {
    if low_key.contains(n) {
      return true
    }
  }
  match env_key {
    Some(ek) => {
      let low_env = ek.to_lower()
      for n in needles {
        if low_env.contains(n) {
          return true
        }
      }
      false
    }
    None => false
  }
}

///|
fn layer_to_origin(
  layer : Layer,
  key : String,
  env_key : String?,
  config_key : String?,
) -> @moonknob.Origin {
  match layer {
    Preset => @moonknob.Preset
    Config => @moonknob.Record(config_key.unwrap_or(key))
    Env => @moonknob.Env(env_key.unwrap_or(key))
    Cli => @moonknob.Custom("cli")
  }
}

///|
fn merge_explicit_vals(
  key : String,
  base : Array[String],
  extra : Array[String],
  wins : @moonknob.Wins,
  clash : @moonknob.OnClash[Array[String]],
) -> (Array[String], Bool) {
  let m = @moonknob.Merge::new(wins)
  let merged = m.pick(key, base, Some(extra))
  let clashed = m.names().length() > 0
  let settled = m.settle(clash, base, merged, "mooncli::parse")
  (settled, clashed)
}

///|
priv struct LayerInput {
  key : String
  env_key : String?
  config_key : String?
  delim : Char?
  preset : String?
  cfg : String?
  env : String?
  cli : Array[String]?
  sensitive : Bool
}

///|
fn resolve_value_layers(
  inp : LayerInput,
  ctx : ParseCtx,
  prov : @moonknob.Provenance,
  history : Map[String, Array[(Layer, String)]],
) -> (Array[String], Layer)? {
  let hist : Array[(Layer, String)] = []
  let overridden : Array[@moonknob.Origin] = []
  let mut cur_vals : Array[String]? = None
  let mut cur_layer : Layer? = None
  let mut any_clashed = false
  if inp.preset is Some(pv) {
    let vs = split_delimited(pv, inp.delim)
    hist.push((Preset, vs.join(", ")))
    cur_vals = Some(vs)
    cur_layer = Some(Preset)
  }
  let explicit : Array[(Layer, Array[String])] = []
  if inp.cfg is Some(cv) {
    let vs = split_delimited(cv, inp.delim)
    hist.push((Config, vs.join(", ")))
    explicit.push((Config, vs))
  }
  if inp.env is Some(ev) {
    let vs = split_delimited(ev, inp.delim)
    hist.push((Env, vs.join(", ")))
    explicit.push((Env, vs))
  }
  if inp.cli is Some(cv) {
    hist.push((Cli, cv.join(", ")))
    explicit.push((Cli, cv))
  }
  let mut has_explicit = false
  for item in explicit {
    let (lay, vs) = item
    if !has_explicit {
      if cur_layer is Some(prev_l) {
        overridden.push(
          layer_to_origin(prev_l, inp.key, inp.env_key, inp.config_key),
        )
      }
      cur_vals = Some(vs)
      cur_layer = Some(lay)
      has_explicit = true
    } else {
      let base_v = cur_vals.unwrap_or([])
      let (settled, clashed) = merge_explicit_vals(
        inp.key,
        base_v,
        vs,
        ctx.wins,
        ctx.clash,
      )
      if clashed {
        any_clashed = true
      }
      let prev_l = cur_layer.unwrap_or(Preset)
      if settled == vs && (ctx.wins == Extra || base_v == vs) {
        overridden.push(
          layer_to_origin(prev_l, inp.key, inp.env_key, inp.config_key),
        )
        cur_vals = Some(settled)
        cur_layer = Some(lay)
      } else {
        overridden.push(
          layer_to_origin(lay, inp.key, inp.env_key, inp.config_key),
        )
        cur_vals = Some(settled)
      }
    }
  }
  match (cur_vals, cur_layer) {
    (Some(v), Some(l)) => {
      history.set(inp.key, hist)
      prov.record(
        inp.key,
        layer_to_origin(l, inp.key, inp.env_key, inp.config_key),
        v.join(", "),
        overridden~,
        clashed=any_clashed,
        sensitive=inp.sensitive,
      )
      Some((v, l))
    }
    _ => None
  }
}

///|
fn bind_value_item(
  inp : LayerInput,
  required : Bool,
  possible : Array[String],
  ctx : ParseCtx,
  acc : ResolveAcc,
) -> Unit raise Refused {
  acc.sensitive.set(inp.key, inp.sensitive)
  if inp.env_key is Some(ek) {
    acc.env_keys.set(inp.key, ek)
  }
  match resolve_value_layers(inp, ctx, acc.prov, acc.history) {
    Some((vs, lay)) => {
      if ctx.strict && possible.length() > 0 {
        let cp = ChoiceParser::of(possible)
        for v in vs {
          ignore(cp.parse_value(v[:], key=inp.key))
        }
      }
      acc.values.set(inp.key, vs)
      acc.layers.set(inp.key, lay)
    }
    None => if ctx.strict && required { raise MissingRequired(inp.key) }
  }
}

///|
fn collect_schema_metas(
  spec : Spec,
  prefix : String,
  out : Array[@moonknob.KnobMeta],
) -> Unit {
  for f in spec.flags {
    let full = if prefix == "" {
      f.name
    } else {
      @moonknob.Merge::scoped_name(prefix, f.name)
    }
    let ty = if f.count { "Count" } else { "Bool" }
    let def = if f.default_val { "true" } else { "false" }
    let sens = f.sensitive || is_sensitive_name(f.name, f.env)
    out.push(
      @moonknob.KnobMeta::new(
        full,
        type_name=ty,
        default_repr=def,
        doc=f.about,
        required=false,
        sensitive=sens,
        deprecated?=f.deprecated,
      ),
    )
  }
  for o in spec.options {
    let full = if prefix == "" {
      o.name
    } else {
      @moonknob.Merge::scoped_name(prefix, o.name)
    }
    let ty = if o.multiple || o.delimiter is Some(_) {
      "Array[String]"
    } else {
      "String"
    }
    let sens = o.sensitive || is_sensitive_name(o.name, o.env)
    out.push(
      @moonknob.KnobMeta::new(
        full,
        type_name=ty,
        default_repr=o.default_val.unwrap_or(""),
        doc=o.about,
        required=o.required,
        sensitive=sens,
        deprecated?=o.deprecated,
      ),
    )
  }
  for a in spec.positionals {
    let full = if prefix == "" {
      a.name
    } else {
      @moonknob.Merge::scoped_name(prefix, a.name)
    }
    let ty = if a.multiple { "Array[String]" } else { "String" }
    let sens = a.sensitive || is_sensitive_name(a.name, a.env)
    out.push(
      @moonknob.KnobMeta::new(
        full,
        type_name=ty,
        default_repr=a.default_val.unwrap_or(""),
        doc=a.about,
        required=a.required,
        sensitive=sens,
        deprecated?=a.deprecated,
      ),
    )
  }
  for sc in spec.subcommands {
    let sub_prefix = if prefix == "" {
      sc.name
    } else {
      @moonknob.Merge::scoped_name(prefix, sc.name)
    }
    collect_schema_metas(sc, sub_prefix, out)
  }
}

///|
/// Export a `@moonknob.KnobSchema` describing every flag, option, positional, and nested subcommand parameter.
pub fn Spec::knob_schema(self : Spec) -> @moonknob.KnobSchema {
  let metas : Array[@moonknob.KnobMeta] = []
  collect_schema_metas(self, "", metas)
  @moonknob.KnobSchema::new(metas)
}

///|
/// Return the `@moonknob.Provenance` ledger capturing winning origins, overrides, and clashes.
pub fn Resolved::provenance(self : Resolved) -> @moonknob.Provenance {
  self.prov
}

///|
fn redact_value(
  val : String,
  layer : Layer,
  is_sens : Bool,
  redact_env : Bool,
) -> String {
  if is_sens {
    return "[REDACTED]"
  }
  if redact_env && layer == Env {
    return "[REDACTED]"
  }
  val
}

///|
fn render_explain_section(
  r : Resolved,
  prefix : String,
  redact_env : Bool,
  lines : Array[String],
) -> Unit {
  let keys : Array[String] = []
  for k, _ in r.layers {
    keys.push(k)
  }
  keys.sort_by(fn(a, b) {
    if lex_less(a, b) {
      -1
    } else if a == b {
      0
    } else {
      1
    }
  })
  for k in keys {
    let display_key = if prefix == "" { k } else { "\{prefix}.\{k}" }
    let winner = r.layers.get(k).unwrap_or(Preset)
    let is_sens = r.sensitive.get(k).unwrap_or(false) ||
      is_sensitive_name(k, r.env_keys.get(k))
    let raw_val = match r.values.get(k) {
      Some(vs) => vs.join(", ")
      None =>
        match r.flags.get(k) {
          Some(b) => if b { "true" } else { "false" }
          None => ""
        }
    }
    let shown = redact_value(raw_val, winner, is_sens, redact_env)
    let over_parts : Array[String] = []
    match r.history.get(k) {
      Some(entries) =>
        for entry in entries {
          let (lay, ev) = entry
          if lay != winner {
            let rv = redact_value(ev, lay, is_sens, redact_env)
            over_parts.push("\{lay}=\{rv}")
          }
        }
      None => ()
    }
    let over_str = if over_parts.is_empty() {
      ""
    } else {
      " (overrode " + over_parts.join(", ") + ")"
    }
    lines.push("\{display_key} = \{shown} [\{winner}]\{over_str}")
  }
  match r.sub {
    Some((sub_name, sub_r)) => {
      let next_prefix = if prefix == "" {
        sub_name
      } else {
        "\{prefix}.\{sub_name}"
      }
      render_explain_section(sub_r, next_prefix, redact_env, lines)
    }
    None => ()
  }
}

///|
/// Render a human-readable configuration provenance table listing each resolved parameter's
/// effective value, winning `Layer`, and overridden `Env`/`Config`/`Preset` values.
/// Sensitive entries are automatically redacted; set `redact_env=true` to also redact all `Env` values.
pub fn Resolved::explain(self : Resolved, redact_env~ : Bool = false) -> String {
  let lines : Array[String] = []
  render_explain_section(self, "", redact_env, lines)
  lines.join("\n")
}
