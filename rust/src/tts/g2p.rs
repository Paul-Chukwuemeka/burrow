//! Grapheme-to-phoneme conversion and Kokoro token mapping.
//!
//! The reader sends whole chapters, so this module keeps the sentence and word
//! boundaries. Each word owns its token ids; the chunker later packs words up
//! to the model's limit without splitting one.

use std::collections::HashMap;
use std::sync::OnceLock;

use misaki_rs::{Fallback, Language, MToken, G2P};
use regex::Regex;

use crate::tts::fallback::SpellingFallback;
use crate::tts::normalize::normalize_for_speech;

/// One word with the model tokens for its pronunciation.
#[derive(Debug, Clone)]
pub struct PhonemeWord {
    pub text: String,
    pub token_ids: Vec<i32>,
}

/// One sentence with its words in reading order.
#[derive(Debug, Clone)]
pub struct PhonemeSentence {
    pub text: String,
    pub words: Vec<PhonemeWord>,
}

/// Normalizes, splits into sentences, and maps each word to Kokoro token ids.
pub fn phonemize(text: &str, british: bool) -> Result<Vec<PhonemeSentence>, String> {
    let normalized = normalize_for_speech(text);
    if normalized.trim().is_empty() {
        return Err("no text to phonemize".to_string());
    }
    let g2p = g2p_for(british);
    let vocab = vocab();
    let mut sentences = Vec::new();
    for sentence in split_sentences(&normalized) {
        let sentence = sentence.trim();
        if sentence.is_empty() {
            continue;
        }
        let (_phonemes, tokens) = g2p.g2p(sentence).map_err(|error| error.to_string())?;
        let words = group_words(&tokens, vocab);
        if !words.is_empty() {
            sentences.push(PhonemeSentence {
                text: sentence.to_string(),
                words,
            });
        }
    }
    if sentences.is_empty() {
        return Err("no speakable sentences".to_string());
    }
    Ok(sentences)
}

pub(crate) fn g2p_for(british: bool) -> &'static G2P {
    static US: OnceLock<G2P> = OnceLock::new();
    static GB: OnceLock<G2P> = OnceLock::new();
    if british {
        GB.get_or_init(|| G2P::with_fallback(Language::EnglishGB, Some(Box::new(SpellingFallback))))
    } else {
        US.get_or_init(|| G2P::with_fallback(Language::EnglishUS, Some(Box::new(SpellingFallback))))
    }
}

fn vocab() -> &'static HashMap<char, i32> {
    static VOCAB: OnceLock<HashMap<char, i32>> = OnceLock::new();
    VOCAB.get_or_init(|| {
        let value: serde_json::Value =
            serde_json::from_str(include_str!("../../assets/kokoro_tokens.json"))
                .expect("kokoro token table is valid JSON");
        value
            .as_object()
            .expect("kokoro token table is a JSON object")
            .iter()
            .filter_map(|(key, value)| Some((key.chars().next()?, value.as_i64()? as i32)))
            .collect()
    })
}

/// Splits on the reader's sentence rule: terminal punctuation, optional
/// closing quotes or brackets, then whitespace or the end of the text.
pub(crate) fn split_sentences(text: &str) -> Vec<&str> {
    static BOUNDARY: OnceLock<Regex> = OnceLock::new();
    let re = BOUNDARY.get_or_init(|| Regex::new(r#"[.!?]+["”’)]*"#).unwrap());
    let mut sentences = Vec::new();
    let mut start = 0;
    for boundary in re.find_iter(text) {
        let end = boundary.end();
        let next = text[end..].chars().next();
        if next.is_none_or(char::is_whitespace) {
            sentences.push(text[start..end].trim_start());
            start = end;
        }
    }
    if start < text.len() {
        sentences.push(text[start..].trim_start());
    }
    sentences.retain(|sentence| !sentence.trim().is_empty());
    sentences
}

/// Groups adjacent tokens into words and maps each word to ids. A space id
/// separates words so the model hears a word boundary, not a compound.
fn group_words(tokens: &[MToken], vocab: &HashMap<char, i32>) -> Vec<PhonemeWord> {
    let mut words = Vec::new();
    let mut text = String::new();
    let mut phonemes_for_word = String::new();
    let mut break_before = false;
    for token in tokens {
        if break_before && !text.is_empty() {
            push_word(&mut words, &mut text, &mut phonemes_for_word, vocab);
        }
        break_before = !token.whitespace.is_empty();
        text.push_str(&token.text);
        if let Some(phonemes) = &token.phonemes {
            phonemes_for_word.push_str(phonemes);
        }
    }
    if !text.is_empty() {
        push_word(&mut words, &mut text, &mut phonemes_for_word, vocab);
    }
    words
}

fn push_word(
    words: &mut Vec<PhonemeWord>,
    text: &mut String,
    phonemes: &mut String,
    vocab: &HashMap<char, i32>,
) {
    let word_text = std::mem::take(text);
    let word_phonemes = std::mem::take(phonemes);
    if word_text.trim().is_empty() {
        return;
    }
    let mut ids = map_ids(&word_phonemes, vocab);
    if ids.is_empty() {
        if let Ok(spelled) = SpellingFallback.phonemize(&word_text) {
            ids = map_ids(&spelled, vocab);
        }
    }
    if ids.is_empty() {
        return;
    }
    if !words.is_empty() {
        let mut spaced = Vec::with_capacity(ids.len() + 1);
        spaced.push(vocab.get(&' ').copied().unwrap_or(16));
        spaced.extend(ids);
        ids = spaced;
    }
    words.push(PhonemeWord {
        text: word_text,
        token_ids: ids,
    });
}

fn map_ids(phonemes: &str, vocab: &HashMap<char, i32>) -> Vec<i32> {
    phonemes
        .chars()
        .filter_map(|ch| vocab.get(&ch).copied())
        .collect()
}
