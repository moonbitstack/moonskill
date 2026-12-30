// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
pub fn skill_name_length_valid(
  len : Int32,
) -> Bool where {
  proof_require: len >= 0 && len <= 256,
  proof_ensure: res => res == (len >= 1 && len <= 64),
} {
  len >= 1 && len <= 64
}

///|
pub fn skill_description_budget_valid(
  len : Int32,
) -> Bool where {
  proof_require: len >= 0 && len <= 4096,
  proof_ensure: res => res == (len >= 1 && len <= 1024),
} {
  len >= 1 && len <= 1024
}

///|
pub fn disclosure_tier_monotonic(
  tier1_meta : Int32,
  body_delta : Int32,
  asset_delta : Int32,
) -> Bool where {
  proof_require: tier1_meta >= 0 &&
  body_delta >= 0 &&
  asset_delta >= 0 &&
  tier1_meta <= 65536 &&
  body_delta <= 1048576 &&
  asset_delta <= 1048576,
  proof_ensure: res => res,
} {
  let tier2_body = tier1_meta + body_delta
  let tier3_bundle = tier2_body + asset_delta
  tier1_meta <= tier2_body && tier2_body <= tier3_bundle
}

///|
pub fn semver_order_antisymmetric(
  a_maj : Int32,
  a_min : Int32,
  a_pat : Int32,
  b_maj : Int32,
  b_min : Int32,
  b_pat : Int32,
) -> Bool where {
  proof_require: a_maj >= 0 &&
  a_min >= 0 &&
  a_pat >= 0 &&
  b_maj >= 0 &&
  b_min >= 0 &&
  b_pat >= 0 &&
  a_maj <= 1000 &&
  a_min <= 1000 &&
  a_pat <= 1000 &&
  b_maj <= 1000 &&
  b_min <= 1000 &&
  b_pat <= 1000,
  proof_ensure: res => res,
} {
  let cmp_ab = if a_maj != b_maj {
    if a_maj < b_maj {
      -1
    } else {
      1
    }
  } else if a_min != b_min {
    if a_min < b_min {
      -1
    } else {
      1
    }
  } else if a_pat != b_pat {
    if a_pat < b_pat {
      -1
    } else {
      1
    }
  } else {
    0
  }
  let cmp_ba = if b_maj != a_maj {
    if b_maj < a_maj {
      -1
    } else {
      1
    }
  } else if b_min != a_min {
    if b_min < a_min {
      -1
    } else {
      1
    }
  } else if b_pat != a_pat {
    if b_pat < a_pat {
      -1
    } else {
      1
    }
  } else {
    0
  }
  cmp_ab == -cmp_ba
}

///|
pub fn resource_budget_bounded(
  got : Int32,
  limit : Int32,
) -> Bool where {
  proof_require: got >= 0 && limit >= 0 && got <= 1048576 && limit <= 1048576,
  proof_ensure: res => res == (got <= limit),
} {
  got <= limit
}

///|
pub fn router_topk_bounded(
  k : Int32,
  corpus : Int32,
) -> Int32 where {
  proof_require: k >= 0 && corpus >= 0 && k <= 10000 && corpus <= 100000,
  proof_ensure: res => res >= 0 && res <= k && res <= corpus,
} {
  if k < corpus {
    k
  } else {
    corpus
  }
}

///|
/// Lazy tier-1 catalog read bytes never exceed `count * header_cap`.
pub fn lazy_l1_read_bounded(
  count : Int32,
  header_cap : Int32,
  actual_one : Int32,
) -> Bool where {
  proof_require: count >= 0 &&
  count <= 10000 &&
  header_cap >= 0 &&
  header_cap <= 65536 &&
  actual_one >= 0 &&
  actual_one <= header_cap,
  proof_ensure: res => res,
} {
  let total = count * actual_one
  let bound = count * header_cap
  total >= 0 && total <= bound
}

///|
/// Permission intersection obeys Deny-absorbing least-privilege monotonicity:
/// a capability is allowed only if allowed by both manifests and denied by neither.
pub fn permission_deny_absorbs(
  allow_a : Bool,
  deny_a : Bool,
  allow_b : Bool,
  deny_b : Bool,
) -> Bool where {
  proof_ensure: res => res == ((allow_a && allow_b) && !(deny_a || deny_b)),
} {
  let eff_allow = allow_a && allow_b
  let eff_deny = deny_a || deny_b
  eff_allow && !eff_deny
}

///|
/// Permission intersection is idempotent: `intersect(m, m) == m`.
pub fn permission_intersect_idempotent(
  allow : Bool,
  deny : Bool,
) -> Bool where {
  proof_ensure: res => res == (allow && !deny),
} {
  let eff_allow = allow && allow
  let eff_deny = deny || deny
  eff_allow && !eff_deny
}

///|
/// Greedy knapsack packing never exceeds `max_tokens`.
pub fn budget_pack_step_bounded(
  used : Int32,
  cost : Int32,
  max_tokens : Int32,
) -> Int32 where {
  proof_require: used >= 0 &&
  cost >= 0 &&
  max_tokens >= 0 &&
  used <= max_tokens &&
  cost <= 100000 &&
  max_tokens <= 1000000,
  proof_ensure: res => res >= used && res <= max_tokens,
} {
  if used + cost <= max_tokens {
    used + cost
  } else {
    used
  }
}

///|
/// Jail path depth invariant: entering a segment increments depth, `..` only
/// succeeds when depth > 0, so depth never goes negative (cannot escape root).
pub fn jail_depth_non_negative(
  depth : Int32,
  step_up : Bool,
) -> Int32 where {
  proof_require: depth >= 0 && depth <= 4096,
  proof_ensure: res => res >= 0,
} {
  if step_up {
    if depth > 0 {
      depth - 1
    } else {
      0
    }
  } else {
    depth + 1
  }
}

///|
/// `@moonknob` `Limits` merge semilattice is idempotent: combining a value with
/// itself under either `Wins::Base` or `Wins::Extra` preserves the value.
pub fn knob_merge_idempotent(
  v : Int32,
  extra_wins : Bool,
) -> Int32 where {
  proof_require: v >= 0 && v <= 1048576,
  proof_ensure: res => res == v,
} {
  if extra_wins {
    v
  } else {
    v
  }
}

///|
/// Higher RRF rank score corresponds strictly to smaller (better) rank index.
pub fn rrf_denom_strict_monotone(
  k : Int32,
  rank_a : Int32,
  rank_b : Int32,
) -> Bool where {
  proof_require: k >= 1 &&
  k <= 1000 &&
  rank_a >= 1 &&
  rank_b >= 1 &&
  rank_a < rank_b &&
  rank_b <= 100000,
  proof_ensure: res => res,
} {
  k + rank_a < k + rank_b
}
