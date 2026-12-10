use crate::cli::ParseArgs;
use crate::emit::emit_json;
use crate::types::ParsedVideoPayload;
use crate::youtube::{build_quality_options, extract_video_id, pick_best_audio, PlayerBundle};
use serde_json::json;

fn format_duration(ms: Option<u64>) -> String {
    let Some(ms) = ms else {
        return "—".to_string();
    };
    let total_sec = ms / 1000;
    let h = total_sec / 3600;
    let m = (total_sec / 60) % 60;
    let s = total_sec % 60;
    if h > 0 {
        format!("{h}:{m:02}:{s:02}")
    } else {
        format!("{m}:{s:02}")
    }
}

fn format_size(bytes: Option<u64>) -> String {
    let Some(b) = bytes else {
        return "—".to_string();
    };
    if b >= 1024 * 1024 * 1024 {
        format!("{:.2} GB", b as f64 / (1024.0 * 1024.0 * 1024.0))
    } else if b >= 1024 * 1024 {
        format!("{:.1} MB", b as f64 / (1024.0 * 1024.0))
    } else {
        format!("{} KB", (b / 1024).max(1))
    }
}

fn print_human_parse(payload: &ParsedVideoPayload) {
    println!("Title:    {}", payload.title);
    if let Some(ref author) = payload.author {
        println!("Channel:  {author}");
    }
    println!("Video ID: {}", payload.video_id);
    println!("Duration: {}", format_duration(payload.duration_ms));

    println!("\nQualities ({}):", payload.qualities.len());
    for q in &payload.qualities {
        println!("  - {:8}  {:>9}  ({})", q.id, format_size(q.size_bytes), q.ext);
    }

    println!("\nSubtitles ({}):", payload.caption_tracks.len());
    if payload.caption_tracks.is_empty() {
        println!("  (none)");
    } else {
        for t in &payload.caption_tracks {
            let kind = if t.is_auto { "CC" } else { "Manual" };
            println!("  - {:10}  [{}]  {}", t.track_id, kind, t.name);
        }
    }
}

pub fn run(args: &ParseArgs, as_json: bool) -> Result<(), String> {
    let video_id = extract_video_id(&args.target)
        .ok_or_else(|| "Not a valid YouTube URL or video ID".to_string())?;

    if as_json {
        emit_json(json!({
            "v": 1,
            "type": "progress",
            "stage": "connecting",
            "progress": 18,
            "message": format!("Connecting to YouTube ({video_id})...")
        }));
    }

    let bundle = PlayerBundle::fetch(&video_id);
    if !bundle.has_any() {
        return Err("Failed to retrieve YouTube player response".to_string());
    }

    if as_json {
        emit_json(json!({
            "v": 1,
            "type": "progress",
            "stage": "player",
            "progress": 52,
            "message": "Extracting video resolutions & audio streams..."
        }));
    }

    let details = bundle.video_details();
    let title = details
        .and_then(|d| d.get("title"))
        .and_then(|t| t.as_str())
        .unwrap_or(&video_id)
        .to_string();
    let author = details
        .and_then(|d| d.get("author"))
        .and_then(|a| a.as_str())
        .map(|a| a.to_string());
    let duration_ms = details
        .and_then(|d| d.get("lengthSeconds"))
        .and_then(|l| l.as_str())
        .and_then(|l| l.parse::<u64>().ok())
        .map(|sec| sec * 1000);

    let streaming = bundle.streaming_player().and_then(|p| p.get("streamingData"));
    let formats = streaming
        .and_then(|s| s.get("formats"))
        .and_then(|f| f.as_array())
        .cloned()
        .unwrap_or_default();
    let adaptive = streaming
        .and_then(|s| s.get("adaptiveFormats"))
        .and_then(|f| f.as_array())
        .cloned()
        .unwrap_or_default();

    let best_audio = pick_best_audio(&adaptive);
    let qualities = build_quality_options(&formats, &adaptive, best_audio.as_ref());

    if as_json {
        emit_json(json!({
            "v": 1,
            "type": "progress",
            "stage": "tracks",
            "progress": 84,
            "message": "Inspecting Manual & CC subtitle tracks..."
        }));
    }

    let default_video = qualities
        .iter()
        .find(|q| q.id == "720p")
        .or_else(|| qualities.iter().find(|q| q.mode == "video"));
    let dims_source = default_video
        .filter(|q| q.video_width.is_some() && q.video_height.is_some())
        .or_else(|| {
            qualities
                .iter()
                .find(|q| q.mode == "video" && q.video_width.is_some() && q.video_height.is_some())
        });

    let caption_tracks = bundle.caption_tracks();

    let payload = ParsedVideoPayload {
        video_id: video_id.clone(),
        title,
        author,
        duration_ms,
        thumbnail_url: format!("https://i.ytimg.com/vi/{video_id}/hqdefault.jpg"),
        audio_url: best_audio.as_ref().map(|a| a.0.clone()),
        audio_mime_type: best_audio.as_ref().map(|a| a.1.clone()),
        video_url: default_video.and_then(|q| q.video_url.clone()),
        video_mime_type: default_video.map(|q| q.mime_type.clone()),
        video_width: dims_source.and_then(|q| q.video_width),
        video_height: dims_source.and_then(|q| q.video_height),
        qualities,
        caption_tracks,
    };

    if as_json {
        emit_json(json!({
            "v": 1,
            "type": "result",
            "progress": 100,
            "video": payload
        }));
    } else {
        print_human_parse(&payload);
    }
    Ok(())
}
