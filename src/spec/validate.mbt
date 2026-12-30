// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Validate a full [`Skill`] against specification rules and limits.
pub fn validate(skill : Skill, limits~ : Limits = limits) -> Array[Fault] {
  validate_fields(skill.meta, skill.name, skill.description, skill.root, limits)
}

///|
/// Validate a lightweight tier-1 [`SkillMeta`] without needing the body.
pub fn validate_meta(
  meta : SkillMeta,
  limits~ : Limits = limits,
) -> Array[Fault] {
  validate_fields(meta.meta, meta.name, meta.description, meta.root, limits)
}

///|
fn validate_fields(
  meta : Map[String, Json],
  parsed_name : String,
  parsed_desc : String,
  root : String,
  limits : Limits,
) -> Array[Fault] {
  let faults : Array[Fault] = []
  let unexpected : Array[String] = []
  for key, _ in meta {
    if !is_allowed_field(key) {
      unexpected.push(key)
    }
  }
  if unexpected.length() > 0 {
    unexpected.sort_by((a, b) => a.lexical_compare(b))
    faults.push(UnexpectedFields(unexpected))
  }
  match field_of(meta, "name", parsed_name) {
    None => faults.push(MissingName)
    Some(raw) => judge_name(faults, raw, root, limits)
  }
  match field_of(meta, "description", parsed_desc) {
    None => faults.push(MissingDescription)
    Some(raw) =>
      if raw.trim() == "" {
        faults.push(DescriptionEmpty)
      } else if raw.char_length() > limits.description {
        faults.push(DescriptionTooLong(raw.char_length(), limits.description))
      }
  }
  match meta.get("compatibility") {
    None => ()
    Some(value) =>
      match value {
        String(text) =>
          if text.char_length() > limits.compatibility {
            faults.push(
              CompatibilityTooLong(text.char_length(), limits.compatibility),
            )
          }
        _ => faults.push(CompatibilityNotText)
      }
  }
  faults
}

///|
/// Parse and validate a `SKILL.md` document in one call.
pub fn faults(
  text : StringView,
  root? : String,
  limits~ : Limits = limits,
) -> Array[Fault] {
  let parsed : Result[Skill, Refused] = Ok(parse(text, root?)) catch {
    Refused::MissingFrontmatter => Err(MissingFrontmatter)
    Refused::UnclosedFrontmatter => Err(UnclosedFrontmatter)
    Refused::BadYaml(reason) => Err(BadYaml(reason))
    Refused::NotAMapping => Err(NotAMapping)
    Refused::NotUtf8(at) => Err(NotUtf8(at))
    Refused::NoDocument => Err(NoDocument)
  }
  match parsed {
    Ok(skill) => validate(skill, limits~)
    Err(refused) => [Malformed(refused)]
  }
}

///|
fn is_allowed_field(key : StringView) -> Bool {
  key == "name" ||
  key == "description" ||
  key == "license" ||
  key == "compatibility" ||
  key == "metadata" ||
  key == "allowed-tools"
}

///|
fn field_of(meta : Map[String, Json], key : String, parsed : String) -> String? {
  match meta.get(key) {
    Some(String(text)) => Some(text)
    Some(_) => Some("")
    None => if parsed == "" { None } else { Some(parsed) }
  }
}

///|
fn judge_name(
  faults : Array[Fault],
  raw : String,
  root : String,
  limits : Limits,
) -> Unit {
  let name = @normalize.normalize(@normalize.NFKC, raw.trim())
  if name == "" {
    faults.push(NameEmpty)
    return
  }
  if name.char_length() > limits.name {
    faults.push(NameTooLong(name, name.char_length(), limits.name))
  }
  if @moonucd.lower(name) != name {
    faults.push(NameNotLowercase(name))
  }
  if name.has_prefix("-") || name.has_suffix("-") {
    faults.push(NameEdgeHyphen)
  }
  if name.contains("--") {
    faults.push(NameDoubleHyphen)
  }
  if !name.all(is_name_char) {
    faults.push(NameBadCharacter(name))
  }
  if root != "" {
    let directory = @normalize.normalize(@normalize.NFKC, base_name(root))
    if directory != name {
      faults.push(NameMismatch(directory, name))
    }
  }
}

///|
fn is_name_char(c : Char) -> Bool {
  if c == '-' {
    return true
  }
  match @moonucd.category(c) {
    Lu | Ll | Lt | Lm | Lo | Nd | Nl | No => true
    _ => false
  }
}

///|
/// Whether `s` is a valid semantic version string according to `@moonsver`.
pub fn is_valid_version(s : StringView) -> Bool {
  let _ = @moonsver.Version::parse(s.to_owned()) catch { _ => return false }
  true
}
