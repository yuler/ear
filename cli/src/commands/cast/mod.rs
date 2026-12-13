//! `ear cast` — DLNA/UPnP TV casting discovery, ephemeral LAN streaming, and control daemon.

pub mod http_client;
pub mod media_server;
pub mod soap;
pub mod ssdp;
pub mod types;

#[cfg(test)]
mod tests;

use crate::cli::CastArgs;
use crate::commands::serve::lan::detect_lan_ip;
use crate::emit::emit_json;
use media_server::CastMediaServer;
use serde_json::json;
use std::io::{self, BufRead};
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;
use types::{CastControlCommand, CastDevice, CastSnapshot, CastTransportState};

pub fn run(opts: &CastArgs, as_json: bool) -> Result<(), String> {
    if opts.control_stdin {
        return run_daemon(opts);
    }

    let timeout = Duration::from_millis(opts.timeout_ms.clamp(500, 10_000));
    let devices = ssdp::discover_devices(timeout)?;
    if as_json {
        emit_json(json!({
            "v": 1,
            "type": "devices",
            "devices": devices,
        }));
    } else if devices.is_empty() {
        println!("No DLNA TVs or MediaRenderers found on the local network.");
    } else {
        for dev in &devices {
            println!("{} ({}) — {}", dev.name, dev.host, dev.location);
        }
    }
    Ok(())
}

fn run_daemon(opts: &CastArgs) -> Result<(), String> {
    let host = opts.host.clone().unwrap_or_else(detect_lan_ip);
    let server = Arc::new(CastMediaServer::start(host.clone())?);
    let state = Arc::new(Mutex::new(CastSnapshot::default()));
    let running = Arc::new(AtomicBool::new(true));

    emit_json(json!({
        "v": 1,
        "type": "ready",
        "host": host,
        "port": server.port,
    }));

    // Background 1s poller: keeps desktop subtitle sync & progress bar in lockstep with the TV.
    let state_poll = Arc::clone(&state);
    let running_poll = Arc::clone(&running);
    thread::spawn(move || {
        while running_poll.load(Ordering::Acquire) {
            thread::sleep(Duration::from_secs(1));
            let active_device: Option<CastDevice> = state_poll
                .lock()
                .ok()
                .filter(|s| s.connected)
                .and_then(|s| s.device.clone());
            let Some(dev) = active_device else {
                continue;
            };

            let pos_res = soap::get_position_info(&dev.av_transport_url);
            let trans_res = soap::get_transport_state(&dev.av_transport_url);

            let maybe_snap = {
                let mut guard = match state_poll.lock() {
                    Ok(g) => g,
                    Err(_) => continue,
                };
                if !guard.connected {
                    None
                } else {
                    if let Ok(pos) = pos_res {
                        guard.position_sec = pos.position_sec;
                        if pos.duration_sec > 0.0 {
                            guard.duration_sec = pos.duration_sec;
                        }
                    }
                    if let Ok(ts) = trans_res {
                        guard.transport_state = ts;
                    }
                    Some(guard.clone())
                }
            };

            if let Some(snap) = maybe_snap {
                emit_state(&snap);
            }
        }
    });

    let stdin = io::stdin();
    for line_res in stdin.lock().lines() {
        let line = match line_res {
            Ok(l) => l,
            Err(_) => break,
        };
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let cmd: CastControlCommand = match serde_json::from_str(trimmed) {
            Ok(c) => c,
            Err(e) => {
                emit_error(&format!("Invalid cast control command: {e}"));
                continue;
            }
        };

        if matches!(cmd, CastControlCommand::Quit) {
            break;
        }
        if let Err(err) = handle_command(cmd, &server, &state) {
            emit_error(&err);
        }
    }

    // Graceful cleanup: stop TV playback if still connected.
    let active_device = state
        .lock()
        .ok()
        .filter(|s| s.connected)
        .and_then(|s| s.device.clone());
    if let Some(dev) = active_device {
        let _ = soap::stop(&dev.av_transport_url);
    }
    server.clear();
    running.store(false, Ordering::Release);
    Ok(())
}

fn handle_command(
    cmd: CastControlCommand,
    server: &CastMediaServer,
    state: &Arc<Mutex<CastSnapshot>>,
) -> Result<(), String> {
    match cmd {
        CastControlCommand::Discover { timeout_ms } => {
            let timeout = Duration::from_millis(timeout_ms.unwrap_or(2500).clamp(500, 8000));
            let devices = ssdp::discover_devices(timeout)?;
            emit_json(json!({
                "v": 1,
                "type": "devices",
                "devices": devices,
            }));
            Ok(())
        }
        CastControlCommand::AddManual { url } => {
            let device = ssdp::fetch_device_description(&url, true)?;
            emit_json(json!({
                "v": 1,
                "type": "manualDevice",
                "device": device,
            }));
            Ok(())
        }
        CastControlCommand::Cast {
            device,
            video_path,
            captions_path,
            video_id,
            title,
            start_sec,
        } => {
            let vpath = Path::new(&video_path);
            let cpath = captions_path.as_deref().map(Path::new);
            let (media_url, subtitle_url, size_bytes) = server.set_media(vpath, cpath)?;
            let display_title = title
                .clone()
                .filter(|t| !t.trim().is_empty())
                .unwrap_or_else(|| "Ear Video".to_string());

            let _ = soap::stop(&device.av_transport_url);
            soap::set_av_transport_uri(
                &device.av_transport_url,
                &media_url,
                &display_title,
                subtitle_url.as_deref(),
                Some(size_bytes),
            )?;
            soap::play(&device.av_transport_url)?;

            let initial_pos = start_sec.unwrap_or(0.0).max(0.0);
            if initial_pos > 1.0 {
                // Brief grace period so TV initializes the stream before seeking.
                thread::sleep(Duration::from_millis(400));
                let _ = soap::seek(&device.av_transport_url, initial_pos);
            }

            let volume = device
                .rendering_control_url
                .as_deref()
                .and_then(|u| soap::get_volume(u).ok())
                .unwrap_or(50);
            let muted = device
                .rendering_control_url
                .as_deref()
                .and_then(|u| soap::get_mute(u).ok())
                .unwrap_or(false);

            let snap = {
                let mut guard = state.lock().unwrap();
                guard.connected = true;
                guard.device = Some(device);
                guard.video_id = video_id;
                guard.title = Some(display_title);
                guard.transport_state = CastTransportState::Playing;
                guard.position_sec = initial_pos;
                guard.volume = volume;
                guard.muted = muted;
                guard.has_subtitles = subtitle_url.is_some();
                guard.clone()
            };
            emit_state(&snap);
            Ok(())
        }
        CastControlCommand::Play => {
            let dev = require_active_device(state)?;
            soap::play(&dev.av_transport_url)?;
            let snap = {
                let mut g = state.lock().unwrap();
                g.transport_state = CastTransportState::Playing;
                g.clone()
            };
            emit_state(&snap);
            Ok(())
        }
        CastControlCommand::Pause => {
            let dev = require_active_device(state)?;
            soap::pause(&dev.av_transport_url)?;
            let snap = {
                let mut g = state.lock().unwrap();
                g.transport_state = CastTransportState::Paused;
                g.clone()
            };
            emit_state(&snap);
            Ok(())
        }
        CastControlCommand::Seek { seconds } => {
            let dev = require_active_device(state)?;
            let clamped = seconds.max(0.0);
            soap::seek(&dev.av_transport_url, clamped)?;
            let snap = {
                let mut g = state.lock().unwrap();
                g.position_sec = clamped;
                g.clone()
            };
            emit_state(&snap);
            Ok(())
        }
        CastControlCommand::Volume { level } => {
            let dev = require_active_device(state)?;
            let ctrl = dev
                .rendering_control_url
                .as_deref()
                .ok_or_else(|| "TV does not expose RenderingControl volume".to_string())?;
            let clamped = level.min(100);
            soap::set_volume(ctrl, clamped)?;
            let snap = {
                let mut g = state.lock().unwrap();
                g.volume = clamped;
                g.clone()
            };
            emit_state(&snap);
            Ok(())
        }
        CastControlCommand::Mute { muted } => {
            let dev = require_active_device(state)?;
            let ctrl = dev
                .rendering_control_url
                .as_deref()
                .ok_or_else(|| "TV does not expose RenderingControl mute".to_string())?;
            soap::set_mute(ctrl, muted)?;
            let snap = {
                let mut g = state.lock().unwrap();
                g.muted = muted;
                g.clone()
            };
            emit_state(&snap);
            Ok(())
        }
        CastControlCommand::Stop => {
            let prev = state.lock().unwrap().device.clone();
            if let Some(dev) = prev {
                let _ = soap::stop(&dev.av_transport_url);
            }
            server.clear();
            let snap = {
                let mut g = state.lock().unwrap();
                let last_pos = g.position_sec;
                *g = CastSnapshot::default();
                g.position_sec = last_pos;
                g.clone()
            };
            emit_state(&snap);
            Ok(())
        }
        CastControlCommand::Status => {
            let snap = state.lock().unwrap().clone();
            emit_state(&snap);
            Ok(())
        }
        CastControlCommand::Quit => Ok(()),
    }
}

fn require_active_device(state: &Arc<Mutex<CastSnapshot>>) -> Result<CastDevice, String> {
    state
        .lock()
        .unwrap()
        .device
        .clone()
        .ok_or_else(|| "No active DLNA cast session".to_string())
}

fn emit_state(snap: &CastSnapshot) {
    emit_json(json!({
        "v": 1,
        "type": "state",
        "state": snap,
    }));
}

fn emit_error(msg: &str) {
    emit_json(json!({
        "v": 1,
        "type": "error",
        "message": msg,
    }));
}
