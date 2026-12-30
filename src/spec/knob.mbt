// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Length and budget limits the validator enforces on a skill.
///
/// Follows the `@moonknob` `Preset < Limits < Flat` merge lattice so callers
/// can layer organization presets, record overrides, and flat optional args.
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) struct Limits {
  /// Longest `name`, in characters. Specification default: 64.
  name : Int32
  /// Longest `description`, in characters. Specification default: 1024.
  description : Int32
  /// Longest `compatibility`, in characters. Specification default: 500.
  compatibility : Int32
  /// Soft budget for tier-2 Markdown body tokens (used by linter).
  max_body_tokens : Int32
  /// Maximum bytes allowed per tier-3 resource read.
  max_resource_bytes : Int32
  /// Maximum bundled resource links recommended per skill.
  max_refs : Int32
}

///|
pub extend Limits with Eq::{equal, not_equal}

///|
pub extend Limits with @debug.Debug::{to_repr}

///|
pub extend Limits with @json.ToJson::{to_json}

///|
pub extend Limits with @json.FromJson::{from_json}

///|
/// Default limits matching the Agent Skills specification.
pub let limits : Limits = {
  name: 64,
  description: 1024,
  compatibility: 500,
  max_body_tokens: 4000,
  max_resource_bytes: 262144,
  max_refs: 32,
}

///|
pub impl Default for Limits with fn default() {
  limits
}

///|
pub impl @moonknob.Mergeable for Limits with fn merge_into(
  base,
  extra,
  m,
  prefix,
) {
  {
    name: m.pick(
      @moonknob.Merge::scoped_name(prefix, "name"),
      base.name,
      Some(extra.name),
    ),
    description: m.pick(
      @moonknob.Merge::scoped_name(prefix, "description"),
      base.description,
      Some(extra.description),
    ),
    compatibility: m.pick(
      @moonknob.Merge::scoped_name(prefix, "compatibility"),
      base.compatibility,
      Some(extra.compatibility),
    ),
    max_body_tokens: m.pick(
      @moonknob.Merge::scoped_name(prefix, "max_body_tokens"),
      base.max_body_tokens,
      Some(extra.max_body_tokens),
    ),
    max_resource_bytes: m.pick(
      @moonknob.Merge::scoped_name(prefix, "max_resource_bytes"),
      base.max_resource_bytes,
      Some(extra.max_resource_bytes),
    ),
    max_refs: m.pick(
      @moonknob.Merge::scoped_name(prefix, "max_refs"),
      base.max_refs,
      Some(extra.max_refs),
    ),
  }
}

///|
/// Resolve effective `Limits` with `Preset < config < flat` precedence.
#callsite(autofill(loc))
pub fn Limits::resolve(
  config? : Limits,
  name? : Int32,
  description? : Int32,
  compatibility? : Int32,
  max_body_tokens? : Int32,
  max_resource_bytes? : Int32,
  max_refs? : Int32,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[Limits] = Ignore,
  loc~ : SourceLoc,
) -> Limits {
  let m = @moonknob.Merge::new(wins)
  let base = match config {
    Some(c) => m.combine(limits, c)
    None => limits
  }
  let merged : Limits = {
    name: m.pick("name", base.name, name),
    description: m.pick("description", base.description, description),
    compatibility: m.pick("compatibility", base.compatibility, compatibility),
    max_body_tokens: m.pick(
      "max_body_tokens",
      base.max_body_tokens,
      max_body_tokens,
    ),
    max_resource_bytes: m.pick(
      "max_resource_bytes",
      base.max_resource_bytes,
      max_resource_bytes,
    ),
    max_refs: m.pick("max_refs", base.max_refs, max_refs),
  }
  m.settle(clash, base, merged, "moonskill.Limits", loc~)
}

///|
/// Schema metadata describing `Limits` knobs for docs/env generation.
pub fn limits_schema() -> @moonknob.KnobSchema {
  @moonknob.KnobSchema::new([
    @moonknob.KnobMeta::new(
      "name",
      type_name="Int32",
      default_repr="64",
      doc="Maximum skill name length in characters",
    ),
    @moonknob.KnobMeta::new(
      "description",
      type_name="Int32",
      default_repr="1024",
      doc="Maximum skill description length in characters",
    ),
    @moonknob.KnobMeta::new(
      "compatibility",
      type_name="Int32",
      default_repr="500",
      doc="Maximum compatibility field length in characters",
    ),
    @moonknob.KnobMeta::new(
      "max_body_tokens",
      type_name="Int32",
      default_repr="4000",
      doc="Soft token budget for SKILL.md Markdown body",
    ),
    @moonknob.KnobMeta::new(
      "max_resource_bytes",
      type_name="Int32",
      default_repr="262144",
      doc="Maximum bytes allowed for a single tier-3 resource read",
    ),
    @moonknob.KnobMeta::new(
      "max_refs",
      type_name="Int32",
      default_repr="32",
      doc="Maximum bundled resource links recommended per skill",
    ),
  ])
}
