pub mod checkpoint;
pub mod library_sync;
pub mod lock;
pub mod secondary_captions;
pub mod source;
pub mod transfer;

use crate::cli::DownloadArgs;
use crate::commands::download::checkpoint::PartCheckpoint;
use crate::commands::download::library_sync::{
    fetch_and_save_captions, find_existing_ready_media, get_default_downloads_dir, get_library_dir,
    sync_entry_error, sync_entry_paused, sync_entry_progress, sync_entry_ready, LibraryEntrySync,
    ReadyEntryParams,
};
use crate::commands::download::lock::{DownloadLock, DownloadLockError};
use crate::commands::download::secondary_captions::{
    fetch_and_save_secondary_captions, SavedSecondaryCaptions,
};
use crate::commands::download::source::{fallback_yt_dlp, refresh_stream_url, resolve_streams};
use crate::commands::download::transfer::{
    download_stream_parallel, download_stream_sequential, probe_remote_size, StreamDownloadParams,
};
use crate::commands::ffmpeg_dep::{resolve_ffmpeg, FFMPEG_NOT_FOUND};
use crate::commands::probe::probe_video_dimensions;
use crate::emit::emit_json;
use crate::youtube::{extract_video_id, is_valid_id};
use serde_json::json;
use std::fs;
use std::io::Write;
use std::path::PathBuf;
use std::process::Command;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, RwLock};
use std::thread;
use std::time::{Duration, Instant};

// DownloadLock & process liveness helpers live in `./lock.rs`.

fn format_human_bytes(bytes: u64) -> String {
    if bytes >= 1024 * 1024 * 1024 {
        format!("{:.2} GB", bytes as f64 / (1024.0 * 1024.0 * 1024.0))
    } else if bytes >= 1024 * 1024 {
        format!("{:.1} MB", bytes as f64 / (1024.0 * 1024.0))
    } else if bytes >= 1024 {
        format!("{:.0} KB", bytes as f64 / 1024.0)
    } else {
        format!("{bytes} B")
    }
}

pub fn run(args: &DownloadArgs, as_json: bool) -> Result<(), String> {
    let raw_target = args.target.trim();
    let video_id = if let Some(id) = extract_video_id(raw_target) {
        id
    } else {
        raw_target.to_string()
    };
    let mut output_str = args
        .output
        .as_ref()
        .map(|p| p.to_string_lossy().to_string())
        .unwrap_or_default();
    let mut video_url = args
        .video_url
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let mut audio_url = args
        .audio_url
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let quality = args.quality.as_str().to_string();
    let concurrency: usize = args.concurrency.clamp(1, 16);
    let no_captions = args.no_captions;
    let caption_track = args
        .caption_track
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let secondary_caption_track = args
        .secondary_caption_track
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let no_library_sync = args.no_library_sync;
    let library_dir_override = args.library_dir.clone();
    let download_source = args.source.as_str();

    if video_id.is_empty() && video_url.is_none() && audio_url.is_none() {
        return Err("Missing video ID or URL.".to_string());
    }

    if !video_id.is_empty() && !is_valid_id(&video_id) {
        return Err(format!("Invalid video ID: {video_id}"));
    }

    let is_audio_only = quality == "audio";
    let ext = if is_audio_only { "m4a" } else { "mp4" };

    if output_str.is_empty() {
        let base = if !video_id.is_empty() {
            &video_id
        } else {
            "media"
        };
        let dl_dir = get_default_downloads_dir();
        output_str = dl_dir
            .join(format!("{base}.{ext}"))
            .to_string_lossy()
            .to_string();
    }

    let output_path = PathBuf::from(&output_str);
    if let Some(parent) = output_path.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("mkdir {}: {e}", parent.display()))?;
    }
    let _download_lock = match DownloadLock::acquire(&output_path, download_source) {
        Ok(guard) => guard,
        Err(err) => {
            let msg = err.to_string();
            if as_json {
                if let DownloadLockError::AlreadyInProgress { holder, .. } = &err {
                    emit_json(json!({
                        "v": 1,
                        "type": "error",
                        "code": "already_in_progress",
                        "message": msg,
                        "holderPid": holder.as_ref().map(|h| h.pid),
                        "holderSource": holder.as_ref().map(|h| h.source.as_str()),
                    }));
                }
            }
            return Err(msg);
        }
    };

    let library_dir = if no_library_sync {
        None
    } else {
        library_dir_override.or_else(get_library_dir)
    };

    if !args.force {
        let existing_hit = if let Some(ref lib_dir) = library_dir {
            if !video_id.is_empty() {
                find_existing_ready_media(lib_dir, &video_id).map(|m| {
                    (
                        m.media_path,
                        m.size_bytes,
                        m.entry.video_width,
                        m.entry.video_height,
                        m.entry.quality,
                    )
                })
            } else {
                None
            }
        } else if let Ok(meta) = fs::metadata(&output_path) {
            if meta.is_file() && meta.len() > 0 {
                Some((output_path.clone(), meta.len(), None, None, None))
            } else {
                None
            }
        } else {
            None
        };

        if let Some((existing_path, existing_size, width, height, existing_quality)) = existing_hit {
            if as_json {
                emit_json(json!({
                    "v": 1,
                    "type": "done",
                    "alreadyExists": true,
                    "percent": 100.0,
                    "path": existing_path.to_string_lossy(),
                    "sizeBytes": existing_size,
                    "videoWidth": width,
                    "videoHeight": height,
                    "quality": existing_quality
                }));
            } else {
                println!(
                    "Already downloaded: {} ({}) — use --force to re-download",
                    existing_path.display(),
                    format_human_bytes(existing_size)
                );
            }
            return Ok(());
        }
    }

    let resolved = resolve_streams(&video_id, &quality);
    let video_title = resolved.video_title;
    if video_url.is_none() {
        video_url = resolved.video_url;
    }
    if audio_url.is_none() {
        audio_url = resolved.audio_url;
    }
    let thumbnail_url = resolved.thumbnail_url;
    let player_json = resolved.player_json;
    let resolved_dims = resolved.video_width.zip(resolved.video_height);

    // Initialize or update library entry with state: downloading
    if let Some(ref lib_dir) = library_dir {
        if !video_id.is_empty() {
            let mut entry = LibraryEntrySync::load_or_new(
                lib_dir,
                &video_id,
                &video_title,
                &quality,
                thumbnail_url.clone(),
            );
            entry.video_path = if is_audio_only {
                None
            } else {
                Some(output_path.to_string_lossy().to_string())
            };
            entry.audio_path = if is_audio_only {
                Some(output_path.to_string_lossy().to_string())
            } else {
                None
            };
            if !is_audio_only {
                if let Some((w, h)) = resolved_dims {
                    entry.video_width = Some(w);
                    entry.video_height = Some(h);
                }
            }
            entry.state = "downloading".to_string();
            entry.source = Some(download_source.to_string());
            let _ = entry.save(lib_dir);
        }
    }

    if as_json {
        emit_json(json!({
            "v": 1,
            "type": "progress",
            "stage": "starting",
            "percent": 2.0,
            "downloadedBytes": 0,
            "totalBytes": 0,
            "speedBps": 0,
            "etaSeconds": null
        }));
    } else {
        eprintln!(
            "Downloading {} ({}) -> {}",
            if video_title.is_empty() {
                video_id.as_str()
            } else {
                video_title.as_str()
            },
            quality,
            output_path.display()
        );
    }

    let v_size = video_url.as_deref().and_then(probe_remote_size);
    let a_size = audio_url.as_deref().and_then(probe_remote_size);
    let total_bytes = v_size.unwrap_or(0) + a_size.unwrap_or(0);

    let video_part = output_path.with_extension("video.part");
    let audio_part = output_path.with_extension("audio.part");
    let mux_part = output_path.with_extension(format!("mux.{}.mp4", std::process::id()));
    if args.force {
        let _ = fs::remove_file(&video_part);
        let _ = fs::remove_file(&audio_part);
        PartCheckpoint::cleanup(&video_part);
        PartCheckpoint::cleanup(&audio_part);
    }

    let global_downloaded = Arc::new(AtomicU64::new(0));
    let failed = Arc::new(AtomicBool::new(false));
    let finished_transfer = Arc::new(AtomicBool::new(false));

    // Live telemetry reporter thread
    let rep_downloaded = Arc::clone(&global_downloaded);
    let rep_done = Arc::clone(&finished_transfer);
    let rep_lib_dir = library_dir.clone();
    let rep_vid = video_id.clone();

    let reporter = thread::spawn(move || {
        let start_inst = Instant::now();
        let mut last_inst = start_inst;
        let mut last_bytes = 0u64;
        let mut smoothed_speed = 0.0f64;

        while !rep_done.load(Ordering::Relaxed) {
            thread::sleep(Duration::from_millis(150));
            if rep_done.load(Ordering::Relaxed) {
                break;
            }
            let now = Instant::now();
            let dt = now.duration_since(last_inst).as_secs_f64();
            let cur_bytes = rep_downloaded.load(Ordering::Relaxed);
            if dt >= 0.08 {
                let delta = cur_bytes.saturating_sub(last_bytes);
                let inst_speed = (delta as f64) / dt;
                if smoothed_speed <= 1.0 {
                    smoothed_speed = inst_speed;
                } else {
                    smoothed_speed = smoothed_speed * 0.65 + inst_speed * 0.35;
                }
                last_bytes = cur_bytes;
                last_inst = now;
            }

            let pct = if total_bytes > 0 {
                // Real byte ratio; 100 is reserved for the finished state.
                ((cur_bytes as f64 / total_bytes as f64) * 100.0).clamp(2.0, 99.0)
            } else {
                50.0
            };
            let eta_seconds = if total_bytes > cur_bytes && smoothed_speed > 1024.0 {
                Some(((total_bytes - cur_bytes) as f64 / smoothed_speed).ceil() as u64)
            } else {
                None
            };

            let rounded_pct = (pct * 10.0).round() / 10.0;
            let speed_bps = smoothed_speed.round() as u64;

            if as_json {
                emit_json(json!({
                    "v": 1,
                    "type": "progress",
                    "stage": "downloading",
                    "percent": rounded_pct,
                    "downloadedBytes": cur_bytes,
                    "totalBytes": total_bytes,
                    "speedBps": speed_bps,
                    "etaSeconds": eta_seconds
                }));
            } else {
                let speed_str = if speed_bps > 0 {
                    format!("{}/s", format_human_bytes(speed_bps))
                } else {
                    "—".to_string()
                };
                let size_str = if total_bytes > 0 {
                    format!(
                        "{} / {}",
                        format_human_bytes(cur_bytes),
                        format_human_bytes(total_bytes)
                    )
                } else {
                    format_human_bytes(cur_bytes)
                };
                eprint!("\r  {:>5.1}%  {}  {}   ", rounded_pct, size_str, speed_str);
                let _ = std::io::stderr().flush();
            }

            if let Some(ref lib) = rep_lib_dir {
                if !rep_vid.is_empty() {
                    sync_entry_progress(
                        lib,
                        &rep_vid,
                        cur_bytes,
                        total_bytes,
                        rounded_pct,
                        speed_bps,
                        eta_seconds,
                    );
                }
            }
        }
    });

    let mut transfer_res: Result<(), String> = Ok(());

    // Helper for URL refresh
    let vid_for_refresh = video_id.clone();
    let quality_for_refresh = quality.clone();
    let make_url_refresher =
        move |is_video: bool| -> Arc<dyn Fn() -> Option<String> + Send + Sync> {
            let vid = vid_for_refresh.clone();
            let qid = quality_for_refresh.clone();
            Arc::new(move || refresh_stream_url(&vid, &qid, is_video))
        };

    if let Some(ref vurl) = video_url {
        let url_state = Arc::new(RwLock::new(vurl.clone()));
        let refresher = if !video_id.is_empty() {
            Some(make_url_refresher(true))
        } else {
            None
        };

        transfer_res = if let Some(vs) = v_size {
            download_stream_parallel(StreamDownloadParams {
                video_id: &video_id,
                stream_type: "video",
                dest: &video_part,
                total_size: vs,
                concurrency,
                global_downloaded: &global_downloaded,
                failed: &failed,
                url_state,
                url_refresher: refresher,
                on_progress: None,
            })
        } else {
            download_stream_sequential(StreamDownloadParams {
                video_id: &video_id,
                stream_type: "video",
                dest: &video_part,
                total_size: 0,
                concurrency: 1,
                global_downloaded: &global_downloaded,
                failed: &failed,
                url_state,
                url_refresher: refresher,
                on_progress: None,
            })
        };
    }

    if transfer_res.is_ok() {
        if let Some(ref aurl) = audio_url {
            let url_state = Arc::new(RwLock::new(aurl.clone()));
            let refresher = if !video_id.is_empty() {
                Some(make_url_refresher(false))
            } else {
                None
            };

            transfer_res = if let Some(asize) = a_size {
                download_stream_parallel(StreamDownloadParams {
                    video_id: &video_id,
                    stream_type: "audio",
                    dest: &audio_part,
                    total_size: asize,
                    concurrency,
                    global_downloaded: &global_downloaded,
                    failed: &failed,
                    url_state,
                    url_refresher: refresher,
                    on_progress: None,
                })
            } else {
                download_stream_sequential(StreamDownloadParams {
                    video_id: &video_id,
                    stream_type: "audio",
                    dest: &audio_part,
                    total_size: 0,
                    concurrency: 1,
                    global_downloaded: &global_downloaded,
                    failed: &failed,
                    url_state,
                    url_refresher: refresher,
                    on_progress: None,
                })
            };
        }
    }

    finished_transfer.store(true, Ordering::Relaxed);
    let _ = reporter.join();

    if let Err(ref e) = transfer_res {
        // Record paused or error state into library entry
        if let Some(ref lib) = library_dir {
            if !video_id.is_empty() {
                sync_entry_paused(lib, &video_id, e);
            }
        }
        return Err(format!("Download failed or paused: {e}"));
    }

    if video_url.is_some() || audio_url.is_some() {
        match (video_url.is_some(), audio_url.is_some()) {
            (true, true) => {
                if as_json {
                    emit_json(json!({
                        "v": 1,
                        "type": "progress",
                        "stage": "merging",
                        "percent": 99.0,
                        "downloadedBytes": total_bytes,
                        "totalBytes": total_bytes,
                        "speedBps": 0,
                        "etaSeconds": 1
                    }));
                } else {
                    eprintln!("\n  Merging video and audio streams with ffmpeg...");
                }
                let Some(ffmpeg_bin) = resolve_ffmpeg() else {
                    if let Some(ref lib) = library_dir {
                        if !video_id.is_empty() {
                            sync_entry_error(lib, &video_id, FFMPEG_NOT_FOUND);
                        }
                    }
                    return Err(FFMPEG_NOT_FOUND.to_string());
                };
                let st = Command::new(&ffmpeg_bin)
                    .args([
                        "-y",
                        "-loglevel",
                        "error",
                        "-i",
                        &video_part.to_string_lossy(),
                        "-i",
                        &audio_part.to_string_lossy(),
                        "-c",
                        "copy",
                        "-movflags",
                        "+faststart",
                        &mux_part.to_string_lossy(),
                    ])
                    .status()
                    .map_err(|e| format!("ffmpeg execution failed: {e}"))?;

                let _ = fs::remove_file(&video_part);
                let _ = fs::remove_file(&audio_part);
                PartCheckpoint::cleanup(&video_part);
                PartCheckpoint::cleanup(&audio_part);

                if !st.success() {
                    let _ = fs::remove_file(&mux_part);
                    if let Some(ref lib) = library_dir {
                        if !video_id.is_empty() {
                            sync_entry_error(
                                lib,
                                &video_id,
                                "ffmpeg failed to mux video and audio",
                            );
                        }
                    }
                    return Err("ffmpeg failed to mux video and audio".to_string());
                }
                fs::rename(&mux_part, &output_path)
                    .map_err(|e| format!("rename mux output failed: {e}"))?;
            }
            (true, false) => {
                fs::rename(&video_part, &output_path)
                    .map_err(|e| format!("rename video failed: {e}"))?;
                PartCheckpoint::cleanup(&video_part);
            }
            (false, true) => {
                fs::rename(&audio_part, &output_path)
                    .map_err(|e| format!("rename audio failed: {e}"))?;
                PartCheckpoint::cleanup(&audio_part);
            }
            (false, false) => unreachable!(),
        }

        let final_size = fs::metadata(&output_path)
            .map(|m| m.len())
            .unwrap_or(total_bytes);

        // Fetch and save captions if not disabled
        let mut saved_captions_path: Option<String> = None;
        let mut saved_secondary: Option<SavedSecondaryCaptions> = None;
        if !no_captions && !video_id.is_empty() {
            if let Some(ref lib) = library_dir {
                if let Some(ref p) = player_json {
                    if let Some(cpath) = fetch_and_save_captions(
                        &video_id,
                        &video_title,
                        lib,
                        p,
                        caption_track.as_deref(),
                    ) {
                        saved_captions_path = Some(cpath.to_string_lossy().to_string());
                    }
                    saved_secondary = fetch_and_save_secondary_captions(
                        &video_id,
                        &video_title,
                        lib,
                        p,
                        secondary_caption_track.as_deref(),
                    );
                }
            }
        }

        // Mark library entry as ready
        let final_dims = if is_audio_only {
            None
        } else {
            resolved_dims
                .or_else(|| probe_video_dimensions(&output_path).map(|d| (d.width, d.height)))
        };
        if let Some(ref lib) = library_dir {
            if !video_id.is_empty() {
                let sec_path = saved_secondary
                    .as_ref()
                    .map(|s| s.path.to_string_lossy().to_string());
                sync_entry_ready(ReadyEntryParams {
                    library_dir: lib,
                    video_id: &video_id,
                    title: &video_title,
                    quality: &quality,
                    thumbnail_url: thumbnail_url.clone(),
                    source: Some(download_source),
                    final_media_path: &output_path,
                    captions_path: saved_captions_path.as_deref(),
                    secondary_captions_path: sec_path.as_deref(),
                    secondary_subtitle_label: saved_secondary.as_ref().map(|s| s.label.as_str()),
                    secondary_subtitle_is_auto: saved_secondary.as_ref().map(|s| s.is_auto),
                    final_size,
                    is_audio: is_audio_only,
                    video_dimensions: final_dims,
                });
            }
        }

        if as_json {
            emit_json(json!({
                "v": 1,
                "type": "done",
                "percent": 100.0,
                "path": output_path.to_string_lossy(),
                "sizeBytes": final_size,
                "videoWidth": final_dims.map(|d| d.0),
                "videoHeight": final_dims.map(|d| d.1)
            }));
        } else {
            eprintln!();
            println!(
                "Saved {} ({})",
                output_path.display(),
                format_human_bytes(final_size)
            );
        }
        return Ok(());
    }

    // Fallback to yt-dlp if needed
    if !video_id.is_empty() {
        let size = fallback_yt_dlp(&video_id, &quality, &output_path)?;
        let mut saved_captions_path: Option<String> = None;
        let mut saved_secondary: Option<SavedSecondaryCaptions> = None;
        if !no_captions {
            if let Some(ref lib) = library_dir {
                if let Some(ref p) = player_json {
                    if let Some(cpath) = fetch_and_save_captions(
                        &video_id,
                        &video_title,
                        lib,
                        p,
                        caption_track.as_deref(),
                    ) {
                        saved_captions_path = Some(cpath.to_string_lossy().to_string());
                    }
                    saved_secondary = fetch_and_save_secondary_captions(
                        &video_id,
                        &video_title,
                        lib,
                        p,
                        secondary_caption_track.as_deref(),
                    );
                }
            }
        }
        let final_dims = if is_audio_only {
            None
        } else {
            resolved_dims
                .or_else(|| probe_video_dimensions(&output_path).map(|d| (d.width, d.height)))
        };
        if let Some(ref lib) = library_dir {
            let sec_path = saved_secondary
                .as_ref()
                .map(|s| s.path.to_string_lossy().to_string());
            sync_entry_ready(ReadyEntryParams {
                library_dir: lib,
                video_id: &video_id,
                title: &video_title,
                quality: &quality,
                thumbnail_url: thumbnail_url.clone(),
                source: Some(download_source),
                final_media_path: &output_path,
                captions_path: saved_captions_path.as_deref(),
                secondary_captions_path: sec_path.as_deref(),
                secondary_subtitle_label: saved_secondary.as_ref().map(|s| s.label.as_str()),
                secondary_subtitle_is_auto: saved_secondary.as_ref().map(|s| s.is_auto),
                final_size: size,
                is_audio: is_audio_only,
                video_dimensions: final_dims,
            });
        }
        if as_json {
            emit_json(json!({
                "v": 1,
                "type": "done",
                "percent": 100.0,
                "path": output_path.to_string_lossy(),
                "sizeBytes": size,
                "videoWidth": final_dims.map(|d| d.0),
                "videoHeight": final_dims.map(|d| d.1)
            }));
        } else {
            println!(
                "Saved {} ({})",
                output_path.display(),
                format_human_bytes(size)
            );
        }
        return Ok(());
    }

    Err("Download failed".to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_args(target: &str) -> DownloadArgs {
        DownloadArgs {
            target: target.to_string(),
            quality: crate::cli::QualityArg::Q720p,
            output: None,
            concurrency: 4,
            caption_track: None,
            secondary_caption_track: None,
            no_captions: false,
            force: false,
            library_dir: None,
            no_library_sync: false,
            video_url: None,
            audio_url: None,
            source: crate::cli::DownloadSourceArg::Cli,
        }
    }

    #[test]
    fn test_rejects_invalid_video_id_path_traversal() {
        let args = sample_args("../../etc/passwd");
        let err = run(&args, true).expect_err("path traversal video_id must be rejected");
        assert!(
            err.contains("Invalid video ID"),
            "unexpected error message: {err}"
        );
    }

    #[test]
    fn test_rejects_invalid_video_id_short() {
        let args = sample_args("../bad");
        let err = run(&args, true).expect_err("invalid video ID must be rejected");
        assert!(
            err.contains("Invalid video ID"),
            "unexpected error message: {err}"
        );
    }

    #[test]
    fn test_no_library_sync_does_not_create_library_entry() {
        let temp_dir = std::env::temp_dir().join(format!(
            "ear_no_sync_{}",
            crate::commands::download::library_sync::now_millis()
        ));
        let mut args = sample_args("dQw4w9WgXcQ");
        args.library_dir = Some(temp_dir.clone());
        args.no_library_sync = true;
        args.output = Some(temp_dir.join("test.mp4"));
        let _ = run(&args, true);
        let entry_file = temp_dir.join("dQw4w9WgXcQ.json");
        assert!(
            !entry_file.exists(),
            "entry file must not be created when --no-library-sync is active"
        );
        let _ = fs::remove_dir_all(&temp_dir);
    }

    #[test]
    fn test_download_lock_prevents_concurrent_and_recovers_stale() {
        let temp_dir = std::env::temp_dir().join(format!(
            "ear_lock_test_{}",
            crate::commands::download::library_sync::now_millis()
        ));
        fs::create_dir_all(&temp_dir).unwrap();
        let target = temp_dir.join("sample.mp4");
        let lock_path = target.with_extension("download.lock");

        // Stale lock with nonexistent PID should be recovered automatically
        fs::write(
            &lock_path,
            r#"{"pid":99999999,"source":"cli","startedAt":1}"#,
        )
        .unwrap();
        {
            let _guard = DownloadLock::acquire(&target, "cli").expect("stale lock should be recovered");
            assert!(lock_path.exists());
            // Re-acquiring while held by another live PID (e.g., PID 1) must fail
            fs::write(
                &lock_path,
                r#"{"pid":1,"source":"cli","startedAt":1}"#,
            )
            .unwrap();
            let err = DownloadLock::acquire(&target, "desktop")
                .err()
                .expect("live PID lock must block")
                .to_string();
            assert!(err.contains("already in progress"), "unexpected err: {err}");
        }
        // Lock removed on drop
        assert!(!lock_path.exists());
        let _ = fs::remove_dir_all(&temp_dir);
    }

    #[test]
    fn test_skips_when_already_downloaded_in_library() {
        let temp_dir = std::env::temp_dir().join(format!(
            "ear_dedup_ready_{}",
            crate::commands::download::library_sync::now_millis()
        ));
        fs::create_dir_all(&temp_dir).unwrap();
        let existing_media = temp_dir.join("dQw4w9WgXcQ.mp4");
        fs::write(&existing_media, b"existing-video-bytes").unwrap();

        sync_entry_ready(ReadyEntryParams {
            library_dir: &temp_dir,
            video_id: "dQw4w9WgXcQ",
            title: "Existing Video",
            quality: "720p",
            thumbnail_url: None,
            source: Some("cli"),
            final_media_path: &existing_media,
            captions_path: None,
            secondary_captions_path: None,
            secondary_subtitle_label: None,
            secondary_subtitle_is_auto: None,
            final_size: 20,
            is_audio: false,
            video_dimensions: Some((1280, 720)),
        });

        let mut args = sample_args("https://www.youtube.com/watch?v=dQw4w9WgXcQ");
        args.library_dir = Some(temp_dir.clone());
        args.output = Some(temp_dir.join("other.mp4"));
        args.quality = crate::cli::QualityArg::Q360p;
        run(&args, true).expect("already-downloaded video should succeed idempotently");

        // Existing file untouched and no new file created.
        assert_eq!(fs::read(&existing_media).unwrap(), b"existing-video-bytes");
        assert!(!temp_dir.join("other.mp4").exists());

        let _ = fs::remove_dir_all(&temp_dir);
    }

    #[test]
    fn test_rejects_overlong_video_id_url() {
        let args = sample_args("https://www.youtube.com/watch?v=wOHrMYlkk10asd");
        let err = run(&args, true).expect_err("overlong video ID must be rejected");
        assert!(
            err.contains("Invalid video ID"),
            "unexpected error message: {err}"
        );
    }
}
