// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Failure when loading a tier-3 bundled skill resource.
#derive(Eq, @debug.Debug)
pub(all) suberror ResourceError {
  /// The requested relative path escapes the skill root or is not relative.
  OutsideRoot(String)
  /// The resource exceeds the caller's byte budget.
  TooLarge(Int32, Int32)
  /// The resource could not be read from the source.
  NotFound(String)
}

///|
pub impl Show for ResourceError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend ResourceError with Eq::{not_equal, equal}

///|
pub extend ResourceError with @debug.Debug::{to_repr}

///|
pub extend ResourceError with Show::{to_string, output}

///|
/// Human-readable message for a [`ResourceError`].
pub fn ResourceError::message(self : ResourceError) -> String {
  match self {
    OutsideRoot(path) => "Resource path escapes skill root: \{path}"
    TooLarge(got, limit) =>
      "Resource exceeds byte budget (\{got} > \{limit} bytes)"
    NotFound(path) => "Resource not found: \{path}"
  }
}

///|
/// Read a tier-3 resource inside `skill` through `source`, enforcing root
/// sandboxing via [`Skill::resolve`] and a maximum byte budget.
pub async fn read_resource(
  source : &Source,
  skill : Skill,
  rel_path~ : StringView,
  max_bytes~ : Int32 = 262144,
) -> Bytes raise ResourceError {
  let resolved = match skill.resolve(rel_path) {
    Some(p) => p
    None => raise ResourceError::OutsideRoot(rel_path.to_owned())
  }
  let bytes = try_read(source, resolved) catch { _ => None }
  match bytes {
    None => raise ResourceError::NotFound(rel_path.to_owned())
    Some(data) => {
      if data.length() > max_bytes {
        raise ResourceError::TooLarge(data.length(), max_bytes)
      }
      data
    }
  }
}

///|
/// Extract relative Markdown link targets pointing at bundled skill folders
/// (`references/`, `scripts/`, or `assets/`). External URLs and anchors are
/// ignored.
pub fn extract_refs(body : StringView) -> Array[String] {
  let text = body.to_owned()
  let out : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  let n = text.length()
  let mut i = 0
  while i < n {
    if text[i] == ']' && i + 1 < n && text[i + 1] == '(' {
      let start = i + 2
      let mut end = start
      while end < n && text[end] != ')' && text[end] != ' ' && text[end] != '\n' {
        end = end + 1
      }
      if end > start {
        let raw = text[start:end].trim().to_owned()
        let cleaned = match raw.find("#") {
          Some(idx) => raw[:idx].to_owned()
          None => raw
        }
        if is_bundle_ref(cleaned) && !seen.contains(cleaned) {
          seen[cleaned] = true
          out.push(cleaned)
        }
      }
      i = end + 1
    } else {
      i = i + 1
    }
  }
  out
}

///|
fn is_bundle_ref(path : String) -> Bool {
  if path == "" ||
    path.has_prefix("http://") ||
    path.has_prefix("https://") ||
    path.has_prefix("mailto:") ||
    path.has_prefix("#") {
    return false
  }
  path.has_prefix("references/") ||
  path.has_prefix("scripts/") ||
  path.has_prefix("assets/") ||
  path.has_prefix("./references/") ||
  path.has_prefix("./scripts/") ||
  path.has_prefix("./assets/") ||
  path.has_prefix("../")
}

///|
/// Verify every bundled resource link in `skill.body` resolves inside the
/// skill root and exists in `source`. Returns a list of missing or escaping
/// reference strings; empty means the bundle is complete.
pub async fn validate_bundle(source : &Source, skill : Skill) -> Array[String] {
  let broken : Array[String] = []
  for r in extract_refs(skill.body) {
    match skill.resolve(r) {
      None => broken.push(r)
      Some(path) =>
        match (try_read(source, path) catch { _ => None }) {
          Some(_) => ()
          None => broken.push(r)
        }
    }
  }
  broken
}
