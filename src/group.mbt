// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct ParseCtx {
  env : Map[String, String]
  config : Map[String, String]
  wins : @moonknob.Wins
  clash : @moonknob.OnClash[Array[String]]
  strict : Bool
}

///|
priv struct ResolveAcc {
  flags : Map[String, Bool]
  counts : Map[String, Int32]
  values : Map[String, Array[String]]
  layers : Map[String, Layer]
  history : Map[String, Array[(Layer, String)]]
  sensitive : Map[String, Bool]
  env_keys : Map[String, String]
  prov : @moonknob.Provenance
}

///|
fn ResolveAcc::new() -> ResolveAcc {
  {
    flags: Map([]),
    counts: Map([]),
    values: Map([]),
    layers: Map([]),
    history: Map([]),
    sensitive: Map([]),
    env_keys: Map([]),
    prov: @moonknob.Provenance::new(),
  }
}

///|
fn ResolveAcc::finish(self : ResolveAcc, sub : (String, Resolved)?) -> Resolved {
  {
    flags: self.flags,
    counts: self.counts,
    values: self.values,
    layers: self.layers,
    history: self.history,
    sensitive: self.sensitive,
    env_keys: self.env_keys,
    prov: self.prov,
    sub,
  }
}

///|
/// Declarative argument group enforcing mutual exclusion or required selection over named members.
#derive(Eq, Debug)
pub(all) struct ArgGroup {
  /// Logical group identifier reported in `GroupConflict` and `MissingGroup`.
  name : String
  /// Flag, option, or positional names belonging to this group.
  members : Array[String]
  /// Require at least one member of the group to be active.
  required : Bool
  /// Allow more than one member of the group to be active simultaneously.
  multiple : Bool
  /// Additional argument or group names conflicting with any member of this group.
  conflicts_with : Array[String]
  /// Additional argument or group names required when any member of this group is active.
  requires : Array[String]
}

///|
/// Construct an `ArgGroup` constraining `members` with optional `required` and `multiple` policies.
pub fn ArgGroup::of(
  name : String,
  members : Array[String],
  required~ : Bool = false,
  multiple~ : Bool = false,
  conflicts_with~ : Array[String] = [],
  requires~ : Array[String] = [],
) -> ArgGroup {
  { name, members, required, multiple, conflicts_with, requires, }
}

///|
fn is_member_active(
  spec : Spec,
  resolved : Resolved,
  member_name : String,
) -> Bool {
  for f in spec.flags {
    if f.name == member_name {
      return resolved.flag(member_name) || resolved.count(member_name) > 0
    }
  }
  match resolved.get_string(member_name) {
    Some(_) =>
      match resolved.layer_of(member_name) {
        Some(Preset) => false
        Some(_) => true
        None => false
      }
    None => resolved.flag(member_name) || resolved.count(member_name) > 0
  }
}

///|
fn is_member_present(
  spec : Spec,
  resolved : Resolved,
  member_name : String,
) -> Bool {
  if is_member_active(spec, resolved, member_name) {
    return true
  }
  match resolved.get_string(member_name) {
    Some(_) => true
    None => false
  }
}

///|
fn active_members_of(
  spec : Spec,
  resolved : Resolved,
  group : ArgGroup,
) -> Array[String] {
  let active : Array[String] = []
  for m in group.members {
    if is_member_active(spec, resolved, m) {
      active.push(m)
    }
  }
  active
}

///|
fn find_group(spec : Spec, name : String) -> ArgGroup? {
  for g in spec.groups {
    if g.name == name {
      return Some(g)
    }
  }
  None
}

///|
fn is_target_active(spec : Spec, resolved : Resolved, target : String) -> Bool {
  match find_group(spec, target) {
    Some(g) => active_members_of(spec, resolved, g).length() > 0
    None => is_member_active(spec, resolved, target)
  }
}

///|
fn is_target_present(spec : Spec, resolved : Resolved, target : String) -> Bool {
  match find_group(spec, target) {
    Some(g) => active_members_of(spec, resolved, g).length() > 0
    None => is_member_present(spec, resolved, target)
  }
}

///|
/// Validate all `ArgGroup` rules and item-level `conflicts_with`, `requires`, and `requires_if`
/// constraints against `resolved`, raising `GroupConflict` or `MissingGroup` on violation.
pub fn Spec::validate_groups(
  self : Spec,
  resolved : Resolved,
) -> Unit raise Refused {
  for g in self.groups {
    let active = active_members_of(self, resolved, g)
    if !g.multiple && active.length() > 1 {
      raise GroupConflict(group=g.name, members=active)
    }
    if g.required && active.is_empty() {
      raise MissingGroup(group=g.name, candidates=g.members.copy())
    }
    if active.length() > 0 {
      for other in g.conflicts_with {
        if is_target_active(self, resolved, other) {
          raise GroupConflict(group=g.name, members=[active[0], other])
        }
      }
      for req in g.requires {
        if !is_target_present(self, resolved, req) {
          raise MissingGroup(group=g.name, candidates=[req])
        }
      }
    }
  }
  for f in self.flags {
    if is_member_active(self, resolved, f.name) {
      for other in f.conflicts_with {
        if is_target_active(self, resolved, other) {
          raise GroupConflict(group=f.name, members=[f.name, other])
        }
      }
      for req in f.requires {
        if !is_target_present(self, resolved, req) {
          raise MissingGroup(group=f.name, candidates=[req])
        }
      }
    }
  }
  for o in self.options {
    if is_member_active(self, resolved, o.name) {
      for other in o.conflicts_with {
        if is_target_active(self, resolved, other) {
          raise GroupConflict(group=o.name, members=[o.name, other])
        }
      }
      for req in o.requires {
        if !is_target_present(self, resolved, req) {
          raise MissingGroup(group=o.name, candidates=[req])
        }
      }
    }
    if o.requires_if.length() > 0 {
      let vals = resolved.get_strings(o.name)
      for cond in o.requires_if {
        let (expected_val, req_key) = cond
        if vals.contains(expected_val) &&
          !is_target_present(self, resolved, req_key) {
          raise MissingGroup(group="\{o.name}=\{expected_val}", candidates=[
            req_key,
          ])
        }
      }
    }
  }
  for a in self.positionals {
    if is_member_active(self, resolved, a.name) {
      for other in a.conflicts_with {
        if is_target_active(self, resolved, other) {
          raise GroupConflict(group=a.name, members=[a.name, other])
        }
      }
      for req in a.requires {
        if !is_target_present(self, resolved, req) {
          raise MissingGroup(group=a.name, candidates=[req])
        }
      }
    }
  }
}

///|
/// Validate resolved option values against allowed choice sets, raising
/// `InvalidValue` on the first disallowed value.
pub fn Spec::validate_choices(
  self : Spec,
  resolved : Resolved,
  choices : Map[String, Array[String]],
) -> Unit raise Refused {
  let _ = self
  for key, allowed in choices {
    for v in resolved.get_strings(key) {
      if !allowed.contains(v) {
        let hint = match suggest(v[:], allowed[:]) {
          Some(s) => " (did you mean '\{s}'?)"
          None => ""
        }
        raise InvalidValue(key~, expected=allowed.join("|") + hint, got=v)
      }
    }
  }
}
