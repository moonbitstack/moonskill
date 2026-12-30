// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Read a full skill document (frontmatter + Markdown body).
pub fn parse(text : StringView, root? : String) -> Skill raise Refused {
  let root = root.unwrap_or("")
  let (fields, body) = split_document(text)
  {
    name: field_text(fields, "name"),
    description: field_text(fields, "description"),
    body,
    meta: fields,
    root,
    document: "SKILL.md",
  }
}

///|
/// Parse only the tier-1 frontmatter metadata without copying or trimming the
/// Markdown body. Used by lazy catalog discovery.
pub fn parse_meta(
  text : StringView,
  root? : String,
  document? : String,
) -> SkillMeta raise Refused {
  let root = root.unwrap_or("")
  let document = document.unwrap_or("SKILL.md")
  let fields = parse_frontmatter(text)
  {
    name: field_text(fields, "name"),
    description: field_text(fields, "description"),
    meta: fields,
    root,
    document,
  }
}

///|
fn split_document(
  text : StringView,
) -> (Map[String, Json], String) raise Refused {
  guard text.length() >= 3 && text[0] == '-' && text[1] == '-' && text[2] == '-' else {
    raise Refused::MissingFrontmatter
  }
  let close = match find_fence(text, 3) {
    Some(index) => index
    None => raise Refused::UnclosedFrontmatter
  }
  let frontmatter = text[3:close]
  let body = text[close + 3:].trim().to_owned()
  let fields = load_yaml_mapping(frontmatter)
  (fields, body)
}

///|
fn parse_frontmatter(text : StringView) -> Map[String, Json] raise Refused {
  guard text.length() >= 3 && text[0] == '-' && text[1] == '-' && text[2] == '-' else {
    raise Refused::MissingFrontmatter
  }
  let close = match find_fence(text, 3) {
    Some(index) => index
    None => raise Refused::UnclosedFrontmatter
  }
  load_yaml_mapping(text[3:close])
}

///|
fn load_yaml_mapping(
  frontmatter : StringView,
) -> Map[String, Json] raise Refused {
  let document = @strict.loads(frontmatter) catch {
    error => raise Refused::BadYaml(error.to_string())
  }
  match document {
    Object(fields) => fields
    _ => raise Refused::NotAMapping
  }
}

///|
/// Return the byte length of the prefix containing the opening and closing
/// `---` frontmatter fences, or `None` if unclosed within `text`.
pub fn header_prefix_end(bytes : BytesView, cap : Int32) -> Int32? {
  let limit = if bytes.length() < cap { bytes.length() } else { cap }
  if limit < 3 || bytes[0] != b'-' || bytes[1] != b'-' || bytes[2] != b'-' {
    return None
  }
  let last = limit - 3
  let mut i = 3
  while i <= last {
    if bytes[i] == b'-' && bytes[i + 1] == b'-' && bytes[i + 2] == b'-' {
      return Some(i + 3)
    }
    i = i + 1
  }
  None
}

///|
/// The offset of the next `---`, searching from `from`.
fn find_fence(text : StringView, from : Int32) -> Int32? {
  let last = text.length() - 3
  let mut index = from
  while index <= last {
    if text[index] == '-' && text[index + 1] == '-' && text[index + 2] == '-' {
      return Some(index)
    }
    index = index + 1
  }
  None
}

///|
fn field_text(fields : Map[String, Json], key : String) -> String {
  match fields.get(key) {
    Some(String(text)) => text.trim().to_owned()
    _ => ""
  }
}
