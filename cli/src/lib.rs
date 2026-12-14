pub mod cache;
pub mod cli;
pub mod commands;
pub mod discover;
pub mod emit;
pub mod translate;
pub mod types;
pub mod youtube;
pub mod youtube_clients;

pub fn is_dev_build() -> bool {
    cfg!(debug_assertions) || env!("CARGO_PKG_VERSION") == "0.0.0"
}
