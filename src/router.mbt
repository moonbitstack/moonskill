// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Fast lexical BM25 pre-filter router for large skill catalogs (100+ skills).
///
/// Selects the top-K relevant skills for a query so only a compact tier-1
/// `<available_skills>` block enters the model context. An optional external
/// `scorer` closure may blend semantic embedding scores on top of BM25.
pub struct SkillRouter {
  skills : Array[Skill]
  tfs : Array[Map[String, Int32]]
  lens : Array[Int32]
  idf : Map[String, Double]
  avg_len : Double
}

///|
/// Build a BM25 index over `skills` using their name and description.
pub fn SkillRouter::new(skills : ArrayView[Skill]) -> SkillRouter {
  let list : Array[Skill] = []
  let tfs : Array[Map[String, Int32]] = []
  let lens : Array[Int32] = []
  let df : Map[String, Int32] = Map([])
  let mut total_len = 0
  for skill in skills {
    list.push(skill)
    let toks = tokenize(skill.name + " " + skill.description)
    let tf : Map[String, Int32] = Map([])
    for tok in toks {
      tf[tok] = tf.get(tok).unwrap_or(0) + 1
    }
    for tok, _ in tf {
      df[tok] = df.get(tok).unwrap_or(0) + 1
    }
    tfs.push(tf)
    lens.push(toks.length())
    total_len = total_len + toks.length()
  }
  let n_docs = list.length().to_double()
  let avg_len = if list.length() == 0 {
    1.0
  } else {
    total_len.to_double() / n_docs
  }
  let idf : Map[String, Double] = Map([])
  for tok, count in df {
    let df_d = count.to_double()
    idf[tok] = ln_approx((n_docs - df_d + 0.5) / (df_d + 0.5) + 1.0)
  }
  { skills: list, tfs, lens, idf, avg_len, }
}

///|
/// Number of indexed skills.
pub fn SkillRouter::length(self : SkillRouter) -> Int32 {
  self.skills.length()
}

///|
/// Rank skills for `query` and return up to `top_k` `(skill, score)` pairs.
pub fn SkillRouter::route(
  self : SkillRouter,
  query : StringView,
  top_k~ : Int32 = 5,
  scorer? : (StringView, Skill) -> Double,
) -> Array[(Skill, Double)] {
  if top_k <= 0 || self.skills.length() == 0 {
    return []
  }
  let q_toks = tokenize(query.to_owned())
  let k1 = 1.5
  let b = 0.75
  let scored : Array[(Skill, Double)] = []
  for i = 0; i < self.skills.length(); i = i + 1 {
    let skill = self.skills[i]
    let tf = self.tfs[i]
    let doc_len = self.lens[i].to_double()
    let mut score = 0.0
    for qt in q_toks {
      match tf.get(qt) {
        None => ()
        Some(freq_i) => {
          let freq = freq_i.to_double()
          let w = self.idf.get(qt).unwrap_or(0.0)
          let denom = freq + k1 * (1.0 - b + b * (doc_len / self.avg_len))
          score = score + w * (freq * (k1 + 1.0)) / denom
        }
      }
    }
    match scorer {
      Some(fn_) => score = score + fn_(query, skill)
      None => ()
    }
    scored.push((skill, score))
  }
  scored.sort_by((a, b) => {
    if b.1 > a.1 {
      1
    } else if b.1 < a.1 {
      -1
    } else {
      a.0.name.lexical_compare(b.0.name)
    }
  })
  let limit = if top_k < scored.length() { top_k } else { scored.length() }
  let out : Array[(Skill, Double)] = []
  for i = 0; i < limit; i = i + 1 {
    out.push(scored[i])
  }
  out
}

///|
fn tokenize(text : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  let mut has_tok = false
  let lower = @moonucd.lower(text)
  for c in lower {
    if is_tok_char(c) {
      buf.write_char(c)
      has_tok = true
    } else if has_tok {
      out.push(buf.to_string())
      buf.reset()
      has_tok = false
    }
  }
  if has_tok {
    out.push(buf.to_string())
  }
  out
}

///|
fn is_tok_char(c : Char) -> Bool {
  match @moonucd.category(c) {
    Lu | Ll | Lt | Lm | Lo | Nd | Nl | No => true
    _ => false
  }
}

///|
/// Self-contained natural logarithm for positive values (zero extra package
/// imports needed for `SkillRouter`).
fn ln_approx(x : Double) -> Double {
  if x <= 0.0 {
    return 0.0
  }
  let mut v = x
  let mut k = 0
  while v > 1.5 {
    v = v * 0.5
    k = k + 1
  }
  while v < 0.75 {
    v = v * 2.0
    k = k - 1
  }
  let y = (v - 1.0) / (v + 1.0)
  let y2 = y * y
  let mut term = y
  let mut sum = y
  for n = 1; n <= 9; n = n + 1 {
    term = term * y2
    sum = sum + term / (2 * n + 1).to_double()
  }
  2.0 * sum + k.to_double() * 0.6931471805599453
}
