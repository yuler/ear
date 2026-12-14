use crate::types::CaptionCue;
use crate::youtube::WATCH_UA;
use serde_json::Value;
use std::io::Write;
use std::process::{Command, Stdio};

const MAX_BATCH_CHARS: usize = 2_800;
const MAX_BATCH_CUES: usize = 40;

/// Extract the `tlang` query parameter value from a YouTube timedtext URL, if present.
pub fn extract_tlang_from_url(url: &str) -> Option<String> {
    let query = url.split_once('?')?.1;
    for pair in query.split('&') {
        if let Some(val) = pair.strip_prefix("tlang=") {
            let trimmed = val.trim();
            if !trimmed.is_empty() {
                return Some(percent_decode(trimmed));
            }
        }
    }
    None
}

/// Remove any `tlang=...` query parameter from a YouTube timedtext URL.
pub fn strip_tlang_from_url(url: &str) -> String {
    let Some((prefix, query)) = url.split_once('?') else {
        return url.to_string();
    };
    let kept: Vec<&str> = query
        .split('&')
        .filter(|p| !p.is_empty() && !p.starts_with("tlang="))
        .collect();
    if kept.is_empty() {
        prefix.to_string()
    } else {
        format!("{prefix}?{}", kept.join("&"))
    }
}

/// Map YouTube `tlang` codes to Google Translate `tl` codes.
pub fn normalize_google_translate_lang(lang: &str) -> String {
    match lang.trim().to_ascii_lowercase().as_str() {
        "zh-hans" | "zh-cn" | "zh" => "zh-CN".to_string(),
        "zh-hant" | "zh-tw" | "zh-hk" => "zh-TW".to_string(),
        _ => lang.trim().to_string(),
    }
}

fn percent_decode(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex) = std::str::from_utf8(&bytes[i + 1..i + 3]) {
                if let Ok(b) = u8::from_str_radix(hex, 16) {
                    out.push(b);
                    i += 3;
                    continue;
                }
            }
        }
        if bytes[i] == b'+' {
            out.push(b' ');
        } else {
            out.push(bytes[i]);
        }
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn form_urlencode(input: &str) -> String {
    let mut out = String::with_capacity(input.len() * 2);
    for b in input.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char);
            }
            b' ' => out.push('+'),
            _ => {
                out.push('%');
                out.push_str(&format!("{b:02X}"));
            }
        }
    }
    out
}

/// Parse the `translate.googleapis.com/translate_a/single` JSON array response.
pub fn parse_google_translate_response(raw_json: &str) -> Result<String, String> {
    let root: Value = serde_json::from_str(raw_json)
        .map_err(|e| format!("Failed to parse translation JSON: {e}"))?;
    let segments = root
        .as_array()
        .and_then(|arr| arr.first())
        .and_then(|v| v.as_array())
        .ok_or_else(|| "Unexpected translation response shape".to_string())?;

    let mut combined = String::new();
    for seg in segments {
        if let Some(piece) = seg.as_array().and_then(|s| s.first()).and_then(|v| v.as_str()) {
            combined.push_str(piece);
        }
    }
    Ok(combined)
}

fn post_google_translate(text: &str, tl: &str) -> Result<String, String> {
    let url = format!(
        "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl={}&dt=t",
        form_urlencode(tl)
    );
    let body = format!("q={}", form_urlencode(text));

    let mut child = Command::new("curl")
        .args([
            "-sS",
            "-L",
            "--proto",
            "=https",
            "--fail",
            "--max-time",
            "20",
            "-X",
            "POST",
            "-A",
            WATCH_UA,
            "-H",
            "Content-Type: application/x-www-form-urlencoded; charset=utf-8",
            "--data-binary",
            "@-",
            &url,
        ])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("failed to spawn curl for translation: {e}"))?;

    if let Some(mut stdin) = child.stdin.take() {
        stdin
            .write_all(body.as_bytes())
            .map_err(|e| format!("failed to write translation payload: {e}"))?;
    }

    let out = child
        .wait_with_output()
        .map_err(|e| format!("failed waiting for curl translation: {e}"))?;
    if !out.status.success() {
        return Err(format!(
            "Translation HTTP POST failed: {}",
            String::from_utf8_lossy(&out.stderr).trim()
        ));
    }

    let raw = String::from_utf8_lossy(&out.stdout);
    parse_google_translate_response(&raw)
}

fn translate_lines_with<F>(lines: &[String], translator: &F) -> Result<Vec<String>, String>
where
    F: Fn(&str) -> Result<String, String>,
{
    if lines.is_empty() {
        return Ok(Vec::new());
    }
    let joined = lines.join("\n");
    let translated = translator(&joined)?;
    let out_lines: Vec<String> = translated
        .split('\n')
        .map(|s| s.trim().to_string())
        .collect();

    if out_lines.len() == lines.len() {
        return Ok(out_lines);
    }

    if lines.len() == 1 {
        let single = out_lines
            .into_iter()
            .filter(|s| !s.is_empty())
            .collect::<Vec<_>>()
            .join(" ");
        return Ok(vec![single]);
    }

    // Google Translate occasionally merges or splits a newline; bisect to recover exact 1:1 mapping.
    let mid = lines.len() / 2;
    let mut left = translate_lines_with(&lines[..mid], translator)?;
    let right = translate_lines_with(&lines[mid..], translator)?;
    left.extend(right);
    Ok(left)
}

/// Batch-translate caption cues into `target_lang`, preserving 1:1 timestamps.
pub fn translate_cues_with<F>(cues: &[CaptionCue], translator: F) -> Result<Vec<CaptionCue>, String>
where
    F: Fn(&str) -> Result<String, String>,
{
    if cues.is_empty() {
        return Ok(Vec::new());
    }

    let mut result = Vec::with_capacity(cues.len());
    let mut batch_cues: Vec<&CaptionCue> = Vec::new();
    let mut batch_lines: Vec<String> = Vec::new();
    let mut batch_chars = 0usize;

    let flush = |batch_cues: &mut Vec<&CaptionCue>,
                 batch_lines: &mut Vec<String>,
                 batch_chars: &mut usize,
                 result: &mut Vec<CaptionCue>|
     -> Result<(), String> {
        if batch_lines.is_empty() {
            return Ok(());
        }
        let translated = translate_lines_with(batch_lines, &translator)?;
        for (cue, text) in batch_cues.iter().zip(translated.into_iter()) {
            let trimmed = text.trim();
            result.push(CaptionCue {
                start_ms: cue.start_ms,
                end_ms: cue.end_ms,
                text: if trimmed.is_empty() {
                    cue.text.clone()
                } else {
                    trimmed.to_string()
                },
            });
        }
        batch_cues.clear();
        batch_lines.clear();
        *batch_chars = 0;
        Ok(())
    };

    for cue in cues {
        let clean = cue.text.replace('\n', " ").trim().to_string();
        let line_len = clean.len() + 1;
        if !batch_lines.is_empty()
            && (batch_lines.len() >= MAX_BATCH_CUES || batch_chars + line_len > MAX_BATCH_CHARS)
        {
            flush(&mut batch_cues, &mut batch_lines, &mut batch_chars, &mut result)?;
        }
        batch_cues.push(cue);
        batch_lines.push(clean);
        batch_chars += line_len;
    }

    flush(&mut batch_cues, &mut batch_lines, &mut batch_chars, &mut result)?;
    Ok(result)
}

/// Batch-translate caption cues via Google Translate (`translate.googleapis.com`).
pub fn translate_cues(cues: &[CaptionCue], target_lang: &str) -> Result<Vec<CaptionCue>, String> {
    let tl = normalize_google_translate_lang(target_lang);
    if tl.is_empty() {
        return Err("Missing target language for caption translation".to_string());
    }
    translate_cues_with(cues, |text| post_google_translate(text, &tl))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn extracts_and_strips_tlang_cleanly() {
        let url = "https://www.youtube.com/api/timedtext?v=abc&lang=en-GB&tlang=zh-Hans&fmt=json3";
        assert_eq!(extract_tlang_from_url(url).as_deref(), Some("zh-Hans"));
        assert_eq!(
            strip_tlang_from_url(url),
            "https://www.youtube.com/api/timedtext?v=abc&lang=en-GB&fmt=json3"
        );
        assert_eq!(
            extract_tlang_from_url("https://www.youtube.com/api/timedtext?v=abc&lang=en"),
            None
        );
    }

    #[test]
    fn normalizes_chinese_target_codes() {
        assert_eq!(normalize_google_translate_lang("zh-Hans"), "zh-CN");
        assert_eq!(normalize_google_translate_lang("zh-Hant"), "zh-TW");
        assert_eq!(normalize_google_translate_lang("ja"), "ja");
    }

    #[test]
    fn parses_google_translate_segments() {
        let raw = r#"[[["你好\n","Hello\n",null,null,10],["世界","world",null,null,10]],null,"en"]"#;
        assert_eq!(
            parse_google_translate_response(raw).expect("valid"),
            "你好\n世界"
        );
    }

    #[test]
    fn translate_cues_preserves_timestamps_and_bisects_on_line_mismatch() {
        let cues = vec![
            CaptionCue {
                start_ms: 0,
                end_ms: 1000,
                text: "Hello".into(),
            },
            CaptionCue {
                start_ms: 1000,
                end_ms: 2000,
                text: "World".into(),
            },
            CaptionCue {
                start_ms: 2000,
                end_ms: 3000,
                text: "Bye".into(),
            },
        ];

        // Simulate a batch mismatch when >2 lines are sent together; bisect should recover 1:1.
        let out = translate_cues_with(&cues, |input| {
            let lines: Vec<&str> = input.split('\n').collect();
            if lines.len() > 2 {
                Ok("merged single line".to_string())
            } else {
                Ok(lines
                    .into_iter()
                    .map(|l| format!("ZH:{l}"))
                    .collect::<Vec<_>>()
                    .join("\n"))
            }
        })
        .expect("translated");

        assert_eq!(out.len(), 3);
        assert_eq!(out[0].start_ms, 0);
        assert_eq!(out[0].text, "ZH:Hello");
        assert_eq!(out[1].start_ms, 1000);
        assert_eq!(out[1].text, "ZH:World");
        assert_eq!(out[2].start_ms, 2000);
        assert_eq!(out[2].text, "ZH:Bye");
    }
}
