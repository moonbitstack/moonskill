// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Storage abstraction where skill documents and bundled resources live.
///
/// Implement `list` and `read` for any backing medium (archive, DB, HTTP cache,
/// browser OPFS, or local filesystem) to reuse discovery, lazy progressive
/// disclosure, validation, and sandboxed resource loading unchanged.
pub(open) trait Source {
  /// The skill root directories offered by this source in deterministic order.
  async fn list(Self) -> Array[String]
  /// Raw bytes of `path`.
  async fn read(Self, path : String) -> Bytes
}

///|
/// Deterministic in-memory [`Source`] usable on all four targets.
pub struct MemSource {
  files : Map[String, Bytes]
}

///|
/// Create an empty `MemSource`.
pub fn MemSource::new() -> MemSource {
  { files: Map([]), }
}

///|
/// Create a `MemSource` populated from an existing file map.
pub fn MemSource::of(files : Map[String, Bytes]) -> MemSource {
  let normalized : Map[String, Bytes] = Map([])
  for k, v in files {
    normalized[clean_mem_path(k)] = v
  }
  { files: normalized, }
}

///|
/// Insert or overwrite raw bytes at `path`.
#alias("_[_]=_")
pub fn MemSource::set(self : MemSource, path : String, data : Bytes) -> Unit {
  self.files[clean_mem_path(path)] = data
}

///|
/// Insert or overwrite UTF-8 text at `path`.
pub fn MemSource::set_text(
  self : MemSource,
  path : String,
  text : StringView,
) -> Unit {
  self.files[clean_mem_path(path)] = @utf8.encode(text)
}

///|
/// Read raw bytes at `path` if present.
pub fn MemSource::get(self : MemSource, path : String) -> Bytes? {
  self.files.get(clean_mem_path(path))
}

///|
pub impl Source for MemSource with fn list(self) {
  let seen : Map[String, Bool] = Map([])
  let roots : Array[String] = []
  for path, _ in self.files {
    let base = base_name(path)
    if base == "SKILL.md" || base == "skill.md" {
      let parent = parent_dir(path)
      if !seen.contains(parent) {
        seen[parent] = true
        roots.push(parent)
      }
    }
  }
  roots.sort_by((a, b) => a.lexical_compare(b))
  roots
}

///|
pub impl Source for MemSource with fn read(self, path) {
  match self.files.get(clean_mem_path(path)) {
    Some(bytes) => bytes
    None => raise Refused::NoDocument
  }
}

///|
pub extend MemSource with Source::{list, read}

///|
/// [`Source`] adapter over `&@moonnet/vfs.Fs` with `@moonglob.IgnoreMatcher`
/// filtering (skips `.git`, `_build`, `node_modules` by default).
pub struct VfsSource {
  fs : &@vfs.Fs
  root : String
  ignore : @moonglob.IgnoreMatcher
}

///|
/// Default ignore rules for repository skill trees.
pub fn default_ignore_matcher() -> @moonglob.IgnoreMatcher {
  @moonglob.IgnoreMatcher::parse(".git/\n_build/\nnode_modules/\n") catch {
    _ => @moonglob.IgnoreMatcher::empty()
  }
}

///|
/// Wrap a virtual filesystem rooted at `root`.
pub fn VfsSource::new(
  fs : &@vfs.Fs,
  root~ : String = ".",
  ignore~ : @moonglob.IgnoreMatcher = default_ignore_matcher(),
) -> VfsSource {
  { fs, root, ignore, }
}

///|
pub impl Source for VfsSource with fn list(self) {
  let roots : Array[String] = []
  let stack : Array[String] = [self.root]
  let seen_roots : Map[String, Bool] = Map([])
  while stack.length() > 0 {
    let dir = stack.pop().unwrap()
    let entries = self.fs.list(dir) catch { _ => continue }
    entries.sort_by((a, b) => a.lexical_compare(b))
    let mut has_doc = false
    for entry in entries {
      let full = join_path(dir, entry)
      if self.ignore.is_ignored(full, is_dir=false) ||
        self.ignore.is_ignored(entry, is_dir=false) {
        continue
      }
      if entry == "SKILL.md" || entry == "skill.md" {
        has_doc = true
      } else {
        let meta = self.fs.stat(full) catch { _ => continue }
        if meta.kind == @vfs.Kind::Dir {
          if !self.ignore.is_ignored(full, is_dir=true) &&
            !self.ignore.is_ignored(entry, is_dir=true) {
            stack.push(full)
          }
        }
      }
    }
    if has_doc && !seen_roots.contains(dir) {
      seen_roots[dir] = true
      roots.push(dir)
    }
  }
  roots.sort_by((a, b) => a.lexical_compare(b))
  roots
}

///|
pub impl Source for VfsSource with fn read(self, path) {
  self.fs.read(path) catch {
    _ => raise Refused::NoDocument
  }
}

///|
pub extend VfsSource with Source::{list, read}

///|
/// Discover and eagerly parse every skill offered by `source`.
pub async fn discover(source : &Source) -> Array[Skill] {
  let roots = source.list()
  let skills : Array[Skill] = []
  for root in roots {
    skills.push(load(source, root~))
  }
  skills
}

///|
/// Read and parse a single skill from `source` at `root`.
pub async fn load(source : &Source, root~ : String) -> Skill {
  let (document, bytes) = read_document_bytes(source, root)
  let text = decode_utf8(bytes)
  let skill = parse(text, root~)
  { ..skill, document, }
}

///|
/// Read raw bytes of `SKILL.md` or `skill.md` inside `root`.
pub async fn read_document_bytes(
  source : &Source,
  root : String,
) -> (String, Bytes) {
  match try_read(source, join_path(root, "SKILL.md")) {
    Some(bytes) => ("SKILL.md", bytes)
    None =>
      match try_read(source, join_path(root, "skill.md")) {
        Some(bytes) => ("skill.md", bytes)
        None => raise Refused::NoDocument
      }
  }
}

///|
pub fn decode_utf8(bytes : Bytes) -> String raise Refused {
  @utf8.decode(bytes, ignore_bom=false) catch {
    @utf8.Malformed(rest) =>
      raise Refused::NotUtf8(bytes.length() - rest.length())
  }
}

///|
pub async fn try_read(source : &Source, path : String) -> Bytes? {
  match (Ok(source.read(path)) catch { error => Err(error) }) {
    Ok(bytes) => Some(bytes)
    Err(_) => None
  }
}

///|
fn clean_mem_path(path : StringView) -> String {
  let s = path.trim().replace_all(old="\\", new="/")
  if s.has_prefix("./") {
    s[2:].to_owned()
  } else {
    s.to_owned()
  }
}

///|
fn parent_dir(path : StringView) -> String {
  let text = clean_mem_path(path)
  let mut end = text.length()
  while end > 0 && text[end - 1] == '/' {
    end = end - 1
  }
  let mut start = end
  while start > 0 && text[start - 1] != '/' {
    start = start - 1
  }
  if start == 0 {
    "."
  } else {
    text[:start - 1].to_owned()
  }
}
