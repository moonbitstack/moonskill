// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Severity level for static linter findings.
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) enum LintSeverity {
  Warning
  Error
}

///|
pub extend LintSeverity with Eq::{equal, not_equal}

///|
pub extend LintSeverity with @debug.Debug::{to_repr}

///|
pub extend LintSeverity with @json.ToJson::{to_json}

///|
pub extend LintSeverity with @json.FromJson::{from_json}

///|
/// Actionable diagnostic emitted by [`SkillValidator`].
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) struct LintIssue {
  severity : LintSeverity
  code : String
  skill : String
  message : String
}

///|
pub extend LintIssue with Eq::{equal, not_equal}

///|
pub extend LintIssue with @debug.Debug::{to_repr}

///|
pub extend LintIssue with @json.ToJson::{to_json}

///|
pub extend LintIssue with @json.FromJson::{from_json}

///|
/// Deep static linter for single skills and multi-skill workspaces.
///
/// Beyond frontmatter format checks, catches:
/// - tier-2 body token bloat exceeding `limits.max_body_tokens`
/// - excessive bundled link count exceeding `limits.max_refs`
/// - Markdown heading level skips (e.g. H1 -> H3)
/// - fenced shell commands referencing tools denied by `PermissionManifest`
/// - description overlap collisions across skills in the same workspace
pub struct SkillValidator {
  limits : @spec.Limits
  collision_threshold : Double
}

///|
/// Create a `SkillValidator` with optional custom limits and collision
/// Jaccard similarity threshold (default `0.65`).
pub fn SkillValidator::new(
  limits~ : @spec.Limits = @spec.limits,
  collision_threshold~ : Double = 0.65,
) -> SkillValidator {
  { limits, collision_threshold, }
}

///|
/// Run deep static lint checks against a single skill.
pub fn SkillValidator::lint_skill(
  self : SkillValidator,
  skill : @spec.Skill,
) -> Array[LintIssue] {
  let issues : Array[LintIssue] = []
  let spec_faults = @spec.validate(skill, limits=self.limits)
  for fault in spec_faults {
    issues.push({
      severity: Error,
      code: fault.kind(),
      skill: skill.name,
      message: fault.message(),
    })
  }
  let body_tokens = @router.estimate_tokens(skill.body)
  if body_tokens > self.limits.max_body_tokens {
    issues.push({
      severity: Warning,
      code: "body-token-budget",
      skill: skill.name,
      message: "Body estimated at \{body_tokens} tokens exceeds soft budget \{self.limits.max_body_tokens}",
    })
  }
  let refs = @spec.extract_refs(skill.body)
  if refs.length() > self.limits.max_refs {
    issues.push({
      severity: Warning,
      code: "too-many-refs",
      skill: skill.name,
      message: "Skill declares \{refs.length()} resource links (recommended <= \{self.limits.max_refs})",
    })
  }
  for jump in @spec.detect_heading_jumps(skill.body) {
    issues.push({
      severity: Warning,
      code: "heading-jump",
      skill: skill.name,
      message: "Heading '\{jump.title}' skips from h\{jump.from_level} to h\{jump.to_level}",
    })
  }
  // Cross-check fenced shell invocations against PermissionManifest when
  // allowed-tools is explicitly declared.
  let manifest = skill.permissions()
  if manifest.allowed_tools.length() > 0 {
    for tool_call in @spec.extract_fenced_tools(skill.body) {
      match manifest.check_tool(tool_call) {
        Allow => ()
        Deny(reason) =>
          issues.push({
            severity: Warning,
            code: "tool-not-permitted",
            skill: skill.name,
            message: "Fenced code invokes '\{tool_call}' which is not permitted: \{reason}",
          })
      }
    }
  }
  issues
}

///|
/// Lint every skill in `skills` and report cross-skill description collisions.
pub fn SkillValidator::lint_workspace(
  self : SkillValidator,
  skills : ArrayView[@spec.Skill],
) -> Array[LintIssue] {
  let issues : Array[LintIssue] = []
  let token_sets : Array[Map[String, Bool]] = []
  for skill in skills {
    for item in self.lint_skill(skill) {
      issues.push(item)
    }
    let set : Map[String, Bool] = Map([])
    for tok in @router.tokenize(skill.description) {
      if tok.char_length() >= 2 {
        set[tok] = true
      }
    }
    token_sets.push(set)
  }
  let n = skills.length()
  for i = 0; i < n; i = i + 1 {
    for j = i + 1; j < n; j = j + 1 {
      let sim = jaccard(token_sets[i], token_sets[j])
      if sim >= self.collision_threshold {
        let a = skills[i].name
        let b = skills[j].name
        let pct = (sim * 100.0).to_int()
        issues.push({
          severity: Warning,
          code: "description-collision",
          skill: a,
          message: "Description overlaps \{pct}% with skill '\{b}' (routing ambiguity risk)",
        })
      }
    }
  }
  issues
}

///|
fn jaccard(a : Map[String, Bool], b : Map[String, Bool]) -> Double {
  if a.length() == 0 && b.length() == 0 {
    return 0.0
  }
  let mut inter = 0
  let mut union = a.length()
  for k, _ in b {
    if a.contains(k) {
      inter = inter + 1
    } else {
      union = union + 1
    }
  }
  if union == 0 {
    0.0
  } else {
    inter.to_double() / union.to_double()
  }
}
