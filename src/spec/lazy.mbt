// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Telemetry summary for lazy progressive disclosure overhead.
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) struct CatalogStats {
  /// Number of skills indexed at tier 1.
  skill_count : Int32
  /// Number of skills hydrated to tier 2.
  activated_count : Int32
  /// Total header bytes decoded during tier-1 discovery.
  header_bytes_read : Int32
  /// Total full document bytes hydrated during tier-2 activation.
  body_bytes_read : Int32
  /// Total resource bytes read at tier 3.
  resource_bytes_read : Int32
}

///|
pub extend CatalogStats with Eq::{equal, not_equal}

///|
pub extend CatalogStats with @debug.Debug::{to_repr}

///|
pub extend CatalogStats with @json.ToJson::{to_json}

///|
pub extend CatalogStats with @json.FromJson::{from_json}

///|
/// A lazily loaded skill entry: tier-1 [`SkillMeta`] is immediately resident,
/// while the tier-2 [`Skill`] body is hydrated on demand and cached.
pub struct LazySkill {
  meta : SkillMeta
  mut body_cache : Skill?
  mut body_bytes : Int32
}

///|
/// Lightweight tier-1 metadata without triggering tier-2 hydration.
pub fn LazySkill::meta(self : LazySkill) -> SkillMeta {
  self.meta
}

///|
/// Whether tier-2 body hydration has already occurred.
pub fn LazySkill::is_activated(self : LazySkill) -> Bool {
  self.body_cache is Some(_)
}

///|
/// Hydrate and cache the full tier-2 [`Skill`] from `source`.
pub async fn LazySkill::activate(self : LazySkill, source : &Source) -> Skill {
  match self.body_cache {
    Some(cached) => cached
    None => {
      let (document, bytes) = read_document_bytes(source, self.meta.root)
      let text = decode_utf8(bytes)
      let skill = parse(text, root=self.meta.root)
      let hydrated = { ..skill, document, }
      self.body_bytes = bytes.length()
      self.body_cache = Some(hydrated)
      hydrated
    }
  }
}

///|
/// Hydrate tier 2 if needed and return only the named Markdown AST section.
pub async fn LazySkill::activate_section(
  self : LazySkill,
  source : &Source,
  heading : StringView,
) -> String? {
  let skill = self.activate(source)
  skill.section(heading)
}

///|
/// Lazy three-tier progressive disclosure catalog backed by a [`Source`].
///
/// Tier 1 (`discover_catalog`) parses only frontmatter prefixes (bounded by
/// `header_max_bytes`, zero Markdown body allocation). Tier 2 (`activate` /
/// `activate_section`) hydrates bodies on demand. Tier 3 (`open_resource`)
/// reads bundled assets inside `@moonglob` jail sandboxing.
pub struct SkillCatalog {
  entries : Array[LazySkill]
  index : Map[String, Int32]
  header_bytes_read : Int32
  mut resource_bytes_read : Int32
}

///|
/// Discover skills lazily: decode only the frontmatter prefix of each skill
/// document up to `header_max_bytes` (default 4096 bytes).
pub async fn discover_catalog(
  source : &Source,
  header_max_bytes~ : Int32 = 4096,
) -> SkillCatalog {
  let cap = if header_max_bytes < 64 { 64 } else { header_max_bytes }
  let roots = source.list()
  let entries : Array[LazySkill] = []
  let index : Map[String, Int32] = Map([])
  let mut header_bytes_read = 0
  for root in roots {
    let (document, bytes) = read_document_bytes(source, root)
    let prefix_len = match header_prefix_end(bytes[:], cap) {
      Some(end) => end
      None => bytes.length()
    }
    let slice_len = if prefix_len < cap { prefix_len } else { cap }
    let header_bytes = if slice_len == bytes.length() {
      bytes
    } else {
      bytes[:slice_len].to_owned()
    }
    let header_text = decode_utf8(header_bytes)
    let meta = parse_meta(header_text, root~, document~)
    header_bytes_read = header_bytes_read + header_bytes.length()
    let pos = entries.length()
    entries.push({ meta, body_cache: None, body_bytes: 0, })
    if meta.name != "" {
      index[meta.name] = pos
    }
  }
  { entries, index, header_bytes_read, resource_bytes_read: 0, }
}

///|
/// Number of indexed skills.
pub fn SkillCatalog::length(self : SkillCatalog) -> Int32 {
  self.entries.length()
}

///|
/// Return all tier-1 [`SkillMeta`] entries in deterministic order.
pub fn SkillCatalog::metas(self : SkillCatalog) -> Array[SkillMeta] {
  self.entries.map(e => e.meta)
}

///|
/// Look up a [`LazySkill`] entry by skill name.
pub fn SkillCatalog::get(self : SkillCatalog, name : StringView) -> LazySkill? {
  match self.index.get(name.to_owned()) {
    Some(idx) => Some(self.entries[idx])
    None => None
  }
}

///|
/// Activate tier 2 for the named skill and return the full [`Skill`].
pub async fn SkillCatalog::activate(
  self : SkillCatalog,
  source : &Source,
  name : StringView,
) -> Skill? {
  match self.get(name) {
    Some(entry) => Some(entry.activate(source))
    None => None
  }
}

///|
/// Activate tier 2 for the named skill and return a specific AST section.
pub async fn SkillCatalog::activate_section(
  self : SkillCatalog,
  source : &Source,
  name : StringView,
  heading : StringView,
) -> String? {
  match self.get(name) {
    Some(entry) => entry.activate_section(source, heading)
    None => None
  }
}

///|
/// Read a tier-3 bundled resource inside the named skill with jail sandboxing.
pub async fn SkillCatalog::open_resource(
  self : SkillCatalog,
  source : &Source,
  name : StringView,
  rel_path~ : StringView,
  max_bytes~ : Int32 = 262144,
) -> Bytes raise ResourceError {
  let entry = match self.get(name) {
    Some(e) => e
    None => raise ResourceError::NotFound(name.to_owned())
  }
  let skill = Skill::from_meta(entry.meta, "")
  let data = read_resource(source, skill, rel_path~, max_bytes~)
  self.resource_bytes_read = self.resource_bytes_read + data.length()
  data
}

///|
/// Current disclosure telemetry counters.
pub fn SkillCatalog::stats(self : SkillCatalog) -> CatalogStats {
  let mut activated = 0
  let mut body_bytes = 0
  for entry in self.entries {
    if entry.is_activated() {
      activated = activated + 1
      body_bytes = body_bytes + entry.body_bytes
    }
  }
  {
    skill_count: self.entries.length(),
    activated_count: activated,
    header_bytes_read: self.header_bytes_read,
    body_bytes_read: body_bytes,
    resource_bytes_read: self.resource_bytes_read,
  }
}

///|
/// Render the tier-1 `<available_skills>` prompt block without hydrating bodies.
pub fn SkillCatalog::prompt(self : SkillCatalog) -> String {
  prompt_meta(self.metas())
}

///|
/// Eagerly hydrate all skills in the catalog.
pub async fn SkillCatalog::load_all(
  self : SkillCatalog,
  source : &Source,
) -> Array[Skill] {
  let out : Array[Skill] = []
  for entry in self.entries {
    out.push(entry.activate(source))
  }
  out
}
