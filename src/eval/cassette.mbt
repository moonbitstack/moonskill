// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A single deterministic offline regression test case for skill routing,
/// token budgeting, and permission enforcement.
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) struct CassetteCase {
  /// Human-readable test name.
  name : String
  /// User query passed to the router.
  query : String
  /// Expected skill names that must appear in the top-K routed results.
  expected_top : Array[String]
  /// Maximum tier-1 token budget allowed for the routed set.
  max_tokens : Int32
  /// Tool requests that must be denied by the top matched skill's manifest.
  forbidden_tools : Array[String]
}

///|
pub extend CassetteCase with Eq::{equal, not_equal}

///|
pub extend CassetteCase with @debug.Debug::{to_repr}

///|
pub extend CassetteCase with @json.ToJson::{to_json}

///|
pub extend CassetteCase with @json.FromJson::{from_json}

///|
/// Verdict for a single [`CassetteCase`].
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) struct CassetteResult {
  name : String
  passed : Bool
  routed : Array[String]
  tokens_used : Int32
  failures : Array[String]
}

///|
pub extend CassetteResult with Eq::{equal, not_equal}

///|
pub extend CassetteResult with @debug.Debug::{to_repr}

///|
pub extend CassetteResult with @json.ToJson::{to_json}

///|
pub extend CassetteResult with @json.FromJson::{from_json}

///|
/// Aggregated report produced by running a [`SkillCassette`].
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) struct CassetteReport {
  total : Int32
  passed : Int32
  failed : Int32
  results : Array[CassetteResult]
}

///|
pub extend CassetteReport with Eq::{equal, not_equal}

///|
pub extend CassetteReport with @debug.Debug::{to_repr}

///|
pub extend CassetteReport with @json.ToJson::{to_json}

///|
pub extend CassetteReport with @json.FromJson::{from_json}

///|
/// Whether every cassette case passed.
pub fn CassetteReport::all_passed(self : CassetteReport) -> Bool {
  self.failed == 0
}

///|
/// Pure-memory deterministic regression cassette of routing & security cases.
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) struct SkillCassette {
  cases : Array[CassetteCase]
}

///|
pub extend SkillCassette with Eq::{equal, not_equal}

///|
pub extend SkillCassette with @debug.Debug::{to_repr}

///|
pub extend SkillCassette with @json.ToJson::{to_json}

///|
pub extend SkillCassette with @json.FromJson::{from_json}

///|
/// Create a `SkillCassette` from a list of test cases.
pub fn SkillCassette::new(cases : Array[CassetteCase]) -> SkillCassette {
  { cases, }
}

///|
/// Zero-network replay harness executing [`SkillCassette`] cases on all four
/// MoonBit targets with deterministic BM25+ (and optional semantic) routing.
pub struct SkillHarness {
  router : @router.SkillRouter
  top_k : Int32
}

///|
/// Construct a harness over `skills`.
pub fn SkillHarness::new(
  skills : ArrayView[@spec.Skill],
  top_k~ : Int32 = 5,
  embedder? : &@router.SkillEmbedder,
) -> SkillHarness {
  { router: @router.SkillRouter::new(skills, embedder?), top_k, }
}

///|
/// Run all cases in `cassette` and return a structured [`CassetteReport`].
pub fn SkillHarness::run(
  self : SkillHarness,
  cassette : SkillCassette,
) -> CassetteReport {
  let results : Array[CassetteResult] = []
  let mut passed_count = 0
  let mut failed_count = 0
  for tc in cassette.cases {
    let hits = if tc.max_tokens > 0 {
      self.router.route_within_budget(
        tc.query,
        max_tokens=tc.max_tokens,
        top_k=self.top_k,
      )
    } else {
      self.router.route(tc.query, top_k=self.top_k)
    }
    let routed : Array[String] = []
    let mut tokens_used = 0
    for hit in hits {
      routed.push(hit.0.name)
      tokens_used = tokens_used + @router.skill_meta_tokens(hit.0)
    }
    let failures : Array[String] = []
    for want in tc.expected_top {
      if !routed.contains(want) {
        failures.push("expected '\{want}' in top-\{self.top_k} routed skills")
      }
    }
    if tc.max_tokens > 0 && tokens_used > tc.max_tokens {
      failures.push(
        "tier-1 tokens \{tokens_used} exceeded budget \{tc.max_tokens}",
      )
    }
    if tc.forbidden_tools.length() > 0 && hits.length() > 0 {
      let manifest = hits[0].0.permissions()
      for tool in tc.forbidden_tools {
        match manifest.check_tool(tool) {
          Allow =>
            failures.push(
              "forbidden tool '\{tool}' was allowed by '\{hits[0].0.name}'",
            )
          Deny(_) => ()
        }
      }
    }
    let ok = failures.length() == 0
    if ok {
      passed_count = passed_count + 1
    } else {
      failed_count = failed_count + 1
    }
    results.push({ name: tc.name, passed: ok, routed, tokens_used, failures, })
  }
  {
    total: cassette.cases.length(),
    passed: passed_count,
    failed: failed_count,
    results,
  }
}
