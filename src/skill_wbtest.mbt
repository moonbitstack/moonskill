// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "internal join_path and base_name" {
  assert_eq(join_path("skills/a", "SKILL.md"), "skills/a/SKILL.md")
  assert_eq(join_path("skills/a/", "SKILL.md"), "skills/a/SKILL.md")
  assert_eq(join_path("skills/a\\", "SKILL.md"), "skills/a/SKILL.md")
  assert_eq(join_path("", "SKILL.md"), "SKILL.md")
  assert_eq(join_path("/", "SKILL.md"), "SKILL.md")
  assert_eq(base_name("skills/pdf-tools"), "pdf-tools")
  assert_eq(base_name("skills/pdf-tools/"), "pdf-tools")
  assert_eq(base_name("skills\\pdf-tools\\"), "pdf-tools")
  assert_eq(base_name("pdf-tools"), "pdf-tools")
}
