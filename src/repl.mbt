// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Shell quoting dialect supported by `split_cmdline`.
#derive(Eq, Debug)
pub(all) enum QuoteStyle {
  /// POSIX shell quoting: single quotes, double quotes, and backslash escapes.
  Posix
  /// PowerShell quoting: single quotes (`''` escape), double quotes, and backtick escapes.
  PowerShell
}

///|
/// Format a `QuoteStyle` dialect name.
pub impl Show for QuoteStyle with fn output(self, logger) {
  match self {
    Posix => logger.write_string("Posix")
    PowerShell => logger.write_string("PowerShell")
  }
}

///|
fn is_ws(ch : Char) -> Bool {
  ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r'
}

///|
fn split_posix(chars : Array[Char]) -> Array[String] raise Refused {
  let out : Array[String] = []
  let buf = StringBuilder()
  let mut in_token = false
  let mut i = 0
  let n = chars.length()
  while i < n {
    let ch = chars[i]
    if is_ws(ch) {
      if in_token {
        out.push(buf.to_string())
        buf.reset()
        in_token = false
      }
      i += 1
    } else if ch == '\'' {
      let start_col = i + 1
      in_token = true
      i += 1
      let mut closed = false
      while i < n {
        if chars[i] == '\'' {
          closed = true
          i += 1
          break
        }
        buf.write_char(chars[i])
        i += 1
      }
      if !closed {
        raise UnclosedQuote(quote='\'', column=start_col)
      }
    } else if ch == '"' {
      let start_col = i + 1
      in_token = true
      i += 1
      let mut closed = false
      while i < n {
        let c = chars[i]
        if c == '"' {
          closed = true
          i += 1
          break
        }
        if c == '\\' {
          if i + 1 >= n {
            raise UnclosedQuote(quote='"', column=start_col)
          }
          let next = chars[i + 1]
          if next == '"' || next == '\\' {
            buf.write_char(next)
            i += 2
          } else {
            buf.write_char(c)
            i += 1
          }
        } else {
          buf.write_char(c)
          i += 1
        }
      }
      if !closed {
        raise UnclosedQuote(quote='"', column=start_col)
      }
    } else if ch == '\\' {
      if i + 1 >= n {
        raise UnclosedQuote(quote='\\', column=i + 1)
      }
      in_token = true
      buf.write_char(chars[i + 1])
      i += 2
    } else {
      in_token = true
      buf.write_char(ch)
      i += 1
    }
  }
  if in_token {
    out.push(buf.to_string())
  }
  out
}

///|
fn ps_escape(next : Char) -> Char {
  match next {
    'n' => '\n'
    'r' => '\r'
    't' => '\t'
    '0' => '\u0000'
    _ => next
  }
}

///|
fn split_powershell(chars : Array[Char]) -> Array[String] raise Refused {
  let out : Array[String] = []
  let buf = StringBuilder()
  let mut in_token = false
  let mut i = 0
  let n = chars.length()
  while i < n {
    let ch = chars[i]
    if is_ws(ch) {
      if in_token {
        out.push(buf.to_string())
        buf.reset()
        in_token = false
      }
      i += 1
    } else if ch == '\'' {
      let start_col = i + 1
      in_token = true
      i += 1
      let mut closed = false
      while i < n {
        if chars[i] == '\'' {
          if i + 1 < n && chars[i + 1] == '\'' {
            buf.write_char('\'')
            i += 2
          } else {
            closed = true
            i += 1
            break
          }
        } else {
          buf.write_char(chars[i])
          i += 1
        }
      }
      if !closed {
        raise UnclosedQuote(quote='\'', column=start_col)
      }
    } else if ch == '"' {
      let start_col = i + 1
      in_token = true
      i += 1
      let mut closed = false
      while i < n {
        let c = chars[i]
        if c == '"' {
          closed = true
          i += 1
          break
        }
        if c == '`' {
          if i + 1 >= n {
            raise UnclosedQuote(quote='"', column=start_col)
          }
          buf.write_char(ps_escape(chars[i + 1]))
          i += 2
        } else {
          buf.write_char(c)
          i += 1
        }
      }
      if !closed {
        raise UnclosedQuote(quote='"', column=start_col)
      }
    } else if ch == '`' {
      if i + 1 >= n {
        raise UnclosedQuote(quote='`', column=i + 1)
      }
      in_token = true
      buf.write_char(ps_escape(chars[i + 1]))
      i += 2
    } else {
      in_token = true
      buf.write_char(ch)
      i += 1
    }
  }
  if in_token {
    out.push(buf.to_string())
  }
  out
}

///|
/// Split a raw command line into argv tokens using POSIX or PowerShell quoting rules.
/// Raises `UnclosedQuote(quote~, column~)` with a 1-based column offset on unclosed quotes
/// or trailing escape characters.
pub fn split_cmdline(
  input : StringView,
  dialect~ : QuoteStyle = Posix,
) -> Array[String] raise Refused {
  let chars = input.to_owned().to_array()
  match dialect {
    Posix => split_posix(chars)
    PowerShell => split_powershell(chars)
  }
}
