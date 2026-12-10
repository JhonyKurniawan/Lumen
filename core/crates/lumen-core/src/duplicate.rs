use std::collections::HashSet;
use std::path::Path;

use lumen_db::Database;
use lumen_model::{MediaDetails, MediaRef};

use crate::extensions::CoreError;
use crate::library::parse_kind;

#[derive(Debug, Clone, PartialEq)]
pub struct LibraryDuplicateMatch {
    pub media: MediaRef,
    pub details: Option<MediaDetails>,
    pub episode_count: u32,
    pub match_reason: String,
    pub similarity_percent: u8,
}

#[derive(Debug, Clone)]
struct CandidateTitle {
    raw: String,
    norm: String,
    is_primary: bool,
}

pub fn find_library_duplicates(
    db_path: &Path,
    media: &MediaRef,
    extra_titles: &[String],
    synopsis: Option<&str>,
) -> Result<Vec<LibraryDuplicateMatch>, CoreError> {
    let incoming = collect_candidates(&media.title, extra_titles, synopsis);
    if incoming.is_empty() {
        return Ok(Vec::new());
    }

    let db = Database::open(db_path)?;
    let mut stmt = db.connection().prepare(
        "SELECT m.id, m.source_id, m.remote_id, m.kind, m.title, m.cover_url, m.url, m.duration,
                m.details_json,
                (SELECT COUNT(*) FROM episode e WHERE e.media_id = m.id) AS ep_count
         FROM library_entry le
         INNER JOIN media m ON m.id = le.media_id
         WHERE m.kind = ?1
           AND NOT (m.source_id = ?2 AND m.remote_id = ?3)",
    )?;

    let rows = stmt
        .query_map(
            rusqlite::params![media.kind.as_str(), media.source_id, media.id],
            |row| {
                let k: String = row.get(3)?;
                Ok((
                    MediaRef {
                        source_id: row.get(1)?,
                        id: row.get(2)?,
                        kind: parse_kind(&k),
                        title: row.get(4)?,
                        cover_url: row.get(5)?,
                        url: row.get(6)?,
                        duration: row.get(7)?,
                    },
                    row.get::<_, Option<String>>(8)?,
                    row.get::<_, u32>(9)?,
                ))
            },
        )?
        .collect::<Result<Vec<_>, _>>()?;

    let mut matches = Vec::new();
    for (existing_ref, details_json, episode_count) in rows {
        let parsed_details = details_json
            .as_deref()
            .and_then(|raw| serde_json::from_str::<MediaDetails>(raw).ok());
        let existing_synopsis = parsed_details.as_ref().and_then(|d| d.synopsis.as_deref());
        let existing_candidates = collect_candidates(&existing_ref.title, &[], existing_synopsis);
        if let Some((score, reason)) = best_match(&incoming, &existing_candidates) {
            matches.push(LibraryDuplicateMatch {
                media: existing_ref,
                details: parsed_details,
                episode_count,
                match_reason: reason.to_string(),
                similarity_percent: score,
            });
        }
    }

    matches.sort_by(|a, b| {
        b.similarity_percent
            .cmp(&a.similarity_percent)
            .then_with(|| a.media.title.cmp(&b.media.title))
    });
    matches.truncate(5);
    Ok(matches)
}

fn collect_candidates(
    primary: &str,
    extra_titles: &[String],
    synopsis: Option<&str>,
) -> Vec<CandidateTitle> {
    let mut out = Vec::new();
    let mut seen = HashSet::new();
    let mut push = |raw: &str, is_primary: bool| {
        let trimmed = raw.trim();
        let norm = normalize_title(trimmed);
        if norm.len() < 3 || !seen.insert(norm.clone()) {
            return;
        }
        out.push(CandidateTitle {
            raw: trimmed.to_string(),
            norm,
            is_primary,
        });
    };

    push(primary, true);
    for alt in extract_inline_aliases(primary) {
        push(&alt, false);
    }
    for extra in extra_titles {
        push(extra, false);
        for alt in extract_inline_aliases(extra) {
            push(&alt, false);
        }
    }
    if let Some(syn) = synopsis {
        for alt in extract_synopsis_aliases(syn) {
            push(&alt, false);
        }
    }
    out
}

fn extract_inline_aliases(title: &str) -> Vec<String> {
    let mut aliases = Vec::new();
    for sep in [" / ", " | "] {
        if title.contains(sep) {
            for part in title.split(sep) {
                let p = part.trim();
                if p.len() >= 3 {
                    aliases.push(p.to_string());
                }
            }
        }
    }
    // Extract parenthesized alternative titles like "Sousou no Frieren (Frieren: Beyond Journey's End)"
    // while ignoring short release/quality tags like "(2024)" or "(Sub Indo)".
    for (open, close) in [('(', ')'), ('[', ']')] {
        let mut rest = title;
        while let Some(start) = rest.find(open) {
            let after = &rest[start + open.len_utf8()..];
            let Some(end) = after.find(close) else {
                break;
            };
            let inside = after[..end].trim();
            if !is_noise_tag(inside) && inside.len() >= 4 {
                aliases.push(inside.to_string());
                let outside = format!("{} {}", rest[..start].trim(), after[end + 1..].trim());
                if outside.trim().len() >= 3 {
                    aliases.push(outside.trim().to_string());
                }
            }
            rest = &after[end + close.len_utf8()..];
        }
    }
    aliases
}

fn extract_synopsis_aliases(synopsis: &str) -> Vec<String> {
    const PREFIXES: &[&str] = &[
        "alternative:",
        "alternatives:",
        "alternative title:",
        "alternative titles:",
        "synonyms:",
        "synonym:",
        "japanese:",
        "english:",
        "romaji:",
        "judul alternatif:",
        "nama lain:",
        "other name:",
        "other names:",
        "alias:",
    ];
    let mut aliases = Vec::new();
    for line in synopsis.lines() {
        let trimmed = line.trim();
        let lower = trimmed.to_lowercase();
        for prefix in PREFIXES {
            if lower.starts_with(prefix) {
                let value = trimmed[prefix.len()..].trim();
                for part in value.split([',', ';', '/', '|']) {
                    let clean = part.trim();
                    if clean.len() >= 3 && !is_noise_tag(clean) {
                        aliases.push(clean.to_string());
                    }
                }
                break;
            }
        }
    }
    aliases
}

fn is_noise_tag(raw: &str) -> bool {
    let lower = raw.trim().to_lowercase();
    if lower.is_empty() || lower.chars().all(|c| c.is_ascii_digit()) {
        return true;
    }
    matches!(
        lower.as_str(),
        "sub indo"
            | "subtitle indonesia"
            | "indo sub"
            | "batch"
            | "tv"
            | "ova"
            | "ona"
            | "movie"
            | "bd"
            | "bluray"
            | "uncensored"
            | "censored"
            | "hd"
            | "fhd"
            | "1080p"
            | "720p"
            | "480p"
            | "360p"
    )
}

pub fn normalize_title(raw: &str) -> String {
    let mut cleaned = String::with_capacity(raw.len());
    for ch in raw.chars() {
        if ch.is_alphanumeric() {
            for lc in ch.to_lowercase() {
                cleaned.push(lc);
            }
        } else {
            cleaned.push(' ');
        }
    }

    let raw_tokens: Vec<&str> = cleaned.split_whitespace().collect();
    let mut tokens: Vec<String> = Vec::with_capacity(raw_tokens.len());
    let mut i = 0;
    while i < raw_tokens.len() {
        let t = raw_tokens[i];
        let next = raw_tokens.get(i + 1).copied();
        // Strip multi-word scraper suffixes ("sub indo", "subtitle indonesia", "blu ray").
        if (t == "sub" && next == Some("indo"))
            || (t == "indo" && next == Some("sub"))
            || (t == "subtitle" && next == Some("indonesia"))
            || (t == "blu" && next == Some("ray"))
        {
            i += 2;
            continue;
        }
        // Normalize "season 2" -> "s2", "2nd season" -> "s2", "part 2" -> "p2".
        if t == "season" {
            if let Some(n) = next.and_then(parse_ordinal_or_num) {
                tokens.push(format!("s{n}"));
                i += 2;
                continue;
            }
        }
        if next == Some("season") {
            if let Some(n) = parse_ordinal_or_num(t) {
                tokens.push(format!("s{n}"));
                i += 2;
                continue;
            }
        }
        if matches!(t, "part" | "cour") {
            if let Some(n) = next.and_then(parse_ordinal_or_num) {
                tokens.push(format!("p{n}"));
                i += 2;
                continue;
            }
        }
        if matches!(
            t,
            "batch" | "bd" | "bluray" | "hd" | "fhd" | "1080p" | "720p" | "480p" | "360p"
        ) {
            i += 1;
            continue;
        }
        tokens.push(t.to_string());
        i += 1;
    }
    tokens.join(" ")
}

fn parse_ordinal_or_num(tok: &str) -> Option<u32> {
    let trimmed = tok
        .trim_end_matches("st")
        .trim_end_matches("nd")
        .trim_end_matches("rd")
        .trim_end_matches("th");
    if let Ok(n) = trimmed.parse::<u32>() {
        if (1..=30).contains(&n) {
            return Some(n);
        }
    }
    match tok {
        "ii" => Some(2),
        "iii" => Some(3),
        "iv" => Some(4),
        "v" => Some(5),
        _ => None,
    }
}

fn extract_installment_marker(norm: &str) -> Option<String> {
    for tok in norm.split_whitespace().rev().take(2) {
        if (tok.starts_with('s') || tok.starts_with('p'))
            && tok.len() >= 2
            && tok[1..].chars().all(|c| c.is_ascii_digit())
        {
            return Some(tok.to_string());
        }
        if let Ok(n) = tok.parse::<u32>() {
            if (2..=20).contains(&n) {
                return Some(format!("s{n}"));
            }
        }
    }
    None
}

fn best_match(
    incoming: &[CandidateTitle],
    existing: &[CandidateTitle],
) -> Option<(u8, &'static str)> {
    let mut best: Option<(u8, &'static str)> = None;
    for a in incoming {
        let marker_a = extract_installment_marker(&a.norm);
        for b in existing {
            let marker_b = extract_installment_marker(&b.norm);
            if marker_a != marker_b {
                // Guard against matching Season 1 with Season 2 or Part 1 with Part 2.
                continue;
            }
            let candidate = if a.norm == b.norm {
                if a.is_primary && b.is_primary {
                    if a.raw.eq_ignore_ascii_case(&b.raw) {
                        (100u8, "Judul sama persis")
                    } else {
                        (98u8, "Mirip (beda tanda baca/format)")
                    }
                } else {
                    (96u8, "Judul alternatif cocok")
                }
            } else if a.norm.len() >= 5 && b.norm.len() >= 5 {
                let sim = combined_similarity(&a.norm, &b.norm);
                if sim >= 0.84 {
                    let pct = (sim * 100.0).round().clamp(84.0, 97.0) as u8;
                    let reason = if a.is_primary && b.is_primary {
                        "Judul sangat mirip"
                    } else {
                        "Judul alternatif mirip"
                    };
                    (pct, reason)
                } else {
                    continue;
                }
            } else {
                continue;
            };
            if best.is_none_or(|(s, _)| candidate.0 > s) {
                best = Some(candidate);
            }
        }
    }
    best
}

fn combined_similarity(a: &str, b: &str) -> f64 {
    let lev = normalized_levenshtein(a, b);
    let ta: HashSet<&str> = a.split_whitespace().collect();
    let tb: HashSet<&str> = b.split_whitespace().collect();
    let inter = ta.intersection(&tb).count() as f64;
    let union = ta.union(&tb).count().max(1) as f64;
    let jaccard = inter / union;
    lev.max(jaccard * 0.96)
}

fn normalized_levenshtein(a: &str, b: &str) -> f64 {
    let ca: Vec<char> = a.chars().collect();
    let cb: Vec<char> = b.chars().collect();
    let max_len = ca.len().max(cb.len());
    if max_len == 0 {
        return 1.0;
    }
    let mut prev: Vec<usize> = (0..=cb.len()).collect();
    let mut curr = vec![0usize; cb.len() + 1];
    for (i, &ch_a) in ca.iter().enumerate() {
        curr[0] = i + 1;
        for (j, &ch_b) in cb.iter().enumerate() {
            let cost = usize::from(ch_a != ch_b);
            curr[j + 1] = (prev[j + 1] + 1).min(curr[j] + 1).min(prev[j] + cost);
        }
        std::mem::swap(&mut prev, &mut curr);
    }
    1.0 - (prev[cb.len()] as f64 / max_len as f64)
}

#[cfg(test)]
mod tests {
    use lumen_model::{Episode, MediaKind};
    use tempfile::TempDir;

    use super::*;
    use crate::library::{add_to_library, upsert_episodes, upsert_media};

    #[test]
    fn detects_punctuation_alt_titles_fuzzy_and_guards_seasons() {
        let tmp = TempDir::new().expect("temp dir");
        let db_path = tmp.path().join("lumen.db");

        let frieren = MediaRef {
            source_id: "otakudesu".to_string(),
            id: "frieren-s1".to_string(),
            kind: MediaKind::Anime,
            title: "Frieren: Beyond Journey's End".to_string(),
            cover_url: None,
            url: "https://otakudesu.blog/anime/frieren".to_string(),
            duration: None,
        };
        let frieren_details = MediaDetails {
            reference: frieren.clone(),
            synopsis: Some("Japanese: Sousou no Frieren\nKisah penyihir elf.".to_string()),
            genres: vec!["Fantasy".to_string()],
            status: Some("Completed".to_string()),
            year: Some(2023),
            rating: Some(9.1),
            duration: Some("24 menit".to_string()),
            uploader: None,
            schedule_hint: None,
        };
        let mid = upsert_media(&db_path, &frieren, Some(&frieren_details)).expect("upsert");
        upsert_episodes(
            &db_path,
            mid,
            &[Episode {
                id: "ep-1".to_string(),
                number: 1.0,
                title: Some("Ep 1".to_string()),
                released_at: None,
            }],
        )
        .expect("eps");
        add_to_library(&db_path, &frieren, &[]).expect("add");

        // 1. Different punctuation (",", missing colon/apostrophe) + scraper suffix.
        let punct_variant = MediaRef {
            source_id: "samehadaku".to_string(),
            id: "frieren-sub-indo".to_string(),
            kind: MediaKind::Anime,
            title: "Frieren, Beyond Journeys End Sub Indo".to_string(),
            cover_url: None,
            url: "https://samehadaku.test/frieren".to_string(),
            duration: None,
        };
        let m1 = find_library_duplicates(&db_path, &punct_variant, &[], None).expect("m1");
        assert_eq!(m1.len(), 1);
        assert_eq!(m1[0].media.source_id, "otakudesu");
        assert_eq!(m1[0].episode_count, 1);
        assert!(m1[0].similarity_percent >= 95);

        // 2. Alternative title match ("Sousou no Frieren" matches synopsis Japanese alt title).
        let alt_variant = MediaRef {
            source_id: "samehadaku".to_string(),
            id: "sousou-no-frieren".to_string(),
            kind: MediaKind::Anime,
            title: "Sousou no Frieren".to_string(),
            cover_url: None,
            url: "https://samehadaku.test/sousou".to_string(),
            duration: None,
        };
        let m2 = find_library_duplicates(&db_path, &alt_variant, &[], None).expect("m2");
        assert_eq!(m2.len(), 1);
        assert_eq!(m2[0].match_reason, "Judul alternatif cocok");

        // 3. Different season must NOT trigger false duplicate!
        let season2 = MediaRef {
            source_id: "samehadaku".to_string(),
            id: "frieren-s2".to_string(),
            kind: MediaKind::Anime,
            title: "Frieren: Beyond Journey's End Season 2".to_string(),
            cover_url: None,
            url: "https://samehadaku.test/frieren-s2".to_string(),
            duration: None,
        };
        let m3 = find_library_duplicates(&db_path, &season2, &[], None).expect("m3");
        assert!(m3.is_empty(), "Season 2 should not falsely match Season 1");

        // 4. Same source + same remote_id (re-editing existing item) is excluded.
        let m4 = find_library_duplicates(&db_path, &frieren, &[], None).expect("m4");
        assert!(m4.is_empty());
    }
}
