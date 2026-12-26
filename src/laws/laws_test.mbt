// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "cli exit, verbosity, layer dominance, group mutex, and edit distance laws" {
  assert_true(@laws.law_exit_code_bounds(-1))
  assert_true(@laws.law_exit_code_bounds(300))
  assert_true(@laws.law_verbosity_monotone(2))
  assert_true(@laws.law_layer_dominance(true, true, true, true))
  assert_true(@laws.law_layer_dominance(true, true, true, false))
  assert_true(@laws.law_layer_dominance(true, true, false, false))
  assert_true(@laws.law_layer_dominance(true, false, false, false))
  assert_true(@laws.law_layer_dominance(false, false, false, false))
  assert_true(@laws.law_group_mutex(1, 0, 0))
  assert_true(@laws.law_group_mutex(1, 1, 0))
  assert_true(@laws.law_group_mutex(0, 0, 0))
  assert_true(@laws.law_edit_distance_metric(1, 2, 2, 1, 3, 4))
  assert_true(@laws.law_edit_distance_metric(5, 6, 5, 6, 5, 6))
}
