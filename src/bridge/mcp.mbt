// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Parsed representation of a `skill://` MCP resource URI.
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) enum SkillUri {
  /// Primary skill document: `skill://{name}/SKILL.md` (or `skill.md`).
  Document(name~ : String, file~ : String)
  /// Bundled tier-3 resource: `skill://{name}/resources/{path}`.
  Resource(name~ : String, rel_path~ : String)
}

///|
pub extend SkillUri with Eq::{equal, not_equal}

///|
pub extend SkillUri with @debug.Debug::{to_repr}

///|
pub extend SkillUri with @json.ToJson::{to_json}

///|
pub extend SkillUri with @json.FromJson::{from_json}

///|
/// Parse a `skill://` URI into a typed [`SkillUri`].
///
/// Rejects URIs with empty skill names, missing segments, or unknown schemes.
/// Note that path-traversal defense for `Resource.rel_path` is enforced by
/// [`resolve_skill_uri`] via `@moonglob.jail_resolve`.
pub fn parse_skill_uri(uri : StringView) -> SkillUri? {
  let raw = uri.trim()
  if !raw.has_prefix("skill://") {
    return None
  }
  let rest = raw[8:]
  match rest.find("/") {
    None => None
    Some(slash) => {
      let name = rest[:slash].trim().to_owned()
      let tail = rest[slash + 1:].trim().to_owned()
      if name == "" || tail == "" {
        return None
      }
      if tail == "SKILL.md" || tail == "skill.md" {
        Some(Document(name~, file=tail))
      } else if tail.has_prefix("resources/") {
        let rel = tail[10:].to_owned()
        if rel == "" {
          None
        } else {
          Some(Resource(name~, rel_path=rel))
        }
      } else {
        None
      }
    }
  }
}

///|
/// Project a skill into a standard MCP `Resource` JSON descriptor.
pub fn to_resource_json(skill : @spec.Skill) -> Json {
  skill.to_descriptor_json()
}

///|
/// Project a skill into a standard MCP `Prompt` JSON descriptor.
pub fn to_prompt_json(skill : @spec.Skill) -> Json {
  let args : Array[Json] = [
    Json::object({
      "name": Json::string("task"),
      "description": Json::string(
        "Task to perform with the \{skill.name} skill.",
      ),
      "required": Json::boolean(false),
    }),
  ]
  Json::object({
    "name": Json::string(skill.name),
    "title": Json::string(skill.name),
    "description": Json::string(skill.description),
    "arguments": Json::array(args),
  })
}

///|
/// Project a skill into an RFC 6570 MCP `ResourceTemplate` JSON descriptor
/// matching `skill://{name}/resources/{+path}`.
pub fn to_resource_template_json(skill : @spec.Skill) -> Json {
  Json::object({
    "uriTemplate": Json::string("skill://\{skill.name}/resources/{+path}"),
    "name": Json::string("\{skill.name}-resources"),
    "title": Json::string("\{skill.name} resources"),
    "description": Json::string(
      "Bundled references, scripts, and assets for skill \{skill.name}.",
    ),
    "mimeType": Json::string("application/octet-stream"),
  })
}

///|
/// Resolve a `skill://` URI against `catalog` and `source`.
///
/// Primary document URIs hydrate tier 2 via `catalog.activate`; resource URIs
/// enforce `@moonglob` jail sandboxing and `max_bytes` limits.
pub async fn resolve_skill_uri(
  source : &@spec.Source,
  catalog : @spec.SkillCatalog,
  uri : StringView,
  max_bytes~ : Int32 = 262144,
) -> (String, Bytes) raise @spec.ResourceError {
  let parsed = match parse_skill_uri(uri) {
    Some(u) => u
    None => raise @spec.ResourceError::OutsideRoot(uri.to_owned())
  }
  match parsed {
    Document(name~, file~) => {
      let skill = match
        (catalog.activate(source, name) catch {
          _ => raise @spec.ResourceError::NotFound(uri.to_owned())
        }) {
        Some(s) => s
        None => raise @spec.ResourceError::NotFound(name)
      }
      let doc_path = skill.resolve(file)
      match doc_path {
        None => raise @spec.ResourceError::OutsideRoot(file)
        Some(_) => {
          let bytes = @spec.try_read(source, skill.location()) catch {
            _ => None
          }
          match bytes {
            Some(data) => {
              if data.length() > max_bytes {
                raise @spec.ResourceError::TooLarge(data.length(), max_bytes)
              }
              ("text/markdown", data)
            }
            None => raise @spec.ResourceError::NotFound(uri.to_owned())
          }
        }
      }
    }
    Resource(name~, rel_path~) => {
      let data = catalog.open_resource(source, name, rel_path~, max_bytes~)
      (guess_mime(rel_path), data)
    }
  }
}

///|
fn guess_mime(path : StringView) -> String {
  if path.has_suffix(".md") {
    "text/markdown"
  } else if path.has_suffix(".json") {
    "application/json"
  } else if path.has_suffix(".yaml") || path.has_suffix(".yml") {
    "application/yaml"
  } else if path.has_suffix(".txt") {
    "text/plain"
  } else if path.has_suffix(".svg") {
    "image/svg+xml"
  } else if path.has_suffix(".png") {
    "image/png"
  } else {
    "application/octet-stream"
  }
}
