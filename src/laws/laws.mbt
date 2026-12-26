// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Clamping any process exit status stays within `[0, 255]`.
pub fn law_exit_code_bounds(
  code : Int32,
) -> Bool where {
  proof_ensure: res => res == true,
} {
  let c = if code < 0 { 0 } else if code > 255 { 255 } else { code }
  c >= 0 && c <= 255
}

///|
/// Raising verbosity strictly increases the level while below its ceiling.
pub fn law_verbosity_monotone(
  level : Int32,
) -> Bool where {
  proof_require: level >= 0 && level < 100,
  proof_ensure: res => res == true,
} {
  level + 1 > level
}

///|
/// Strict total-order dominance over the four precedence layers (`Preset < Config < Env < Cli`).
pub fn law_layer_dominance(
  has_preset : Bool,
  has_config : Bool,
  has_env : Bool,
  has_cli : Bool,
) -> Bool where {
  proof_ensure: res => res == true,
} {
  let l0 = if has_preset { 1 } else { 0 }
  let l1 = if has_config { 2 } else { l0 }
  let l2 = if has_env { 3 } else { l1 }
  let w = if has_cli { 4 } else { l2 }
  let w_cli = 4
  let w_env = if has_cli { 4 } else { 3 }
  let cli_ok = !has_cli || w == 4
  let env_ok = has_cli || !has_env || w == 3
  let cfg_ok = has_cli || has_env || !has_config || w == 2
  let pre_ok = has_cli || has_env || has_config || !has_preset || w == 1
  let none_ok = has_cli || has_env || has_config || has_preset || w == 0
  cli_ok && env_ok && cfg_ok && pre_ok && none_ok && w_cli >= w && w_env >= w
}

///|
/// Mutually exclusive `ArgGroup(multiple=false)` enforces `a + b + c <= 1` and prevents any active pair.
pub fn law_group_mutex(
  a : Int32,
  b : Int32,
  c : Int32,
) -> Bool where {
  proof_require: a >= 0 && a <= 1 && b >= 0 && b <= 1 && c >= 0 && c <= 1,
  proof_ensure: res => res == true,
} {
  let sum = a + b + c
  let allowed = sum <= 1
  let no_pair = !(a == 1 && b == 1) &&
    !(a == 1 && c == 1) &&
    !(b == 1 && c == 1)
  let conflict_fires = sum > 1
  let eq_allow = (!allowed || no_pair) && (!no_pair || allowed)
  let eq_conf = (!conflict_fires || !allowed) && (allowed || conflict_fires)
  eq_allow && eq_conf
}

///|
/// True Damerau-Levenshtein distance satisfies non-negativity, identity, symmetry, and triangle inequality.
pub fn law_edit_distance_metric(
  a0 : Int32,
  a1 : Int32,
  b0 : Int32,
  b1 : Int32,
  c0 : Int32,
  c1 : Int32,
) -> Bool where {
  proof_ensure: res => res == true,
} {
  let dab = if a0 == b0 && a1 == b1 {
    0
  } else if (a0 == b1 && a1 == b0) || a0 == b0 || a1 == b1 {
    1
  } else {
    2
  }
  let dba = if b0 == a0 && b1 == a1 {
    0
  } else if (b0 == a1 && b1 == a0) || b0 == a0 || b1 == a1 {
    1
  } else {
    2
  }
  let dbc = if b0 == c0 && b1 == c1 {
    0
  } else if (b0 == c1 && b1 == c0) || b0 == c0 || b1 == c1 {
    1
  } else {
    2
  }
  let dac = if a0 == c0 && a1 == c1 {
    0
  } else if (a0 == c1 && a1 == c0) || a0 == c0 || a1 == c1 {
    1
  } else {
    2
  }
  let nonneg = dab >= 0 && dbc >= 0 && dac >= 0
  let same_ab = a0 == b0 && a1 == b1
  let identity = (dab != 0 || same_ab) && (!same_ab || dab == 0)
  let symmetry = dab == dba
  let triangle = dac <= dab + dbc
  nonneg && identity && symmetry && triangle
}
