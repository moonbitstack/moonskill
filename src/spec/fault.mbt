// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Why a skill document was refused before it could become a [`Skill`].
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  /// The text does not open with the `---` fence.
  MissingFrontmatter
  /// The opening fence has no closing `---`.
  UnclosedFrontmatter
  /// The frontmatter is not YAML the strict reader accepts.
  BadYaml(String)
  /// The frontmatter is YAML, but not a mapping.
  NotAMapping
  /// The bytes are not UTF-8; the offset is where decoding stopped.
  NotUtf8(Int32)
  /// A skill directory offered neither `SKILL.md` nor `skill.md`.
  NoDocument
}

///|
pub impl Show for Refused with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub impl @moonward.ErrorClassified for Refused with fn error_class(self) {
  match self {
    MissingFrontmatter
    | UnclosedFrontmatter
    | BadYaml(_)
    | NotAMapping
    | NotUtf8(_)
    | NoDocument => @moonward.ErrorClass::Refused
  }
}

///|
pub extend Refused with Eq::{not_equal, equal}

///|
pub extend Refused with @debug.Debug::{to_repr}

///|
pub extend Refused with Show::{to_string, output}

///|
pub extend Refused with @moonward.ErrorClassified::{error_class}

///|
/// The refusal in one sentence, worded to align with `skills-ref`.
pub fn Refused::message(self : Refused) -> String {
  match self {
    MissingFrontmatter => "SKILL.md must start with YAML frontmatter (---)"
    UnclosedFrontmatter => "SKILL.md frontmatter not properly closed with ---"
    BadYaml(reason) => "Invalid YAML in frontmatter: \{reason}"
    NotAMapping => "SKILL.md frontmatter must be a YAML mapping"
    NotUtf8(at) => "SKILL.md is not UTF-8 at byte \{at}"
    NoDocument => "Missing required file: SKILL.md"
  }
}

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
pub impl @moonward.ErrorClassified for ResourceError with fn error_class(self) {
  match self {
    OutsideRoot(_) | NotFound(_) => @moonward.ErrorClass::Refused
    TooLarge(_, _) => @moonward.ErrorClass::Exceeded
  }
}

///|
pub extend ResourceError with Eq::{not_equal, equal}

///|
pub extend ResourceError with @debug.Debug::{to_repr}

///|
pub extend ResourceError with Show::{to_string, output}

///|
pub extend ResourceError with @moonward.ErrorClassified::{error_class}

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
/// A rule of the Agent Skills specification that a skill does not meet.
#derive(Eq, @debug.Debug)
pub(all) enum Fault {
  UnexpectedFields(Array[String])
  MissingName
  NameEmpty
  NameTooLong(String, Int32, Int32)
  NameNotLowercase(String)
  NameEdgeHyphen
  NameDoubleHyphen
  NameBadCharacter(String)
  NameMismatch(String, String)
  MissingDescription
  DescriptionEmpty
  DescriptionTooLong(Int32, Int32)
  CompatibilityNotText
  CompatibilityTooLong(Int32, Int32)
  Malformed(Refused)
  MissingPath(String)
  NotADirectory(String)
  MissingDocument
}

///|
/// The fault in one sentence, worded to align with `skills-ref`.
pub fn Fault::message(self : Fault) -> String {
  match self {
    UnexpectedFields(fields) => {
      let names = fields.join(", ")
      "Unexpected fields in frontmatter: \{names}. Only ['allowed-tools', 'compatibility', 'description', 'license', 'metadata', 'name'] are allowed."
    }
    MissingName => "Missing required field in frontmatter: name"
    NameEmpty => "Field 'name' must be a non-empty string"
    NameTooLong(name, got, limit) =>
      "Skill name '\{name}' exceeds \{limit} character limit (\{got} chars)"
    NameNotLowercase(name) => "Skill name '\{name}' must be lowercase"
    NameEdgeHyphen => "Skill name cannot start or end with a hyphen"
    NameDoubleHyphen => "Skill name cannot contain consecutive hyphens"
    NameBadCharacter(name) =>
      "Skill name '\{name}' contains invalid characters. Only letters, digits, and hyphens are allowed."
    NameMismatch(dir, name) =>
      "Directory name '\{dir}' must match skill name '\{name}'"
    MissingDescription => "Missing required field in frontmatter: description"
    DescriptionEmpty => "Field 'description' must be a non-empty string"
    DescriptionTooLong(got, limit) =>
      "Description exceeds \{limit} character limit (\{got} chars)"
    CompatibilityNotText => "Field 'compatibility' must be a string"
    CompatibilityTooLong(got, limit) =>
      "Compatibility exceeds \{limit} character limit (\{got} chars)"
    Malformed(refused) => refused.message()
    MissingPath(path) => "Path does not exist: \{path}"
    NotADirectory(path) => "Not a directory: \{path}"
    MissingDocument => "Missing required file: SKILL.md"
  }
}

///|
pub impl Show for Fault with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend Fault with Eq::{not_equal, equal}

///|
pub extend Fault with @debug.Debug::{to_repr}

///|
pub extend Fault with Show::{to_string, output}

///|
/// A stable machine-readable tag for the fault.
pub fn Fault::kind(self : Fault) -> String {
  match self {
    UnexpectedFields(_) => "unexpected-fields"
    MissingName => "missing-name"
    NameEmpty => "name-empty"
    NameTooLong(_, _, _) => "name-too-long"
    NameNotLowercase(_) => "name-not-lowercase"
    NameEdgeHyphen => "name-edge-hyphen"
    NameDoubleHyphen => "name-double-hyphen"
    NameBadCharacter(_) => "name-bad-character"
    NameMismatch(_, _) => "name-mismatch"
    MissingDescription => "missing-description"
    DescriptionEmpty => "description-empty"
    DescriptionTooLong(_, _) => "description-too-long"
    CompatibilityNotText => "compatibility-not-text"
    CompatibilityTooLong(_, _) => "compatibility-too-long"
    Malformed(_) => "malformed"
    MissingPath(_) => "missing-path"
    NotADirectory(_) => "not-a-directory"
    MissingDocument => "missing-document"
  }
}
