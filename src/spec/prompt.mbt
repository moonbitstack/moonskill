// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Render the tier-1 `<available_skills>` XML prompt block for full skills.
pub fn prompt(skills : ArrayView[Skill]) -> String {
  let lines = ["<available_skills>"]
  for skill in skills {
    push_prompt_entry(lines, skill.name, skill.description, skill.location())
  }
  lines.push("</available_skills>")
  lines.join("\n")
}

///|
/// Render the tier-1 `<available_skills>` XML prompt block from lightweight
/// [`SkillMeta`] headers without touching any Markdown body.
pub fn prompt_meta(metas : ArrayView[SkillMeta]) -> String {
  let lines = ["<available_skills>"]
  for meta in metas {
    push_prompt_entry(lines, meta.name, meta.description, meta.location())
  }
  lines.push("</available_skills>")
  lines.join("\n")
}

///|
fn push_prompt_entry(
  lines : Array[String],
  name : String,
  description : String,
  location : String,
) -> Unit {
  lines.push("<skill>")
  lines.push("<name>")
  lines.push(escape_xml(name))
  lines.push("</name>")
  lines.push("<description>")
  lines.push(escape_xml(description))
  lines.push("</description>")
  lines.push("<location>")
  lines.push(escape_xml(location))
  lines.push("</location>")
  lines.push("</skill>")
}

///|
/// Standard MCP resource descriptor JSON for a skill document.
pub fn Skill::to_descriptor_json(self : Skill) -> Json {
  descriptor_json_of(
    self.name,
    self.description,
    self.document,
    self.license(),
    self.compatibility(),
    self.metadata(),
  )
}

///|
/// Standard MCP resource descriptor JSON for a tier-1 [`SkillMeta`].
pub fn SkillMeta::to_descriptor_json(self : SkillMeta) -> Json {
  descriptor_json_of(
    self.name,
    self.description,
    self.document,
    self.license(),
    self.compatibility(),
    self.metadata(),
  )
}

///|
fn descriptor_json_of(
  name : String,
  description : String,
  document : String,
  license : String?,
  compatibility : String?,
  metadata : Map[String, String]?,
) -> Json {
  let obj : Map[String, Json] = {
    "uri": Json::string("skill://\{name}/\{document}"),
    "name": Json::string(name),
    "title": Json::string(name),
    "description": Json::string(description),
    "mimeType": Json::string("text/markdown"),
  }
  match license {
    Some(v) => obj["license"] = Json::string(v)
    None => ()
  }
  match compatibility {
    Some(v) => obj["compatibility"] = Json::string(v)
    None => ()
  }
  match metadata {
    Some(m) => {
      let meta_obj : Map[String, Json] = Map([])
      for k, v in m {
        meta_obj[k] = Json::string(v)
      }
      obj["metadata"] = Json::object(meta_obj)
    }
    None => ()
  }
  Json::object(obj)
}

///|
/// Escape XML special characters to neutralize prompt-injection breakouts.
pub fn escape_xml(text : String) -> String {
  let out = StringBuilder()
  for c in text {
    match c {
      '&' => out.write_string("&amp;")
      '<' => out.write_string("&lt;")
      '>' => out.write_string("&gt;")
      '"' => out.write_string("&quot;")
      '\'' => out.write_string("&#x27;")
      _ => out.write_char(c)
    }
  }
  out.to_string()
}
