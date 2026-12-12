# TV Casting Design (DLNA & AirPlay)

Design spec for casting Ear's locally downloaded videos to living-room TVs from Desktop and iOS while keeping Ear's synced subtitle and listening workflow on the controlling device.

## Goals & Product Decisions

| Dimension       | Decision                                                                                                         |
| --------------- | ---------------------------------------------------------------------------------------------------------------- |
| Protocols       | **DLNA (UPnP AVTransport + RenderingControl)** for universal smart TVs + **native AirPlay** on iOS               |
| Phasing         | **Phase 1**: Desktop full DLNA + iOS native AirPlay (zero blockers); apply for Apple Multicast entitlement<br>**Phase 2**: iOS standalone DLNA (embedded `NWListener` HTTP server + SSDP discovery) |
| Subtitles       | Best-effort external subtitles via DLNA (`DIDL-Lite` `.srt` URL) & AirPlay; controlling device always shows synced subtitles (zero transcoding, graceful degradation) |
| Eligible media  | Locally downloaded `.mp4` videos only (hidden for `.m4a` audio-only and undownloaded previews)                   |
| Playback & Ear  | Play/Pause, Seek, Volume, synced subtitle follow, click-sentence & prev/next jump; DLNA disables Loop Dojo / speed (with tooltip); AirPlay keeps full native controls |
| Handoff         | Casting pauses local player and starts TV at current `positionMs`; disconnect writes TV progress back to Ear; switching videos stays connected to the active TV |
| UI presentation | Stay inside `VideoDetailView`; replace video stage with a "Casting to [Device]" status card (blurred poster, device name, volume, disconnect/switch) while bottom bar & subtitles control the TV |
| Discovery       | Auto SSDP LAN discovery + remember last-used TV (one-click reconnect) + collapsible manual device URL fallback   |

## Phase 1 Architecture

### 1. Rust CLI Cast Daemon (`ear cast`)

Located under `cli/src/commands/cast/`, zero new crate dependencies (uses `std::net` + existing `serde` / `serde_json` / `getrandom` + `serve::lan::detect_lan_ip`):

- **`ssdp.rs`**: Sends `M-SEARCH` to `239.255.255.250:1900` for `urn:schemas-upnp-org:device:MediaRenderer:1` and `urn:schemas-upnp-org:service:AVTransport:1`, parses `LOCATION` / `USN` headers, fetches each device's UPnP XML description over HTTP, and extracts `friendlyName`, `UDN`, `AVTransport` control URL, and optional `RenderingControl` control URL. Also supports resolving a manual device description URL directly.
- **`soap.rs`**: Pure HTTP/1.1 + XML SOAP client implementing:
  - `AVTransport:1`: `SetAVTransportURI` (with `DIDL-Lite` metadata including `sec:CaptionInfoEx` / `pv:subtitleFileUri` pointing to the `.srt` endpoint when captions exist), `Play`, `Pause`, `Stop`, `Seek` (`REL_TIME` `HH:MM:SS`), and `GetPositionInfo` / `GetTransportInfo`.
  - `RenderingControl:1`: `GetVolume`, `SetVolume`, `GetMute`, `SetMute`.
- **`media_server.rs`**: Ephemeral LAN HTTP/1.1 server bound on `0.0.0.0:0` (advertised via `serve::lan::detect_lan_ip()`). Serves only the single currently cast video under a random 32-hex-char session token:
  - `GET/HEAD /cast/<token>/video.mp4` — full HTTP `Range` support (`206 Partial Content`, `Accept-Ranges: bytes`, `Content-Type: video/mp4`, DLNA headers `transferMode.dlna.org: Streaming`).
  - `GET/HEAD /cast/<token>/subtitles.srt` — dynamically formatted SRT generated from `captions.json` (UTF-8).
  - Rotating or stopping cast immediately invalidates the previous token so the library is never exposed unauthenticated.
- **`mod.rs`**: `ear cast --json --control-stdin` NDJSON daemon protocol (mirroring `ear serve --control-stdin`):
  - Commands on stdin: `discover`, `addManual`, `cast`, `play`, `pause`, `seek`, `volume`, `mute`, `stop`, `status`, `quit`.
  - Events on stdout: `ready`, `devices`, `state` (polling TV position every 1s while connected), `error`.

### 2. Desktop Casting Service & UI (`desktop/`)

- **`desktop/cast/service.ts`**: Reactive signal store (`castDevices`, `castState`, `castDiscovering`, `castError`, `lastCastDevice`) managing the `ear cast --json --control-stdin` child process on demand (spawns on first cast/discover, exits cleanly when idle/closed). Persists `lastCastDevice` in `store.ts` for one-click reconnect.
- **`desktop/views/CastOverlay.tsx`**:
  - `CastDevicePopover`: Shows remembered TV (one-click reconnect), discovered DLNA TVs, rescan button, and collapsible manual device URL input.
  - `CastStageCard`: Replaces `<Video>` inside `VideoDetailView` when casting is active — blurred poster backdrop, TV icon, "Casting to [Device]", playback state badge, volume slider + mute toggle, switch-device & disconnect buttons.
- **`desktop/views/VideoPlayerControls.tsx` & `VideoDetailView.tsx`**:
  - Adds Cast button to the bottom control bar (shown only for downloaded local `.mp4` videos).
  - When casting is active, routes Play/Pause, Seek, Prev/Next sentence, click-sentence jump, and Mute through `castService`, disables Speed and Sentence Pause/Loop controls with explanatory tooltips, syncs `currentTimeSec` from TV position polling so subtitles highlight and auto-scroll live, and writes TV progress back on pause/stop/close.

### 3. iOS Native AirPlay (`ios/`)

- **`PlayerSession.swift`**:
  - Configures `player.allowsExternalPlayback = true` and `player.usesExternalPlaybackWhileExternalScreenIsActive = true`.
  - Observes `player.isExternalPlaybackActive` via KVO and exposes `isExternalPlaybackActive` + current AirPlay route name (from `AVAudioSession.sharedInstance().currentRoute.outputs`).
- **`AirPlayRoutePicker.swift`**: SwiftUI `UIViewRepresentable` wrapping `AVRoutePickerView` (prioritizing video devices, styled to match Ear's Liquid Glass controls) + `ExternalPlaybackStageCard` shown over the video stage when AirPlay is active.
- **`VideoStageBottomBar.swift` & `VideoStageView.swift`**:
  - Shows the AirPlay button for local `.mp4` video items (hidden for audio-only `.m4a`).
  - When AirPlay is active, replaces the local video canvas with the "AirPlay to [Device]" status card while all native Ear controls (including speed, loop, sentence pause, synced transcript) continue working seamlessly.

## Phase 2 Roadmap (iOS Standalone DLNA)

Once Apple approves `com.apple.developer.networking.multicast` for `dev.yuler.ear`:

1. Add `Ear.entitlements` with `com.apple.developer.networking.multicast = true` and register it in `ios/project.yml`.
2. Add an embedded `NWListener` HTTP Range media + SRT server in Swift (zero third-party dependencies) serving the active local `.mp4` with an ephemeral token.
3. Port SSDP discovery + UPnP AVTransport/RenderingControl SOAP client to Swift (`Network.framework` + `URLSession`).
4. Merge AirPlay and DLNA into a unified iOS device picker sheet while keeping the same `ExternalPlaybackStageCard` and synced subtitle UX.
