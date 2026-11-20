pub mod api;
pub mod epub;
pub mod tts;
mod frb_generated;
mod jni;

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    // Default utilities - feel free to customize
    flutter_rust_bridge::setup_default_user_utils();
}
