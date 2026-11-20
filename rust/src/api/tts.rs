//! FFI surface for neural text-to-speech text preparation.

use crate::tts::chunk::chunk_sentence;
use crate::tts::g2p::{self, PhonemeSentence};

/// The model accepts at most 512 ids including the two pad tokens.
const MAX_TOKEN_IDS: usize = 512;

/// One utterance-sized batch of model tokens.
pub struct TtsChunk {
    pub text: String,
    pub token_ids: Vec<i32>,
}

/// Prepares a whole chapter, in reading order.
pub fn phonemize_chapter(text: String, british: bool) -> Result<Vec<TtsChunk>, String> {
    prepare(&text, british)
}

/// Prepares one sentence, or a short selection.
pub fn phonemize_sentence(text: String, british: bool) -> Result<Vec<TtsChunk>, String> {
    prepare(&text, british)
}

fn prepare(text: &str, british: bool) -> Result<Vec<TtsChunk>, String> {
    let sentences = g2p::phonemize(text, british)?;
    Ok(sentences
        .into_iter()
        .flat_map(|sentence| chunks_for(sentence))
        .collect())
}

fn chunks_for(sentence: PhonemeSentence) -> Vec<TtsChunk> {
    chunk_sentence(sentence, MAX_TOKEN_IDS)
        .into_iter()
        .map(|chunk| TtsChunk {
            text: chunk.text,
            token_ids: chunk
                .words
                .into_iter()
                .flat_map(|word| word.token_ids)
                .collect(),
        })
        .collect()
}
