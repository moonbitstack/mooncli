// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn min2(a : Int32, b : Int32) -> Int32 {
  if a < b {
    a
  } else {
    b
  }
}

///|
fn min4(a : Int32, b : Int32, c : Int32, d : Int32) -> Int32 {
  min2(min2(a, b), min2(c, d))
}

///|
/// Compute the true Damerau-Levenshtein edit distance (insertions, deletions,
/// substitutions, and adjacent transpositions) between `a` and `b`.
/// Satisfies non-negativity, symmetry, identity, and the triangle inequality.
pub fn edit_distance(a : StringView, b : StringView) -> Int32 {
  let sa = a.to_owned().to_array()
  let sb = b.to_owned().to_array()
  let m = sa.length()
  let n = sb.length()
  if m == 0 {
    return n
  }
  if n == 0 {
    return m
  }
  let max_dist = m + n
  let cols = n + 2
  let d = Array::make((m + 2) * cols, 0)
  d[0] = max_dist
  for i = 0; i <= m; i = i + 1 {
    d[(i + 1) * cols] = max_dist
    d[(i + 1) * cols + 1] = i
  }
  for j = 0; j <= n; j = j + 1 {
    d[j + 1] = max_dist
    d[cols + j + 1] = j
  }
  let last_row : Map[Char, Int32] = Map([])
  for i = 1; i <= m; i = i + 1 {
    let mut last_col = 0
    for j = 1; j <= n; j = j + 1 {
      let i1 = last_row.get(sb[j - 1]).unwrap_or(0)
      let j1 = last_col
      let cost = if sa[i - 1] == sb[j - 1] {
        last_col = j
        0
      } else {
        1
      }
      let sub = d[i * cols + j] + cost
      let ins = d[(i + 1) * cols + j] + 1
      let del = d[i * cols + (j + 1)] + 1
      let trans = d[i1 * cols + j1] + (i - i1 - 1) + 1 + (j - j1 - 1)
      d[(i + 1) * cols + (j + 1)] = min4(sub, ins, del, trans)
    }
    last_row.set(sa[i - 1], i)
  }
  d[(m + 1) * cols + (n + 1)]
}

///|
fn lex_less(a : String, b : String) -> Bool {
  let sa = a.to_array()
  let sb = b.to_array()
  let lim = min2(sa.length(), sb.length())
  for i = 0; i < lim; i = i + 1 {
    if sa[i] != sb[i] {
      return sa[i] < sb[i]
    }
  }
  sa.length() < sb.length()
}

///|
/// Return the closest candidate within Damerau-Levenshtein distance `<= max_distance`
/// (default `2`), or `None` when no candidate is close enough.
pub fn suggest(
  input : StringView,
  candidates : ArrayView[String],
  max_distance~ : Int32 = 2,
) -> String? {
  if max_distance <= 0 {
    return None
  }
  let mut best : String? = None
  let mut best_dist = max_distance + 1
  for cand in candidates {
    let dist = edit_distance(input, cand[:])
    if dist > 0 && dist <= max_distance {
      match best {
        None => {
          best = Some(cand)
          best_dist = dist
        }
        Some(prev) =>
          if dist < best_dist || (dist == best_dist && lex_less(cand, prev)) {
            best = Some(cand)
            best_dist = dist
          }
      }
    }
  }
  best
}

///|
/// Format a friendly spelling suggestion message (`did you mean '...'?`) with an optional usage example.
pub fn format_suggestion(
  bad : StringView,
  suggestion : String?,
  example? : String,
) -> String {
  let _ = bad
  match suggestion {
    None => ""
    Some(s) =>
      match example {
        Some(ex) => "did you mean '\{s}'?\n  usage: \{ex}"
        None => "did you mean '\{s}'?"
      }
  }
}

///|
fn suggest_flag(spec : Spec, unknown : String) -> String? {
  let cands : Array[String] = ["--help"]
  if spec.version is Some(_) {
    cands.push("--version")
  }
  for f in spec.flags {
    if f.hidden {
      continue
    }
    match f.long {
      Some(l) => {
        cands.push("--" + l)
        if f.negatable && !f.count {
          cands.push("--no-" + l)
        }
      }
      None => ()
    }
    for a in f.aliases {
      cands.push("--" + a)
    }
  }
  for o in spec.options {
    if o.hidden {
      continue
    }
    match o.long {
      Some(l) => cands.push("--" + l)
      None => ()
    }
    for a in o.aliases {
      cands.push("--" + a)
    }
  }
  suggest(unknown[:], cands[:])
}

///|
fn suggest_subcommand(spec : Spec, unknown : String) -> String? {
  let cands : Array[String] = []
  for sc in spec.subcommands {
    if sc.hidden {
      continue
    }
    cands.push(sc.name)
    for a in sc.aliases {
      cands.push(a)
    }
  }
  suggest(unknown[:], cands[:])
}
