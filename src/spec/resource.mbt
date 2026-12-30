// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Read a tier-3 resource inside `skill` through `source`, enforcing root
/// sandboxing via [`Skill::resolve`] (`@moonglob.jail_resolve`) and a byte budget.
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
/// Verify every bundled resource link in `skill.body` (extracted via `@moonmd`
/// AST so fenced code examples are ignored) resolves inside the skill root and
/// exists in `source`.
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
