//! JNI entry points used by the Android foreground service.
//!
//! The service cannot call the Flutter Rust bridge, because synthesis must keep
//! running with the screen off and no Dart isolate. This bridge exposes only
//! the text frontend.

use jni::objects::{JObject, JString};
use jni::sys::{jboolean, jint, jobjectArray};
use jni::JNIEnv;

/// Returns one `int[]` per model chunk for `text`.
///
/// On any error or panic it returns an empty array, so the service can fall
/// back to the next engine instead of crashing.
#[no_mangle]
pub extern "system" fn Java_com_paulchukwuemeka_burrow_tts_TtsFrontend_nativePhonemize(
    mut env: JNIEnv,
    _this: JObject,
    text: JString,
    british: jboolean,
) -> jobjectArray {
    let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let text: String = env.get_string(&text).ok()?.into();
        let chunks = crate::api::tts::phonemize_sentence(text, british != 0).ok()?;
        let array = env
            .new_object_array(chunks.len() as jint, "[I", JObject::null())
            .ok()?;
        for (index, chunk) in chunks.iter().enumerate() {
            let ids: Vec<jint> = chunk.token_ids.clone();
            let ints = env.new_int_array(ids.len() as jint).ok()?;
            env.set_int_array_region(&ints, 0, &ids).ok()?;
            env.set_object_array_element(&array, index as jint, &ints)
                .ok()?;
        }
        Some(array.into_raw())
    }));
    match result {
        Ok(Some(array)) => array,
        _ => env
            .new_object_array(0, "[I", JObject::null())
            .map(|array| array.into_raw())
            .unwrap_or(std::ptr::null_mut()),
    }
}
