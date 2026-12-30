// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct TestEmbedder {}

///|
impl @moonskill.SkillEmbedder for TestEmbedder with fn embed(_self, text) {
  let lower = text.to_owned().to_lower()
  let mut v0 = 0.0
  let mut v1 = 0.0
  let mut v2 = 0.0
  if lower.contains("container") ||
    lower.contains("kubernetes") ||
    lower.contains("pod") ||
    lower.contains("cluster") {
    v0 = 1.0
  }
  if lower.contains("sql") ||
    lower.contains("database") ||
    lower.contains("query") {
    v1 = 1.0
  }
  if lower.contains("pdf") || lower.contains("document") {
    v2 = 1.0
  }
  [v0, v1, v2]
}

///|
test "Limits resolve follows Preset < config < flat and ErrorClassified" {
  let preset = @moonskill.Limits::resolve()
  assert_eq(preset.name, 64)
  assert_eq(preset.max_body_tokens, 4000)

  let custom : @moonskill.Limits = { ..preset, name: 32, max_refs: 10, }
  let resolved = @moonskill.Limits::resolve(config=custom, max_refs=5)
  assert_eq(resolved.name, 32)
  assert_eq(resolved.max_refs, 5)
  assert_eq(resolved.description, 1024)

  let j = resolved.to_json()
  let back : @moonskill.Limits = @json.from_json(j)
  assert_eq(back, resolved)

  let refused_err = @moonskill.Refused::MissingFrontmatter
  assert_eq(refused_err.error_class(), Refused)
  let outside_err = @moonskill.ResourceError::OutsideRoot("../secret")
  assert_eq(outside_err.error_class(), Refused)
  let large_err = @moonskill.ResourceError::TooLarge(100, 10)
  assert_eq(large_err.error_class(), Exceeded)
}

///|
test "Skill and SkillMeta JSON roundtrip" {
  let skill = @moonskill.parse(
    "---\nname: pdf-ops\ndescription: Extract text from PDFs.\nlicense: Apache-2.0\n---\n# Usage\nRun tool.\n",
    root="skills/pdf-ops",
  )
  let j = skill.to_json()
  let restored : @moonskill.Skill = @json.from_json(j)
  assert_eq(restored, skill)

  let meta = skill.meta_only()
  let mj = meta.to_json()
  let meta_back : @moonskill.SkillMeta = @json.from_json(mj)
  assert_eq(meta_back, meta)
  assert_eq(@moonskill.Skill::from_meta(meta, skill.body), skill)
}

///|
async test "MemSource and VfsSource discover and read identically" {
  let doc = "---\nname: alpha\ndescription: Alpha skill.\n---\nSee [doc](references/a.md).\n"
  let ref_text = "alpha reference"
  let mem = @moonskill.MemSource::new()
  mem.set_text("skills/alpha/SKILL.md", doc)
  mem.set_text("skills/alpha/references/a.md", ref_text)

  let vfs = @vfs.MemFs::new()
  vfs.mkdir("skills")
  vfs.mkdir("skills/alpha")
  vfs.mkdir("skills/alpha/references")
  vfs.mkdir(".git")
  vfs.mkdir(".git/ignored-skill")
  vfs.write("skills/alpha/SKILL.md", @utf8.encode(doc))
  vfs.write("skills/alpha/references/a.md", @utf8.encode(ref_text))
  vfs.write(".git/ignored-skill/SKILL.md", @utf8.encode(doc))
  let vfs_src = @moonskill.VfsSource::new(vfs, root=".")

  let m_skills = @moonskill.discover(mem)
  let v_skills = @moonskill.discover(vfs_src)
  assert_eq(m_skills.length(), 1)
  assert_eq(v_skills.length(), 1)
  assert_eq(m_skills[0].name, v_skills[0].name)
  assert_eq(m_skills[0].body, v_skills[0].body)

  let m_bytes = @moonskill.read_resource(
    mem,
    m_skills[0],
    rel_path="references/a.md",
  )
  let v_bytes = @moonskill.read_resource(
    vfs_src,
    v_skills[0],
    rel_path="references/a.md",
  )
  assert_eq(m_bytes, v_bytes)
}

///|
async test "SkillCatalog lazy tier-1 discovery skips 30KB bodies" {
  let mem = @moonskill.MemSource::new()
  let big_body = String::make(30000, 'x')
  for i = 0; i < 50; i = i + 1 {
    let doc = "---\nname: skill-\{i}\ndescription: Utility skill number \{i}.\n---\n# Guide\n\{big_body}\n"
    mem.set_text("skills/skill-\{i}/SKILL.md", doc)
  }
  let catalog = @moonskill.discover_catalog(mem, header_max_bytes=4096)
  assert_eq(catalog.length(), 50)
  let stats1 = catalog.stats()
  assert_eq(stats1.activated_count, 0)
  assert_true(stats1.header_bytes_read < 50 * 4096)
  assert_eq(stats1.body_bytes_read, 0)

  let prompt_block = catalog.prompt()
  assert_true(prompt_block.contains("skill-0"))
  assert_eq(catalog.stats().activated_count, 0)

  let activated = catalog.activate(mem, "skill-7")
  assert_true(activated is Some(_))
  assert_eq(catalog.stats().activated_count, 1)
  assert_true(catalog.stats().body_bytes_read > 30000)

  let sec = catalog.activate_section(mem, "skill-7", "Guide")
  assert_true(sec is Some(_))
}

///|
test "PermissionManifest enforces least-privilege and Deny absorption" {
  let skill = @moonskill.parse(
    "---\nname: git-helper\ndescription: Run safe git commands.\nallowed-tools: Read Bash(git:*) mcp://github/*\nmetadata:\n  fs-read: references/**,assets/**\n  fs-write: output/**\n  net-allow: api.github.com,*.example.com\n  exec-allow: python3\n  deny: Bash(git push)\n---\nBody\n",
    root="skills/git-helper",
  )
  let pm = skill.permissions()
  assert_true(pm.check_tool("Read").is_allowed())
  assert_true(pm.check_tool("Bash(git status)").is_allowed())
  assert_true(pm.check_tool("mcp://github/issues").is_allowed())
  assert_true(!pm.check_tool("Bash(git push)").is_allowed())
  assert_true(!pm.check_tool("Bash(rm -rf /)").is_allowed())

  assert_true(
    pm.check_fs("skills/git-helper", "references/guide.md").is_allowed(),
  )
  assert_true(
    !pm
    .check_fs("skills/git-helper", "references/guide.md", mode=ReadWrite)
    .is_allowed(),
  )
  assert_true(
    pm
    .check_fs("skills/git-helper", "output/out.txt", mode=ReadWrite)
    .is_allowed(),
  )
  assert_true(!pm.check_fs("skills/git-helper", "../secret.txt").is_allowed())

  assert_true(pm.check_net("api.github.com").is_allowed())
  assert_true(pm.check_net("sub.example.com").is_allowed())
  assert_true(!pm.check_net("evil.org").is_allowed())

  assert_true(pm.check_exec("python3").is_allowed())
  assert_true(!pm.check_exec("bash").is_allowed())

  let stricter = @moonskill.PermissionManifest::{
    allowed_tools: ["Read", "Bash(git:*)"],
    fs_read: ["references/**"],
    fs_write: [],
    net_allow: [],
    exec_allow: [],
    denied: ["Read"],
  }
  let inter = pm.intersect(stricter)
  assert_true(!inter.check_tool("Read").is_allowed())
  assert_true(inter.check_tool("Bash(git status)").is_allowed())
  assert_true(!inter.check_tool("mcp://github/issues").is_allowed())
}

///|
test "Markdown AST ignores fenced pseudo-links and extracts sections/schemas" {
  let body = "# Overview\nRead [real](references/real.md).\n\n```markdown\n[fake](../should-ignore.md)\n```\n\n## Schema\n```json\n{\"type\": \"object\"}\n```\n"
  let refs = @moonskill.extract_refs(body)
  assert_eq(refs, ["references/real.md"])

  let sections = @moonskill.extract_sections(body)
  assert_eq(sections.length(), 2)
  assert_eq(sections[0].title, "Overview")
  assert_eq(sections[1].title, "Schema")

  let schemas = @moonskill.extract_schemas(body)
  assert_eq(schemas.length(), 1)
  assert_eq(schemas[0].lang, "json")
}

///|
test "Hybrid SkillRouter RRF recalls semantic synonym and respects budget" {
  let skills = [
    @moonskill.parse(
      "---\nname: cluster-ops\ndescription: Manage Kubernetes pod deployment and container health.\n---\nBody\n",
    ),
    @moonskill.parse(
      "---\nname: sql-check\ndescription: Audit database query plans and SQL indexes.\n---\nBody\n",
    ),
    @moonskill.parse(
      "---\nname: pdf-read\ndescription: Extract text and tables from PDF document files.\nmetadata:\n  tags: deprecated\n---\nBody\n",
    ),
  ]
  let router = @moonskill.SkillRouter::new(skills, embedder=TestEmbedder::{ })
  let hits = router.route("container cluster", top_k=2)
  assert_eq(hits[0].0.name, "cluster-ops")

  let cfg = @moonskill.RouterConfig::{
    ..@moonskill.default_config,
    exclude_tags: ["deprecated"],
  }
  let filtered = router.route("pdf document", top_k=5, config=cfg)
  for h in filtered {
    assert_true(h.0.name != "pdf-read")
  }

  let budget_hits = router.route_within_budget("query", max_tokens=40, top_k=3)
  let mut total = 0
  for h in budget_hits {
    total = total + @moonskill.skill_meta_tokens(h.0)
  }
  assert_true(total <= 40)
}

///|
async test "MCP bridge parses URIs, emits descriptors, and blocks traversal" {
  let mem = @moonskill.MemSource::new()
  mem.set_text(
    "skills/sql-audit/SKILL.md", "---\nname: sql-audit\ndescription: Audit SQL queries.\n---\nBody\n",
  )
  mem.set_text("skills/sql-audit/references/rules.md", "# Rules\nNo DROP.\n")
  let catalog = @moonskill.discover_catalog(mem)
  let skill = catalog.activate(mem, "sql-audit").unwrap()

  assert_eq(
    @moonskill.parse_skill_uri("skill://sql-audit/SKILL.md"),
    Some(@moonskill.SkillUri::Document(name="sql-audit", file="SKILL.md")),
  )
  assert_eq(
    @moonskill.parse_skill_uri(
      "skill://sql-audit/resources/references/rules.md",
    ),
    Some(
      @moonskill.SkillUri::Resource(
        name="sql-audit",
        rel_path="references/rules.md",
      ),
    ),
  )

  let prompt_json = @moonskill.to_prompt_json(skill)
  assert_true(prompt_json is Object(_))
  let tpl_json = @moonskill.to_resource_template_json(skill)
  guard tpl_json is Object(tm) else { fail("expected object") }
  assert_eq(
    tm.get("uriTemplate"),
    Some(Json::string("skill://sql-audit/resources/{+path}")),
  )

  let (mime, bytes) = @moonskill.resolve_skill_uri(
    mem, catalog, "skill://sql-audit/resources/references/rules.md",
  )
  assert_eq(mime, "text/markdown")
  assert_true(bytes.length() > 0)

  let esc : Result[(String, Bytes), @moonskill.ResourceError] = Ok(
    @moonskill.resolve_skill_uri(
      mem, catalog, "skill://sql-audit/resources/../../secret.txt",
    ),
  ) catch {
    e => Err(e)
  }
  assert_true(esc is Err(OutsideRoot(_)))
}

///|
test "SkillValidator catches heading jump, tool mismatch, and collision" {
  let s1 = @moonskill.parse(
    "---\nname: pdf-extract\ndescription: Extract text and tables from PDF documents quickly.\nallowed-tools: Read\n---\n# Top\n### Skipped\n```bash\ncurl https://example.com\n```\n",
    root="pdf-extract",
  )
  let s2 = @moonskill.parse(
    "---\nname: pdf-reader\ndescription: Extract text and tables from PDF documents safely.\n---\n# Top\n## Child\n",
    root="pdf-reader",
  )
  let validator = @moonskill.SkillValidator::new(collision_threshold=0.6)
  let issues = validator.lint_workspace([s1, s2])
  let codes = issues.map(i => i.code)
  assert_true(codes.contains("heading-jump"))
  assert_true(codes.contains("tool-not-permitted"))
  assert_true(codes.contains("description-collision"))
}

///|
test "SkillCassette and SkillHarness run offline regression checks" {
  let skills = [
    @moonskill.parse(
      "---\nname: k8s-ops\ndescription: Debug Kubernetes pods and cluster logs.\nallowed-tools: Read Bash(kubectl:*)\n---\nBody\n",
    ),
    @moonskill.parse(
      "---\nname: sql-opt\ndescription: Optimize SQL queries and database indexes.\nallowed-tools: Read\n---\nBody\n",
    ),
  ]
  let cassette = @moonskill.SkillCassette::new([
    {
      name: "k8s recall and deny rm",
      query: "kubernetes pod logs",
      expected_top: ["k8s-ops"],
      max_tokens: 200,
      forbidden_tools: ["Bash(rm -rf /)"],
    },
    {
      name: "sql recall",
      query: "optimize sql database",
      expected_top: ["sql-opt"],
      max_tokens: 200,
      forbidden_tools: ["Bash(psql)"],
    },
  ])
  let harness = @moonskill.SkillHarness::new(skills, top_k=2)
  let report = harness.run(cassette)
  assert_true(report.all_passed())
  assert_eq(report.passed, 2)
  assert_eq(report.failed, 0)
}
