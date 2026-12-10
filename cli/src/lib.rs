pub mod cache;
pub mod commands;
pub mod discover;
pub mod emit;
pub mod types;
pub mod youtube;

pub fn is_dev_build() -> bool {
    cfg!(debug_assertions) || env!("CARGO_PKG_VERSION") == "0.0.0"
}
