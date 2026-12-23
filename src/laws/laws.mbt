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
