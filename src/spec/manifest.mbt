// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Policy verdict returned by capability permission guards.
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) enum Decision {
  Allow
  Deny(String)
}

///|
pub extend Decision with Eq::{equal, not_equal}

///|
pub extend Decision with @debug.Debug::{to_repr}

///|
pub extend Decision with @json.ToJson::{to_json}

///|
pub extend Decision with @json.FromJson::{from_json}

///|
/// Whether a verdict allows the requested capability.
pub fn Decision::is_allowed(self : Decision) -> Bool {
  self is Allow
}

///|
/// Filesystem access mode for a capability rule.
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) enum FsMode {
  ReadOnly
  ReadWrite
}

///|
pub extend FsMode with Eq::{equal, not_equal}

///|
pub extend FsMode with @debug.Debug::{to_repr}

///|
pub extend FsMode with @json.ToJson::{to_json}

///|
pub extend FsMode with @json.FromJson::{from_json}

///|
/// Structured capability permission manifest parsed from `allowed-tools` and
/// optional `metadata` permission declarations (`fs`, `net`, `exec`).
///
/// Follows deny-by-default least-privilege semantics: when a scope is empty,
/// requests in that capability class are denied unless explicitly permitted.
#derive(Eq, @debug.Debug, ToJson, FromJson)
pub(all) struct PermissionManifest {
  /// Allowed tool/MCP patterns (e.g. `Read`, `Bash(git:*)`, `mcp://github/*`).
  allowed_tools : Array[String]
  /// Allowed relative read-only filesystem glob prefixes.
  fs_read : Array[String]
  /// Allowed relative read-write filesystem glob prefixes.
  fs_write : Array[String]
  /// Allowed outbound network hosts/ports (e.g. `api.github.com`, `*.openai.com:443`).
  net_allow : Array[String]
  /// Allowed script runners / interpreters (e.g. `python3`, `node`, `sh`).
  exec_allow : Array[String]
  /// Explicit deny patterns that override any allow rule.
  denied : Array[String]
}

///|
pub extend PermissionManifest with Eq::{equal, not_equal}

///|
pub extend PermissionManifest with @debug.Debug::{to_repr}

///|
pub extend PermissionManifest with @json.ToJson::{to_json}

///|
pub extend PermissionManifest with @json.FromJson::{from_json}

///|
/// Empty least-privilege manifest (denies everything).
pub fn PermissionManifest::empty() -> PermissionManifest {
  {
    allowed_tools: [],
    fs_read: [],
    fs_write: [],
    net_allow: [],
    exec_allow: [],
    denied: [],
  }
}

///|
/// Parse a `PermissionManifest` from a skill frontmatter mapping.
///
/// Reads:
/// - `allowed-tools`: space- or comma-separated patterns (spec field)
/// - `metadata.fs-read` / `metadata.fs-write` / `metadata.net-allow` /
///   `metadata.exec-allow` / `metadata.deny`: comma- or space-separated lists
pub fn parse_manifest(meta : Map[String, Json]) -> PermissionManifest {
  let allowed_tools = match meta.get("allowed-tools") {
    Some(String(raw)) => split_patterns(raw)
    Some(Array(items)) => json_string_list(items)
    _ => []
  }
  let mut fs_read : Array[String] = []
  let mut fs_write : Array[String] = []
  let mut net_allow : Array[String] = []
  let mut exec_allow : Array[String] = []
  let mut denied : Array[String] = []
  match meta.get("metadata") {
    Some(Object(m)) => {
      fs_read = list_from_meta(m, "fs-read")
      fs_write = list_from_meta(m, "fs-write")
      net_allow = list_from_meta(m, "net-allow")
      exec_allow = list_from_meta(m, "exec-allow")
      denied = list_from_meta(m, "deny")
    }
    _ => ()
  }
  { allowed_tools, fs_read, fs_write, net_allow, exec_allow, denied, }
}

///|
/// Check whether invoking `tool` (e.g. `Read`, `Bash(git status)`, `mcp://gh/issue`)
/// is permitted by this manifest. Explicit `denied` rules always win.
pub fn PermissionManifest::check_tool(
  self : PermissionManifest,
  tool : StringView,
) -> Decision {
  let req = tool.trim()
  if req == "" {
    return Deny("empty tool name")
  }
  for pat in self.denied {
    if tool_matches(pat, req) {
      return Deny("tool '\{req}' matched deny rule '\{pat}'")
    }
  }
  for pat in self.allowed_tools {
    if tool_matches(pat, req) {
      return Allow
    }
  }
  Deny("tool '\{req}' is not listed in allowed-tools")
}

///|
/// Check whether accessing `rel_path` in `mode` is permitted inside the
/// `@moonglob` jail rooted at `root`.
pub fn PermissionManifest::check_fs(
  self : PermissionManifest,
  root : StringView,
  rel_path : StringView,
  mode~ : FsMode = ReadOnly,
) -> Decision {
  let clean = match resolve_in_root(root, rel_path) {
    Some(p) => p
    None => return Deny("path '\{rel_path}' escapes skill root")
  }
  let normalized = rel_path.trim().replace_all(old="\\", new="/")
  for pat in self.denied {
    if scope_matches(pat, normalized) || scope_matches(pat, clean) {
      return Deny("path '\{rel_path}' matched deny rule '\{pat}'")
    }
  }
  match mode {
    ReadWrite => {
      for pat in self.fs_write {
        if scope_matches(pat, normalized) {
          return Allow
        }
      }
      Deny("write access denied for '\{rel_path}'")
    }
    ReadOnly => {
      for pat in self.fs_read {
        if scope_matches(pat, normalized) {
          return Allow
        }
      }
      for pat in self.fs_write {
        if scope_matches(pat, normalized) {
          return Allow
        }
      }
      Deny("read access denied for '\{rel_path}'")
    }
  }
}

///|
/// Check whether connecting to `host` (optionally `host:port`) is allowed.
pub fn PermissionManifest::check_net(
  self : PermissionManifest,
  host : StringView,
) -> Decision {
  let target = @moonucd.lower(host.trim().to_owned())
  if target == "" {
    return Deny("empty host")
  }
  for pat in self.denied {
    if host_matches(pat, target) {
      return Deny("host '\{target}' matched deny rule '\{pat}'")
    }
  }
  for pat in self.net_allow {
    if host_matches(pat, target) {
      return Allow
    }
  }
  Deny("host '\{target}' is not in net-allow")
}

///|
/// Check whether running a script with `interpreter` is permitted.
pub fn PermissionManifest::check_exec(
  self : PermissionManifest,
  interpreter : StringView,
) -> Decision {
  let target = @moonucd.lower(interpreter.trim().to_owned())
  if target == "" {
    return Deny("empty interpreter")
  }
  for pat in self.denied {
    if @moonucd.lower(pat) == target || pat == "*" {
      return Deny("interpreter '\{target}' matched deny rule '\{pat}'")
    }
  }
  for pat in self.exec_allow {
    if @moonucd.lower(pat) == target || pat == "*" {
      return Allow
    }
  }
  Deny("interpreter '\{target}' is not in exec-allow")
}

///|
/// Compute the least-privilege intersection of two manifests (`Deny` absorbs).
pub fn PermissionManifest::intersect(
  self : PermissionManifest,
  other : PermissionManifest,
) -> PermissionManifest {
  let denied = dedupe_union(self.denied, other.denied)
  {
    allowed_tools: intersect_exact(self.allowed_tools, other.allowed_tools),
    fs_read: intersect_exact(self.fs_read, other.fs_read),
    fs_write: intersect_exact(self.fs_write, other.fs_write),
    net_allow: intersect_exact(self.net_allow, other.net_allow),
    exec_allow: intersect_exact(self.exec_allow, other.exec_allow),
    denied,
  }
}

///|
/// Match a tool pattern such as `Read`, `Bash(git:*)`, `Bash(git status)`,
/// or `mcp://github/*` against a concrete tool request.
pub fn tool_matches(pattern : StringView, request : StringView) -> Bool {
  let pat = pattern.trim()
  let req = request.trim()
  if pat == "*" || pat == req {
    return true
  }
  // Support `Bash(git:*)` style prefix rules where `:*` matches any args.
  if pat.has_suffix(":*)") && pat.contains("(") && req.has_suffix(")") {
    match (pat.find("("), req.find("(")) {
      (Some(pi), Some(ri)) => {
        let p_head = pat[:pi]
        let r_head = req[:ri]
        if p_head != r_head {
          return false
        }
        let p_inner = pat[pi + 1:pat.length() - 3]
        let r_inner = req[ri + 1:req.length() - 1]
        return r_inner == p_inner ||
          r_inner.has_prefix(p_inner.to_owned() + " ") ||
          r_inner.has_prefix(p_inner.to_owned() + ":")
      }
      _ => ()
    }
  }
  // Support `mcp://github/*` or simple trailing-wildcard prefix patterns.
  if pat.has_suffix("*") && !pat[:pat.length() - 1].contains("*") {
    let prefix = pat[:pat.length() - 1]
    if req.has_prefix(prefix) {
      return true
    }
  }
  @moonglob.glob_match(pat, req) catch {
    _ => false
  }
}

///|
fn scope_matches(pattern : StringView, path : StringView) -> Bool {
  let pat = pattern.trim().replace_all(old="\\", new="/")
  let target = path.trim().replace_all(old="\\", new="/")
  if pat == "*" || pat == "**" || pat == target {
    return true
  }
  if pat.has_suffix("/**") {
    let prefix = pat[:pat.length() - 3]
    return target == prefix || target.has_prefix(prefix.to_owned() + "/")
  }
  if pat.has_suffix("/") {
    return target.has_prefix(pat)
  }
  @moonglob.glob_match(pat, target) catch {
    _ => false
  }
}

///|
fn host_matches(pattern : StringView, target : String) -> Bool {
  let pat = @moonucd.lower(pattern.trim().to_owned())
  if pat == "*" || pat == target {
    return true
  }
  if pat.has_prefix("*.") {
    let suffix = pat[1:]
    return target.has_suffix(suffix)
  }
  false
}

///|
fn list_from_meta(m : Map[String, Json], key : String) -> Array[String] {
  match m.get(key) {
    Some(String(raw)) => split_patterns(raw)
    Some(Array(items)) => json_string_list(items)
    _ => []
  }
}

///|
fn split_patterns(raw : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  let mut depth = 0
  for c in raw {
    if c == '(' {
      depth = depth + 1
      buf.write_char(c)
    } else if c == ')' {
      if depth > 0 {
        depth = depth - 1
      }
      buf.write_char(c)
    } else if (c == ',' || c == ' ' || c == '\t' || c == '\n' || c == '\r') &&
      depth == 0 {
      let tok = buf.to_string().trim().to_owned()
      if tok != "" {
        out.push(tok)
      }
      buf.reset()
    } else {
      buf.write_char(c)
    }
  }
  let tail = buf.to_string().trim().to_owned()
  if tail != "" {
    out.push(tail)
  }
  out
}

///|
fn json_string_list(items : Array[Json]) -> Array[String] {
  let out : Array[String] = []
  for item in items {
    match item {
      String(s) => {
        let t = s.trim()
        if t != "" {
          out.push(t.to_owned())
        }
      }
      _ => ()
    }
  }
  out
}

///|
fn intersect_exact(a : Array[String], b : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for x in a {
    if b.contains(x) && !out.contains(x) {
      out.push(x)
    }
  }
  out
}

///|
fn dedupe_union(a : Array[String], b : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for x in a {
    if !out.contains(x) {
      out.push(x)
    }
  }
  for x in b {
    if !out.contains(x) {
      out.push(x)
    }
  }
  out
}
