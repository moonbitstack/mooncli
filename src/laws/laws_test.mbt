// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "cli exit and verbosity laws" {
  assert_true(@laws.law_exit_code_bounds(-1))
  assert_true(@laws.law_exit_code_bounds(300))
  assert_true(@laws.law_verbosity_monotone(2))
}
