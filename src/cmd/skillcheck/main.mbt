// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// CLI entrypoint for `skillcheck`: validate, lint, read-properties, to-prompt.
async fn main {
  let args = @env.args()
  let command = if args.length() > 1 { args[1] } else { "" }
  if command == "read-properties" {
    properties_command(args[2:])
  } else if command == "to-prompt" {
    prompt_command(args[2:])
  } else if command == "validate" {
    check_command(args[2:])
  } else {
    check_command(args[1:])
  }
}

///|
struct Flags {
  json : Bool
  strict : Bool
  lint : Bool
  paths : Array[String]
}

///|
fn parse_flags(args : ArrayView[String]) -> Flags {
  let mut json = false
  let mut strict = false
  let mut lint = false
  let paths : Array[String] = []
  for arg in args {
    if arg == "--json" {
      json = true
    } else if arg == "--strict" {
      strict = true
    } else if arg == "--lint" {
      lint = true
    } else if arg == "--help" || arg == "-h" {
      print_usage()
    } else {
      paths.push(arg)
    }
  }
  { json, strict, lint, paths, }
}

///|
async fn check_command(targets : ArrayView[String]) -> Unit {
  let flags = parse_flags(targets)
  if flags.paths.length() == 0 {
    print_usage()
    return
  }
  let mut failed = 0
  let loaded : Array[@moonskill.Skill] = []
  for target in flags.paths {
    let path = directory_of(target)
    let faults = @fs.check(path)
    let valid = faults.length() == 0
    if flags.json {
      println(@moonjson.dumps(verdict_json(path, valid, faults)))
    } else {
      print_human(path, valid, faults)
    }
    if !valid {
      failed = failed + 1
    } else if flags.lint {
      match (Ok(@fs.load(path)) catch { e => Err(e) }) {
        Ok(skill) => loaded.push(skill)
        Err(_) => ()
      }
    }
  }
  if flags.lint && loaded.length() > 0 {
    let validator = @moonskill.SkillValidator::new()
    let issues = validator.lint_workspace(loaded)
    for issue in issues {
      let sev = match issue.severity {
        Error => "error"
        Warning => "warn"
      }
      if flags.json {
        println(
          @moonjson.dumps(
            Json::object(
              Map([
                ("severity", Json(sev)),
                ("code", Json(issue.code)),
                ("skill", Json(issue.skill)),
                ("message", Json(issue.message)),
              ]),
            ),
          ),
        )
      } else {
        println("[\{sev}] \{issue.skill}: \{issue.code}: \{issue.message}")
      }
      if issue.severity is Error || flags.strict {
        failed = failed + 1
      }
    }
  }
  if failed > 0 {
    fail(
      "\{failed} check(s) failed across \{flags.paths.length()} skill directories",
    )
  }
}

///|
async fn properties_command(targets : ArrayView[String]) -> Unit {
  if targets.length() == 0 {
    print_usage()
    return
  }
  let mut failed = 0
  for target in targets {
    let path = directory_of(target)
    match (Ok(@fs.load(path)) catch { e => Err(e) }) {
      Ok(skill) => println(@moonjson.dumps(properties_json(skill)))
      Err(error) => {
        failed = failed + 1
        println("FAIL  \{path}")
        println("      - \{error.to_string()}")
      }
    }
  }
  if failed > 0 {
    fail("\{failed} of \{targets.length()} skill directories could not be read")
  }
}

///|
async fn prompt_command(targets : ArrayView[String]) -> Unit {
  if targets.length() == 0 {
    print_usage()
    return
  }
  let skills : Array[@moonskill.Skill] = []
  let mut failed = 0
  for target in targets {
    let path = directory_of(target)
    match (Ok(@fs.load(path)) catch { e => Err(e) }) {
      Ok(skill) => skills.push(skill)
      Err(error) => {
        failed = failed + 1
        println("FAIL  \{path}")
        println("      - \{error.to_string()}")
      }
    }
  }
  if failed > 0 {
    fail("\{failed} of \{targets.length()} skill directories could not be read")
  }
  println(@moonskill.prompt(skills))
}

///|
fn print_human(
  path : String,
  valid : Bool,
  faults : Array[@moonskill.Fault],
) -> Unit {
  if valid {
    println("ok    \{path}")
  } else {
    println("FAIL  \{path}")
    for fault in faults {
      println("      - \{fault.kind()}: \{fault.message()}")
    }
  }
}

///|
fn verdict_json(
  path : String,
  valid : Bool,
  faults : Array[@moonskill.Fault],
) -> Json {
  let reported : Array[Json] = []
  for fault in faults {
    reported.push(
      Json::object(
        Map([("kind", Json(fault.kind())), ("message", Json(fault.message()))]),
      ),
    )
  }
  Json::object(
    Map([
      ("path", Json(path)),
      ("valid", Json(valid)),
      ("faults", Json::array(reported)),
    ]),
  )
}

///|
fn properties_json(skill : @moonskill.Skill) -> Json {
  let fields : Map[String, Json] = Map([
    ("name", Json(skill.name)),
    ("description", Json(skill.description)),
  ])
  if skill.license() is Some(text) {
    fields["license"] = Json(text)
  }
  if skill.compatibility() is Some(text) {
    fields["compatibility"] = Json(text)
  }
  if skill.allowed_tools() is Some(text) {
    fields["allowed-tools"] = Json(text)
  }
  if skill.metadata() is Some(entries) && entries.length() > 0 {
    let text : Map[String, Json] = Map([])
    for key, value in entries {
      text[key] = Json(value)
    }
    fields["metadata"] = Json::object(text)
  }
  Json::object(fields)
}

///|
fn print_usage() -> Unit {
  println("usage: moonskill <skill-directory>... [--json] [--lint] [--strict]")
  println(
    "       moonskill validate <skill-directory>... [--json] [--lint] [--strict]",
  )
  println("       moonskill read-properties <skill-directory>...")
  println("       moonskill to-prompt <skill-directory>...")
}

///|
fn directory_of(path : String) -> String {
  if is_document(path) {
    parent_of(path)
  } else {
    path
  }
}

///|
fn is_document(path : String) -> Bool {
  let name = base_name_of(path)
  name == "SKILL.md" || name == "skill.md"
}

///|
fn base_name_of(path : String) -> String {
  let mut end = path.length()
  while end > 0 && (path[end - 1] == '/' || path[end - 1] == '\\') {
    end = end - 1
  }
  let mut start = end
  while start > 0 && path[start - 1] != '/' && path[start - 1] != '\\' {
    start = start - 1
  }
  path[start:end].to_owned()
}

///|
fn parent_of(path : String) -> String {
  let text = path
  let mut end = text.length()
  while end > 0 && (text[end - 1] == '/' || text[end - 1] == '\\') {
    end = end - 1
  }
  let mut start = end
  while start > 0 && text[start - 1] != '/' && text[start - 1] != '\\' {
    start = start - 1
  }
  if start == 0 {
    "."
  } else {
    text[:start - 1].to_owned()
  }
}
