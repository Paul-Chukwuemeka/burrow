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
    let ids = catch(&mut env, |env| {
        let text: String = env.get_string(&text).ok()?.into();
        let chunks = crate::api::tts::phonemize_sentence(text, british != 0).ok()?;
        Some(chunks.into_iter().map(|chunk| chunk.token_ids).collect())
    });
    to_int_arrays(&mut env, ids)
}

/// Returns the Piper phoneme codepoints, one `int[]` per sentence.
#[no_mangle]
pub extern "system" fn Java_com_paulchukwuemeka_burrow_tts_TtsFrontend_nativePiperPhonemes(
    mut env: JNIEnv,
    _this: JObject,
    text: JString,
    british: jboolean,
) -> jobjectArray {
    let codepoints = catch(&mut env, |env| {
        let text: String = env.get_string(&text).ok()?.into();
        crate::tts::piper::piper_codepoints(&text, british != 0).ok()
    });
    to_int_arrays(&mut env, codepoints)
}

fn catch(
    env: &mut JNIEnv,
    run: impl FnOnce(&mut JNIEnv) -> Option<Vec<Vec<i32>>>,
) -> Vec<Vec<i32>> {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| run(env)))
        .ok()
        .flatten()
        .unwrap_or_default()
}

fn to_int_arrays(env: &mut JNIEnv, rows: Vec<Vec<i32>>) -> jobjectArray {
    let built = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let array = env
            .new_object_array(rows.len() as jint, "[I", JObject::null())
            .ok()?;
        for (index, row) in rows.iter().enumerate() {
            let ints = env.new_int_array(row.len() as jint).ok()?;
            env.set_int_array_region(&ints, 0, row).ok()?;
            env.set_object_array_element(&array, index as jint, &ints)
                .ok()?;
        }
        Some(array.into_raw())
    }))
    .ok()
    .flatten();
    built.unwrap_or_else(|| {
        env.new_object_array(0, "[I", JObject::null())
            .map(|array| array.into_raw())
            .unwrap_or(std::ptr::null_mut())
    })
}
