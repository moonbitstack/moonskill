// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
pub using @spec {
  type CatalogStats,
  type Decision,
  type Fault,
  type FsMode,
  type HeadingJump,
  type LazySkill,
  type Limits,
  type MemSource,
  type PermissionManifest,
  type Refused,
  type ResourceError,
  type SchemaBlock,
  type SectionInfo,
  type Skill,
  type SkillCatalog,
  type SkillMeta,
  type VfsSource,
  trait Source,
  limits,
  limits_schema,
  parse,
  parse_meta,
  parse_manifest,
  header_prefix_end,
  validate,
  validate_meta,
  faults,
  is_valid_version,
  discover,
  discover_catalog,
  load,
  read_resource,
  validate_bundle,
  extract_refs,
  extract_sections,
  extract_section,
  extract_schemas,
  detect_heading_jumps,
  extract_fenced_tools,
  tool_matches,
  prompt,
  prompt_meta,
  escape_xml,
  default_ignore_matcher,
  resolve_in_root,
  join_path,
  base_name,
}

///|
pub using @router {
  type RouterConfig,
  type SkillRouter,
  trait SkillEmbedder,
  default_config,
  match_skills,
  estimate_tokens,
  skill_meta_tokens,
  tokenize,
}

///|
pub using @bridge {
  type SkillUri,
  parse_skill_uri,
  to_resource_json,
  to_prompt_json,
  to_resource_template_json,
  resolve_skill_uri,
}

///|
pub using @eval {
  type CassetteCase,
  type CassetteReport,
  type CassetteResult,
  type LintIssue,
  type LintSeverity,
  type SkillCassette,
  type SkillHarness,
  type SkillValidator,
}
