//! Deterministic fallback for words the lexicon does not know.
//!
//! espeak-ng is GPL, so this build ships no espeak fallback. Instead an
//! unknown ASCII word is spelled with its letter names, which the Kokoro
//! vocabulary can encode and the model can pronounce.

use misaki_rs::{fallback::FallbackError, Fallback};

pub struct SpellingFallback;

impl Fallback for SpellingFallback {
    fn phonemize(&self, word: &str) -> Result<String, FallbackError> {
        let mut parts = Vec::new();
        for ch in word.chars() {
            if let Some(sound) = letter_name(ch) {
                parts.push(sound);
            }
        }
        if parts.is_empty() {
            return Err(FallbackError::NoPhonemes {
                word: word.to_string(),
            });
        }
        Ok(parts.join(" "))
    }
}

fn letter_name(ch: char) -> Option<&'static str> {
    Some(match ch.to_ascii_lowercase() {
        'a' => "A",
        'b' => "bˈi",
        'c' => "sˈi",
        'd' => "dˈi",
        'e' => "ˈi",
        'f' => "ˈɛf",
        'g' => "ʤˈi",
        'h' => "ˈAʧ",
        'i' => "ˈI",
        'j' => "ʤˈA",
        'k' => "kˈA",
        'l' => "ˈɛl",
        'm' => "ˈɛm",
        'n' => "ˈɛn",
        'o' => "ˈO",
        'p' => "pˈi",
        'q' => "kjˈu",
        'r' => "ˈɑɹ",
        's' => "ˈɛs",
        't' => "tˈi",
        'u' => "jˈu",
        'v' => "vˈi",
        'w' => "dˈʌbᵊljˈu",
        'x' => "ˈɛks",
        'y' => "wˈI",
        'z' => "zˈi",
        _ => return None,
    })
}
