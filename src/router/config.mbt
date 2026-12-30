// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Open seam for plugging dense semantic embeddings into [`SkillRouter`].
///
/// Implement this single-method trait to upgrade lexical BM25+ routing to
/// hybrid BM25 + semantic Reciprocal Rank Fusion (RRF) without coupling
/// `moonskill` to any specific LLM provider SDK.
pub(open) trait SkillEmbedder {
  /// Embed `text` into a dense vector.
  fn embed(Self, text : StringView) -> Array[Double]
}

///|
/// Routing configuration following `@moonknob` `Preset < Config < Flat`.
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) struct RouterConfig {
  /// Maximum number of skills to return.
  top_k : Int32
  /// BM25+ term-frequency saturation parameter `k1`.
  k1 : Double
  /// BM25+ document-length normalization parameter `b`.
  b : Double
  /// BM25+ lower-bound delta parameter.
  delta : Double
  /// Reciprocal Rank Fusion constant `k` (standard default: 60).
  rrf_k : Int32
  /// Extra score boost when a query matches a skill's `metadata.triggers`.
  trigger_boost : Double
  /// Exclude skills whose `metadata.tags` match any entry in `exclude_tags`.
  exclude_tags : Array[String]
}

///|
pub extend RouterConfig with Eq::{equal, not_equal}

///|
pub extend RouterConfig with @debug.Debug::{to_repr}

///|
pub extend RouterConfig with @json.ToJson::{to_json}

///|
pub extend RouterConfig with @json.FromJson::{from_json}

///|
pub let default_config : RouterConfig = {
  top_k: 5,
  k1: 1.5,
  b: 0.75,
  delta: 0.5,
  rrf_k: 60,
  trigger_boost: 3.0,
  exclude_tags: [],
}

///|
pub impl Default for RouterConfig with fn default() {
  default_config
}

///|
pub impl @moonknob.Mergeable for RouterConfig with fn merge_into(
  base,
  extra,
  m,
  prefix,
) {
  {
    top_k: m.pick(
      @moonknob.Merge::scoped_name(prefix, "top_k"),
      base.top_k,
      Some(extra.top_k),
    ),
    k1: m.pick(
      @moonknob.Merge::scoped_name(prefix, "k1"),
      base.k1,
      Some(extra.k1),
    ),
    b: m.pick(@moonknob.Merge::scoped_name(prefix, "b"), base.b, Some(extra.b)),
    delta: m.pick(
      @moonknob.Merge::scoped_name(prefix, "delta"),
      base.delta,
      Some(extra.delta),
    ),
    rrf_k: m.pick(
      @moonknob.Merge::scoped_name(prefix, "rrf_k"),
      base.rrf_k,
      Some(extra.rrf_k),
    ),
    trigger_boost: m.pick(
      @moonknob.Merge::scoped_name(prefix, "trigger_boost"),
      base.trigger_boost,
      Some(extra.trigger_boost),
    ),
    exclude_tags: m.pick_list(
      @moonknob.Merge::scoped_name(prefix, "exclude_tags"),
      base.exclude_tags,
      Some(extra.exclude_tags),
    ),
  }
}
