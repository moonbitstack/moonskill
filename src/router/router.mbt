// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Hybrid lexical BM25+ and optional semantic vector (RRF) pre-filter router
/// for large skill catalogs (100-1000+ skills).
pub struct SkillRouter {
  skills : Array[@spec.Skill]
  tfs : Array[Map[String, Int32]]
  lens : Array[Int32]
  idf : Map[String, Double]
  avg_len : Double
  triggers : Array[Array[String]]
  tags : Array[Array[String]]
  vectors : Array[Array[Double]]?
  embedder : &SkillEmbedder?
}

///|
/// Build a BM25+ index over `skills`, optionally precomputing dense embeddings
/// when `embedder` is supplied.
pub fn SkillRouter::new(
  skills : ArrayView[@spec.Skill],
  embedder? : &SkillEmbedder,
) -> SkillRouter {
  let list : Array[@spec.Skill] = []
  let tfs : Array[Map[String, Int32]] = []
  let lens : Array[Int32] = []
  let triggers : Array[Array[String]] = []
  let tags : Array[Array[String]] = []
  let df : Map[String, Int32] = Map([])
  let mut total_len = 0
  let vecs : Array[Array[Double]] = []
  for skill in skills {
    list.push(skill)
    let trig = meta_list(skill.meta, "triggers")
    let tg = meta_list(skill.meta, "tags")
    triggers.push(trig)
    tags.push(tg)
    let extra_trig = trig.join(" ")
    let doc_text = skill.name + " " + skill.description + " " + extra_trig
    let toks = tokenize(doc_text)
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
    match embedder {
      Some(emb) => vecs.push(emb.embed(doc_text))
      None => ()
    }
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
    idf[tok] = @math.ln((n_docs - df_d + 0.5) / (df_d + 0.5) + 1.0)
  }
  let vectors : Array[Array[Double]]? = match embedder {
    Some(_) => Some(vecs)
    None => None
  }
  { skills: list, tfs, lens, idf, avg_len, triggers, tags, vectors, embedder, }
}

///|
/// Number of indexed skills.
pub fn SkillRouter::length(self : SkillRouter) -> Int32 {
  self.skills.length()
}

///|
/// Estimate tier-1 token cost for a skill summary (conservative ~4 chars/token).
pub fn estimate_tokens(text : StringView) -> Int32 {
  let n = text.char_length()
  if n == 0 {
    0
  } else {
    (n + 3) / 4
  }
}

///|
/// Estimate the tier-1 prompt token cost of a skill entry.
pub fn skill_meta_tokens(skill : @spec.Skill) -> Int32 {
  estimate_tokens(skill.name) +
  estimate_tokens(skill.description) +
  estimate_tokens(skill.location()) +
  12
}

///|
/// Convenience entry point ranking `skills` for `query`.
pub fn match_skills(
  skills : ArrayView[@spec.Skill],
  query : StringView,
  top_k~ : Int32 = 5,
  embedder? : &SkillEmbedder,
  config~ : RouterConfig = default_config,
) -> Array[(@spec.Skill, Double)] {
  let router = SkillRouter::new(skills, embedder?)
  router.route(query, top_k~, config~)
}

///|
/// Rank skills for `query` using BM25+, trigger boosts, optional semantic RRF
/// fusion, and optional caller-supplied `scorer` hook.
pub fn SkillRouter::route(
  self : SkillRouter,
  query : StringView,
  top_k~ : Int32 = 5,
  scorer? : (StringView, @spec.Skill) -> Double,
  config~ : RouterConfig = default_config,
) -> Array[(@spec.Skill, Double)] {
  if top_k <= 0 || self.skills.length() == 0 {
    return []
  }
  let q_text = query.to_owned()
  let q_lower = @moonucd.lower(q_text)
  let q_toks = tokenize(q_text)
  let n = self.skills.length()
  let lex_scores : Array[Double] = Array::make(n, 0.0)
  let excluded : Array[Bool] = Array::make(n, false)
  for i = 0; i < n; i = i + 1 {
    if is_excluded(self.tags[i], config.exclude_tags) {
      excluded[i] = true
      continue
    }
    let tf = self.tfs[i]
    let doc_len = self.lens[i].to_double()
    let mut score = 0.0
    for qt in q_toks {
      match tf.get(qt) {
        None => ()
        Some(freq_i) => {
          let freq = freq_i.to_double()
          let w = self.idf.get(qt).unwrap_or(0.0)
          let denom = freq +
            config.k1 * (1.0 - config.b + config.b * (doc_len / self.avg_len))
          score = score + w * (freq * (config.k1 + 1.0) / denom + config.delta)
        }
      }
    }
    // Trigger keyword / file extension boost.
    for trig in self.triggers[i] {
      if trig != "" && q_lower.contains(@moonucd.lower(trig)) {
        score = score + config.trigger_boost
      }
    }
    match scorer {
      Some(fn_) => score = score + fn_(query, self.skills[i])
      None => ()
    }
    lex_scores[i] = score
  }
  let final_scores = match (self.embedder, self.vectors) {
    (Some(emb), Some(vecs)) => {
      let q_vec = emb.embed(query)
      let sem_scores : Array[Double] = Array::make(n, 0.0)
      for i = 0; i < n; i = i + 1 {
        if !excluded[i] {
          sem_scores[i] = cosine(q_vec, vecs[i])
        }
      }
      rrf_fuse(lex_scores, sem_scores, excluded, config.rrf_k)
    }
    _ => lex_scores
  }
  let ranked : Array[(@spec.Skill, Double)] = []
  for i = 0; i < n; i = i + 1 {
    if !excluded[i] {
      ranked.push((self.skills[i], final_scores[i]))
    }
  }
  ranked.sort_by((a, b) => {
    if b.1 > a.1 {
      1
    } else if b.1 < a.1 {
      -1
    } else {
      a.0.name.lexical_compare(b.0.name)
    }
  })
  let limit = if top_k < ranked.length() { top_k } else { ranked.length() }
  let out : Array[(@spec.Skill, Double)] = []
  for i = 0; i < limit; i = i + 1 {
    out.push(ranked[i])
  }
  out
}

///|
/// Route skills for `query` and greedily pack highest-ranked results whose
/// cumulative tier-1 token cost stays `<= max_tokens`.
pub fn SkillRouter::route_within_budget(
  self : SkillRouter,
  query : StringView,
  max_tokens~ : Int32,
  top_k~ : Int32 = 20,
  scorer? : (StringView, @spec.Skill) -> Double,
  config~ : RouterConfig = default_config,
) -> Array[(@spec.Skill, Double)] {
  if max_tokens <= 0 || top_k <= 0 {
    return []
  }
  let candidates = self.route(query, top_k~, scorer?, config~)
  let out : Array[(@spec.Skill, Double)] = []
  let mut used = 0
  for item in candidates {
    let cost = skill_meta_tokens(item.0)
    if used + cost <= max_tokens {
      used = used + cost
      out.push(item)
    }
  }
  out
}

///|
fn rrf_fuse(
  lex : Array[Double],
  sem : Array[Double],
  excluded : Array[Bool],
  rrf_k : Int32,
) -> Array[Double] {
  let n = lex.length()
  let k = if rrf_k > 0 { rrf_k.to_double() } else { 60.0 }
  let lex_order : Array[Int32] = []
  let sem_order : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    if !excluded[i] {
      lex_order.push(i)
      sem_order.push(i)
    }
  }
  lex_order.sort_by((a, b) => {
    if lex[b] > lex[a] {
      1
    } else if lex[b] < lex[a] {
      -1
    } else {
      a.compare(b)
    }
  })
  sem_order.sort_by((a, b) => {
    if sem[b] > sem[a] {
      1
    } else if sem[b] < sem[a] {
      -1
    } else {
      a.compare(b)
    }
  })
  let out : Array[Double] = Array::make(n, 0.0)
  for rank = 0; rank < lex_order.length(); rank = rank + 1 {
    let idx = lex_order[rank]
    out[idx] = out[idx] + 1.0 / (k + (rank + 1).to_double())
  }
  for rank = 0; rank < sem_order.length(); rank = rank + 1 {
    let idx = sem_order[rank]
    out[idx] = out[idx] + 1.0 / (k + (rank + 1).to_double())
  }
  out
}

///|
fn cosine(a : Array[Double], b : Array[Double]) -> Double {
  let len = if a.length() < b.length() { a.length() } else { b.length() }
  if len == 0 {
    return 0.0
  }
  let mut dot = 0.0
  let mut na = 0.0
  let mut nb = 0.0
  for i = 0; i < len; i = i + 1 {
    dot = dot + a[i] * b[i]
    na = na + a[i] * a[i]
    nb = nb + b[i] * b[i]
  }
  let denom = na.sqrt() * nb.sqrt()
  if denom <= 0.0 {
    0.0
  } else {
    dot / denom
  }
}

///|
fn meta_list(meta : Map[String, Json], key : String) -> Array[String] {
  match meta.get("metadata") {
    Some(Object(m)) =>
      match m.get(key) {
        Some(String(raw)) => {
          let out : Array[String] = []
          for part in raw.split(",") {
            let t = part.trim()
            if t != "" {
              out.push(t.to_owned())
            }
          }
          out
        }
        Some(Array(items)) => {
          let out : Array[String] = []
          for item in items {
            match item {
              String(s) => {
                let t = s.trim()
                if t != "" {
                  out.push(t.to_owned())
                }
              }
              _ => ()
            }
          }
          out
        }
        _ => []
      }
    _ => []
  }
}

///|
fn is_excluded(tags : Array[String], exclude : Array[String]) -> Bool {
  if exclude.length() == 0 {
    return false
  }
  for ex in exclude {
    let want = @moonucd.lower(ex)
    for t in tags {
      if @moonucd.lower(t) == want {
        return true
      }
    }
  }
  false
}

///|
/// Tokenize text into lowercase Unicode alphanumeric tokens.
pub fn tokenize(text : String) -> Array[String] {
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
