//! Phoneme strings for the Piper fallback voice.
//!
//! sherpa-onnx 2.0 dropped its bundled espeak-ng, so the Piper path gets its
//! phonemes from our own misaki frontend. Piper's `tokens.txt` keys one
//! Unicode codepoint per symbol. Its IPA inventory matches misaki's closely,
//! except that misaki writes the affricates as single letters and Piper
//! writes them as two.

use crate::tts::g2p::{g2p_for, split_sentences};
use crate::tts::normalize::normalize_for_speech;

/// Splits `text` into sentences and returns each sentence as phoneme
/// codepoints, ready for `GenerationConfig.phonemeCodepoints`.
pub fn piper_codepoints(text: &str, british: bool) -> Result<Vec<Vec<i32>>, String> {
    let normalized = normalize_for_speech(text);
    if normalized.trim().is_empty() {
        return Err("no text to phonemize".to_string());
    }
    let g2p = g2p_for(british);
    let mut sentences = Vec::new();
    for sentence in split_sentences(&normalized) {
        let sentence = sentence.trim();
        if sentence.is_empty() {
            continue;
        }
        let (phonemes, _tokens) = g2p.g2p(sentence).map_err(|error| error.to_string())?;
        let codepoints = to_piper(&phonemes);
        if !codepoints.is_empty() {
            sentences.push(codepoints);
        }
    }
    if sentences.is_empty() {
        return Err("no speakable sentences".to_string());
    }
    Ok(sentences)
}

/// Rewrites the misaki symbols Piper spells differently and drops the arrows
/// and mark characters its vocabulary cannot encode.
fn to_piper(phonemes: &str) -> Vec<i32> {
    let mut codepoints = Vec::with_capacity(phonemes.chars().count());
    for ch in phonemes.chars() {
        match ch {
            'ʤ' => push_str(&mut codepoints, "dʒ"),
            'ʧ' => push_str(&mut codepoints, "tʃ"),
            'ʣ' => push_str(&mut codepoints, "dz"),
            'ʥ' => push_str(&mut codepoints, "dʑ"),
            'ᵊ' => codepoints.push('ə' as i32),
            'ᵝ' | 'ꭧ' | '❓' | '↓' | '↑' | '→' | '↗' | '↘' => {}
            _ => codepoints.push(ch as i32),
        }
    }
    codepoints
}

fn push_str(target: &mut Vec<i32>, value: &str) {
    target.extend(value.chars().map(|ch| ch as i32));
}
