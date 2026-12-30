// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Lightweight tier-1 metadata carrier for a skill directory (no body text).
///
/// Designed for large catalogs (100-1000+ skills) where scanning only the
/// YAML frontmatter prefix avoids allocating megabytes of Markdown bodies
/// until a skill is explicitly activated.
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) struct SkillMeta {
  /// The `name` field, trimmed.
  name : String
  /// The `description` field, trimmed.
  description : String
  /// The full parsed frontmatter mapping.
  meta : Map[String, Json]
  /// The skill directory root path.
  root : String
  /// Document filename inside `root` (`SKILL.md` or `skill.md`).
  document : String
}

///|
pub extend SkillMeta with Eq::{equal, not_equal}

///|
pub extend SkillMeta with @debug.Debug::{to_repr}

///|
pub extend SkillMeta with @json.ToJson::{to_json}

///|
pub extend SkillMeta with @json.FromJson::{from_json}

///|
/// One-line tier-1 summary (`name: description`).
pub fn SkillMeta::summary(self : SkillMeta) -> String {
  if self.description == "" {
    self.name
  } else if self.name == "" {
    self.description
  } else {
    "\{self.name}: \{self.description}"
  }
}

///|
/// Full path of the skill document inside its root.
pub fn SkillMeta::location(self : SkillMeta) -> String {
  if self.root == "" {
    self.document
  } else {
    join_path(self.root, self.document)
  }
}

///|
/// Optional `license` field.
pub fn SkillMeta::license(self : SkillMeta) -> String? {
  text_of_map(self.meta, "license")
}

///|
/// Optional `compatibility` field.
pub fn SkillMeta::compatibility(self : SkillMeta) -> String? {
  text_of_map(self.meta, "compatibility")
}

///|
/// Optional experimental `allowed-tools` field.
pub fn SkillMeta::allowed_tools(self : SkillMeta) -> String? {
  text_of_map(self.meta, "allowed-tools")
}

///|
/// Optional `metadata` mapping coerced to string values.
pub fn SkillMeta::metadata(self : SkillMeta) -> Map[String, String]? {
  metadata_of_map(self.meta)
}

///|
/// Parsed capability permission manifest derived from frontmatter.
pub fn SkillMeta::permissions(self : SkillMeta) -> PermissionManifest {
  parse_manifest(self.meta)
}

///|
/// Resolve a tier-3 relative path inside `self.root` using `@moonglob` jail.
pub fn SkillMeta::resolve(self : SkillMeta, path : StringView) -> String? {
  resolve_in_root(self.root, path)
}

///|
/// Full skill document: frontmatter metadata, Markdown body, and root location.
///
/// The three tiers of progressive disclosure map directly to:
/// - Tier 1: [`Skill::meta_only`] / [`Skill::summary`]
/// - Tier 2: `body` (or AST sections via [`extract_sections`])
/// - Tier 3: bundled files resolved via [`Skill::resolve`]
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) struct Skill {
  /// The `name` field, trimmed.
  name : String
  /// The `description` field, trimmed.
  description : String
  /// The Markdown after the frontmatter, trimmed at both ends.
  body : String
  /// The whole frontmatter mapping.
  meta : Map[String, Json]
  /// The skill directory path, or empty when parsed without a directory.
  root : String
  /// Document filename inside `root` (`SKILL.md` or `skill.md`).
  document : String
}

///|
pub extend Skill with Eq::{equal, not_equal}

///|
pub extend Skill with @debug.Debug::{to_repr}

///|
pub extend Skill with @json.ToJson::{to_json}

///|
pub extend Skill with @json.FromJson::{from_json}

///|
/// Project a full `Skill` down to its lightweight tier-1 [`SkillMeta`].
pub fn Skill::meta_only(self : Skill) -> SkillMeta {
  {
    name: self.name,
    description: self.description,
    meta: self.meta,
    root: self.root,
    document: self.document,
  }
}

///|
/// Build a full `Skill` from tier-1 metadata and a Markdown body.
pub fn Skill::from_meta(meta : SkillMeta, body : String) -> Skill {
  {
    name: meta.name,
    description: meta.description,
    body,
    meta: meta.meta,
    root: meta.root,
    document: meta.document,
  }
}

///|
/// The metadata tier summary line (`name: description`).
pub fn Skill::summary(self : Skill) -> String {
  if self.description == "" {
    self.name
  } else if self.name == "" {
    self.description
  } else {
    "\{self.name}: \{self.description}"
  }
}

///|
/// The path of the document inside its skill directory.
pub fn Skill::location(self : Skill) -> String {
  if self.root == "" {
    self.document
  } else {
    join_path(self.root, self.document)
  }
}

///|
/// The `license` field, or `None` when absent or not text.
pub fn Skill::license(self : Skill) -> String? {
  text_of_map(self.meta, "license")
}

///|
/// The `compatibility` field, or `None` when absent or not text.
pub fn Skill::compatibility(self : Skill) -> String? {
  text_of_map(self.meta, "compatibility")
}

///|
/// The experimental `allowed-tools` field, or `None`.
pub fn Skill::allowed_tools(self : Skill) -> String? {
  text_of_map(self.meta, "allowed-tools")
}

///|
/// The `metadata` mapping as string-to-string pairs, or `None` when absent.
pub fn Skill::metadata(self : Skill) -> Map[String, String]? {
  metadata_of_map(self.meta)
}

///|
/// Parsed capability permission manifest derived from frontmatter.
pub fn Skill::permissions(self : Skill) -> PermissionManifest {
  parse_manifest(self.meta)
}

///|
/// Resolve a tier-3 relative file path inside `self.root`.
///
/// Uses `@moonglob.jail_resolve` to guarantee the resolved path cannot escape
/// the skill root via `..`, backslashes, absolute paths, or URI schemes.
pub fn Skill::resolve(self : Skill, path : StringView) -> String? {
  resolve_in_root(self.root, path)
}

///|
/// Extract structured Markdown sections from `self.body` using `@moonmd` AST.
pub fn Skill::sections(self : Skill) -> Array[SectionInfo] {
  extract_sections(self.body)
}

///|
/// Extract a single section body by heading title (case-insensitive).
pub fn Skill::section(self : Skill, heading : StringView) -> String? {
  extract_section(self.body, heading)
}

///|
fn text_of_map(meta : Map[String, Json], key : String) -> String? {
  match meta.get(key) {
    Some(String(text)) => Some(text)
    _ => None
  }
}

///|
fn metadata_of_map(meta : Map[String, Json]) -> Map[String, String]? {
  guard meta.get("metadata") is Some(Object(fields)) else { return None }
  let out : Map[String, String] = Map([])
  for key, value in fields {
    if value is String(text) {
      out[key] = text
    }
  }
  Some(out)
}

///|
/// Resolve a relative resource path inside `root` with `@moonglob` jail checks.
pub fn resolve_in_root(root : StringView, path : StringView) -> String? {
  let raw = path.trim()
  if raw == "" || raw.has_prefix("/") || raw.has_prefix("\\") {
    return None
  }
  let normalized = raw.replace_all(old="\\", new="/")
  for segment in normalized.split("/") {
    if segment == ".." || segment.contains(":") {
      return None
    }
  }
  let jail_base : StringView = if root == "" { "." } else { root }
  let jailed = @moonglob.jail_resolve(jail_base, normalized) catch {
    _ => return None
  }
  if root == "" {
    if jailed.has_prefix("./") {
      Some(jailed[2:].to_owned())
    } else if jailed == "." {
      None
    } else {
      Some(jailed)
    }
  } else {
    let base_clean = strip_trailing_slashes(root)
    if jailed == base_clean {
      None
    } else {
      Some(jailed)
    }
  }
}

///|
fn strip_trailing_slashes(path : StringView) -> String {
  let text = path.to_owned()
  let mut end = text.length()
  while end > 0 && (text[end - 1] == '/' || text[end - 1] == '\\') {
    end = end - 1
  }
  if end == 0 {
    if text.length() > 0 {
      "/"
    } else {
      ""
    }
  } else {
    text[:end].to_owned()
  }
}

///|
/// Join `a` and `b` with a single `/` separator.
pub fn join_path(a : StringView, b : StringView) -> String {
  let head = a.to_owned()
  let mut end = head.length()
  while end > 0 && (head[end - 1] == '/' || head[end - 1] == '\\') {
    end = end - 1
  }
  if end == 0 {
    return b.to_owned()
  }
  @moonglob.join_path(head[:end], b) catch {
    _ => "\{head[:end]}/\{b}"
  }
}

///|
/// Last segment of a path.
pub fn base_name(path : StringView) -> String {
  let text = path.to_owned()
  let mut end = text.length()
  while end > 0 && (text[end - 1] == '/' || text[end - 1] == '\\') {
    end = end - 1
  }
  let mut start = end
  while start > 0 && text[start - 1] != '/' && text[start - 1] != '\\' {
    start = start - 1
  }
  text[start:end].to_owned()
}
