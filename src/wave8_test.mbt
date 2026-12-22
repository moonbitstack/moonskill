// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct BundleStore {
  blobs : Map[String, Bytes]
}

///|
impl @moonskill.Source for BundleStore with fn list(_self) {
  ["skills/pdf"]
}

///|
impl @moonskill.Source for BundleStore with fn read(self, path) {
  match self.blobs.get(path) {
    Some(b) => b
    None => raise @moonskill.Refused::NoDocument
  }
}

///|
async test "read_resource enforces root sandbox and byte budget" {
  let doc = "---\nname: pdf\ndescription: Extract text from PDF documents.\n---\nSee [guide](references/guide.md) and [missing](references/nope.md) and [escape](../other/secret.txt) and [web](https://example.com).\n"
  let ref_bytes = @utf8.encode("PDF guide content")
  let store : BundleStore = {
    blobs: {
      "skills/pdf/SKILL.md": @utf8.encode(doc),
      "skills/pdf/references/guide.md": ref_bytes,
    },
  }
  let skill = @moonskill.load(store, root="skills/pdf")
  let loaded = @moonskill.read_resource(
    store,
    skill,
    rel_path="references/guide.md",
  )
  assert_eq(loaded, ref_bytes)

  let escaped : Result[Bytes, @moonskill.ResourceError] = Ok(
    @moonskill.read_resource(store, skill, rel_path="../../etc/passwd"),
  ) catch {
    e => Err(e)
  }
  assert_true(escaped is Err(OutsideRoot(_)))

  let too_big : Result[Bytes, @moonskill.ResourceError] = Ok(
    @moonskill.read_resource(
      store,
      skill,
      rel_path="references/guide.md",
      max_bytes=5,
    ),
  ) catch {
    e => Err(e)
  }
  assert_true(too_big is Err(TooLarge(_, 5)))

  let broken = @moonskill.validate_bundle(store, skill)
  assert_eq(broken, ["references/nope.md", "../other/secret.txt"])
}

///|
test "SkillRouter recalls matching skill from 150-skill catalog" {
  let skills : Array[@moonskill.Skill] = []
  for i = 0; i < 149; i = i + 1 {
    skills.push(
      @moonskill.parse(
        "---\nname: util-\{i}\ndescription: General helper number \{i} for routine chores.\n---\nBody\n",
      ),
    )
  }
  skills.push(
    @moonskill.parse(
      "---\nname: k8s-debug\ndescription: Diagnose Kubernetes pod crashloop backoff and container logs.\n---\nBody\n",
    ),
  )
  let router = @moonskill.SkillRouter::new(skills)
  assert_eq(router.length(), 150)
  let hits = router.route("kubernetes pod crashloop logs", top_k=3)
  assert_eq(hits.length(), 3)
  assert_eq(hits[0].0.name, "k8s-debug")
  assert_true(hits[0].1 > hits[1].1)

  let boosted = router.route("routine", top_k=1, scorer=(_q, s) => {
    if s.name == "util-42" {
      100.0
    } else {
      0.0
    }
  })
  assert_eq(boosted[0].0.name, "util-42")
}

///|
test "Skill::to_descriptor_json emits MCP resource metadata" {
  let skill = @moonskill.parse(
    "---\nname: sql-audit\ndescription: Audit SQL queries for safety.\nlicense: Apache-2.0\ncompatibility: postgres\nmetadata:\n  tier: security\n---\nBody\n",
  )
  let desc = skill.to_descriptor_json()
  guard desc is Object(m) else { fail("expected object") }
  assert_eq(m.get("uri"), Some(Json::string("skill://sql-audit/SKILL.md")))
  assert_eq(m.get("name"), Some(Json::string("sql-audit")))
  assert_eq(m.get("mimeType"), Some(Json::string("text/markdown")))
  assert_eq(m.get("license"), Some(Json::string("Apache-2.0")))
  assert_eq(m.get("compatibility"), Some(Json::string("postgres")))
}
