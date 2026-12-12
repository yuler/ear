use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CastDevice {
    pub id: String,
    pub name: String,
    pub host: String,
    pub location: String,
    pub av_transport_url: String,
    pub rendering_control_url: Option<String>,
    #[serde(default)]
    pub manual: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum CastTransportState {
    Idle,
    Transitioning,
    Playing,
    Paused,
    Stopped,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CastSnapshot {
    pub connected: bool,
    pub device: Option<CastDevice>,
    pub video_id: Option<String>,
    pub title: Option<String>,
    pub transport_state: CastTransportState,
    pub position_sec: f64,
    pub duration_sec: f64,
    pub volume: u8,
    pub muted: bool,
    pub has_subtitles: bool,
}

impl Default for CastSnapshot {
    fn default() -> Self {
        Self {
            connected: false,
            device: None,
            video_id: None,
            title: None,
            transport_state: CastTransportState::Idle,
            position_sec: 0.0,
            duration_sec: 0.0,
            volume: 50,
            muted: false,
            has_subtitles: false,
        }
    }
}

#[derive(Debug, Deserialize)]
#[serde(tag = "cmd", rename_all = "camelCase")]
pub enum CastControlCommand {
    Discover {
        timeout_ms: Option<u64>,
    },
    AddManual {
        url: String,
    },
    Cast {
        device: CastDevice,
        video_path: String,
        #[serde(default)]
        captions_path: Option<String>,
        #[serde(default)]
        video_id: Option<String>,
        #[serde(default)]
        title: Option<String>,
        #[serde(default)]
        start_sec: Option<f64>,
    },
    Play,
    Pause,
    Seek {
        seconds: f64,
    },
    Volume {
        level: u8,
    },
    Mute {
        muted: bool,
    },
    Stop,
    Status,
    Quit,
}
