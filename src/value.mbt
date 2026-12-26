// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Open typed value-parsing contract for custom CLI parameter types beyond built-in primitives.
pub(open) trait ValueParser {
  /// Parse a raw CLI string token for `key` into a typed `Self` value.
  fn parse_value(StringView, key~ : String) -> Self raise Refused
  /// Human-readable type label used in diagnostics and help text.
  fn type_name(Self?) -> String = _
  /// Fixed list of legal string representations advertised in help and completions.
  fn possible_values(Self?) -> Array[String] = _
  /// Semantic shell completion hint propagated to Zsh and Fish completion scripts.
  fn value_hint(Self?) -> ValueHint = _
}

///|
impl ValueParser with fn type_name(_) {
  "Value"
}

///|
impl ValueParser with fn possible_values(_) {
  []
}

///|
impl ValueParser with fn value_hint(_) {
  Unknown
}

///|
/// Built-in `ValueParser` for `Int32`.
pub impl ValueParser for Int32 with fn parse_value(raw, key~) {
  @string.parse_int(raw) catch {
    _ => raise InvalidValue(key~, expected="Int", got=raw.to_owned())
  }
}

///|
/// Built-in `ValueParser` for `Int64`.
pub impl ValueParser for Int64 with fn parse_value(raw, key~) {
  @string.parse_int64(raw) catch {
    _ => raise InvalidValue(key~, expected="Int64", got=raw.to_owned())
  }
}

///|
/// Built-in `ValueParser` for `Double`.
pub impl ValueParser for Double with fn parse_value(raw, key~) {
  @string.parse_double(raw) catch {
    _ => raise InvalidValue(key~, expected="Double", got=raw.to_owned())
  }
}

///|
/// Built-in `ValueParser` for `Bool`.
pub impl ValueParser for Bool with fn parse_value(raw, key~) {
  match parse_bool_str(raw) {
    Some(b) => b
    None => raise InvalidValue(key~, expected="Bool", got=raw.to_owned())
  }
}

///|
/// Built-in `ValueParser` for `String`.
pub impl ValueParser for String with fn parse_value(raw, key~) {
  let _ = key
  raw.to_owned()
}

///|
/// Built-in bounded integer value parser validating `min <= v <= max`.
#derive(Eq, Debug)
pub(all) struct RangedInt {
  /// Inclusive lower bound.
  min : Int32
  /// Inclusive upper bound.
  max : Int32
}

///|
/// Construct an inclusive integer range parser `[min, max]`.
pub fn RangedInt::of(min : Int32, max : Int32) -> RangedInt {
  { min, max, }
}

///|
/// Return the formatted range label `Int[min..max]`.
pub fn RangedInt::type_name(self : RangedInt) -> String {
  "Int[\{self.min}..\{self.max}]"
}

///|
/// Parse and range-check `raw`, raising `InvalidValue` if syntax or bounds fail.
pub fn RangedInt::parse_value(
  self : RangedInt,
  raw : StringView,
  key~ : String = "",
) -> Int32 raise Refused {
  let v = @string.parse_int(raw) catch {
    _ => raise InvalidValue(key~, expected=self.type_name(), got=raw.to_owned())
  }
  if v < self.min || v > self.max {
    raise InvalidValue(key~, expected=self.type_name(), got=raw.to_owned())
  }
  v
}

///|
/// Built-in bounded floating-point value parser validating `min <= v <= max`.
#derive(Eq, Debug)
pub(all) struct RangedDouble {
  /// Inclusive lower bound.
  min : Double
  /// Inclusive upper bound.
  max : Double
}

///|
/// Construct an inclusive floating-point range parser `[min, max]`.
pub fn RangedDouble::of(min : Double, max : Double) -> RangedDouble {
  { min, max, }
}

///|
/// Return the formatted range label `Double[min..max]`.
pub fn RangedDouble::type_name(self : RangedDouble) -> String {
  "Double[\{self.min}..\{self.max}]"
}

///|
/// Parse and range-check `raw`, raising `InvalidValue` if syntax or bounds fail.
pub fn RangedDouble::parse_value(
  self : RangedDouble,
  raw : StringView,
  key~ : String = "",
) -> Double raise Refused {
  let v = @string.parse_double(raw) catch {
    _ => raise InvalidValue(key~, expected=self.type_name(), got=raw.to_owned())
  }
  if v < self.min || v > self.max {
    raise InvalidValue(key~, expected=self.type_name(), got=raw.to_owned())
  }
  v
}

///|
/// Built-in enumerated choice parser validating membership in a fixed candidate list.
#derive(Eq, Debug)
pub(all) struct ChoiceParser {
  /// Allowed canonical string choices.
  choices : Array[String]
  /// Match choices case-insensitively when true, returning the canonical spelling.
  ignore_case : Bool
}

///|
/// Construct a `ChoiceParser` accepting any value listed in `choices`.
pub fn ChoiceParser::of(
  choices : Array[String],
  ignore_case~ : Bool = false,
) -> ChoiceParser {
  { choices, ignore_case, }
}

///|
/// Return the pipe-delimited allowed choice list.
pub fn ChoiceParser::type_name(self : ChoiceParser) -> String {
  self.choices.join("|")
}

///|
/// Return a copy of the allowed choice list for help and shell completions.
pub fn ChoiceParser::possible_values(self : ChoiceParser) -> Array[String] {
  self.choices.copy()
}

///|
/// Validate `raw` against `choices`, attaching a spelling suggestion when within edit distance 2.
pub fn ChoiceParser::parse_value(
  self : ChoiceParser,
  raw : StringView,
  key~ : String = "",
) -> String raise Refused {
  let text = raw.to_owned()
  let needle = if self.ignore_case { text.to_lower() } else { text }
  for c in self.choices {
    let cand = if self.ignore_case { c.to_lower() } else { c }
    if cand == needle {
      return c
    }
  }
  let hint = match suggest(text[:], self.choices[:]) {
    Some(s) => " (did you mean '\{s}'?)"
    None => ""
  }
  raise InvalidValue(key~, expected=self.type_name() + hint, got=text)
}

///|
/// Resolved value map tracking each key's winning layer (`Preset < Config < Env < Cli`).
struct Resolved {
  flags : Map[String, Bool]
  counts : Map[String, Int32]
  values : Map[String, Array[String]]
  layers : Map[String, Layer]
  history : Map[String, Array[(Layer, String)]]
  sensitive : Map[String, Bool]
  env_keys : Map[String, String]
  prov : @moonknob.Provenance
  sub : (String, Resolved)?
}

///|
/// Lookup a boolean flag value.
pub fn Resolved::flag(self : Resolved, name : String) -> Bool {
  self.flags.get(name).unwrap_or(false)
}

///|
/// Lookup an occurrence count for counted flags (such as `-vvv`).
pub fn Resolved::count(self : Resolved, name : String) -> Int32 {
  self.counts.get(name).unwrap_or(0)
}

///|
/// Return the final winning `Layer` for a flag, option, or positional key.
pub fn Resolved::layer_of(self : Resolved, name : String) -> Layer? {
  self.layers.get(name)
}

///|
/// Lookup a single string value (last value when appended).
pub fn Resolved::get_string(self : Resolved, name : String) -> String? {
  match self.values.get(name) {
    Some(vs) if vs.length() > 0 => Some(vs[vs.length() - 1])
    _ => None
  }
}

///|
/// Index a resolved value by key (`r["port"]`), returning `"true"`/`"false"` for flags or
/// aborting when `name` is absent. Prefer `get_string` when absence is expected.
#alias("_[_]")
pub fn Resolved::at(self : Resolved, name : String) -> String {
  match self.get_string(name) {
    Some(s) => s
    None =>
      match self.flags.get(name) {
        Some(b) => if b { "true" } else { "false" }
        None => abort("missing resolved key: \{name}")
      }
  }
}

///|
/// Iterate over all resolved `(key, values)` entries across options, positionals, and flags.
pub fn Resolved::iter(self : Resolved) -> Iter[(String, Array[String])] {
  let pairs : Array[(String, Array[String])] = []
  for k, vs in self.values {
    pairs.push((k, vs.copy()))
  }
  for k, b in self.flags {
    if !self.values.contains(k) {
      pairs.push((k, [if b { "true" } else { "false" }]))
    }
  }
  pairs.iter()
}

///|
/// Require a string value, raising `MissingRequired` if absent.
pub fn Resolved::require_string(
  self : Resolved,
  name : String,
) -> String raise Refused {
  match self.get_string(name) {
    Some(s) => s
    None => raise MissingRequired(name)
  }
}

///|
/// Lookup all string values for an appended/multi-arg option or positional.
pub fn Resolved::get_strings(
  self : Resolved,
  name : String,
) -> ArrayView[String] {
  match self.values.get(name) {
    Some(vs) => vs[:]
    None => [][:]
  }
}

///|
/// Parse an integer value for `name`, raising `InvalidValue` on syntax error.
pub fn Resolved::get_int(
  self : Resolved,
  name : String,
) -> Int32? raise Refused {
  self.get_parsed(name)
}

///|
/// Parse a 64-bit integer value for `name`.
pub fn Resolved::get_int64(
  self : Resolved,
  name : String,
) -> Int64? raise Refused {
  self.get_parsed(name)
}

///|
/// Parse a floating-point value for `name`.
pub fn Resolved::get_double(
  self : Resolved,
  name : String,
) -> Double? raise Refused {
  self.get_parsed(name)
}

///|
/// Parse a boolean flag or string option (`true`/`false`/`1`/`0`/`yes`/`no`).
pub fn Resolved::get_bool(
  self : Resolved,
  name : String,
) -> Bool? raise Refused {
  match self.get_string(name) {
    Some(_) => self.get_parsed(name)
    None => self.flags.get(name)
  }
}

///|
/// Parse a resolved value using any type implementing the open `ValueParser` contract.
pub fn[T : ValueParser] Resolved::get_parsed(
  self : Resolved,
  name : String,
) -> T? raise Refused {
  match self.get_string(name) {
    Some(s) => Some(T::parse_value(s[:], key=name))
    None => None
  }
}

///|
/// Require and parse a resolved value using `ValueParser`, raising `MissingRequired` if absent.
pub fn[T : ValueParser] Resolved::require_parsed(
  self : Resolved,
  name : String,
) -> T raise Refused {
  match self.get_parsed(name) {
    Some(v) => v
    None => raise MissingRequired(name)
  }
}

///|
/// Parse all values of a multi-valued option or positional using `ValueParser`.
pub fn[T : ValueParser] Resolved::get_parsed_all(
  self : Resolved,
  name : String,
) -> Array[T] raise Refused {
  let out : Array[T] = []
  for s in self.get_strings(name) {
    out.push(T::parse_value(s[:], key=name))
  }
  out
}

///|
/// Parse a resolved value with a custom parsing closure (such as `RangedInt::parse_value`).
pub fn[T] Resolved::get_with(
  self : Resolved,
  name : String,
  parser : (StringView) -> T raise Refused,
) -> T? raise Refused {
  match self.get_string(name) {
    Some(s) => Some(parser(s[:]))
    None => None
  }
}

///|
/// Matched subcommand name and its nested `Resolved` values, if invoked.
pub fn Resolved::subcommand(self : Resolved) -> (String, Resolved)? {
  self.sub
}
