//! Packs words into chunks that fit the model's token limit.

use crate::tts::g2p::{PhonemeSentence, PhonemeWord};

/// Greedily packs words until the next one would pass `max_ids`. A word that
/// is larger than the limit on its own is sliced by token count; the text
/// stays on the first slice so the caller can still label the chunk.
pub fn chunk_sentence(sentence: PhonemeSentence, max_ids: usize) -> Vec<PhonemeSentence> {
    let max_ids = max_ids.max(1);
    let mut chunks = Vec::new();
    let mut current: Vec<PhonemeWord> = Vec::new();
    let mut current_len = 0usize;

    for word in sentence.words {
        let word_len = word.token_ids.len();
        if word_len > max_ids {
            flush(&sentence.text, &mut current, &mut current_len, &mut chunks);
            let mut first = true;
            for slice in word.token_ids.chunks(max_ids) {
                chunks.push(PhonemeSentence {
                    text: sentence.text.clone(),
                    words: vec![PhonemeWord {
                        text: if first {
                            word.text.clone()
                        } else {
                            String::new()
                        },
                        token_ids: slice.to_vec(),
                    }],
                });
                first = false;
            }
            continue;
        }
        if current_len + word_len > max_ids {
            flush(&sentence.text, &mut current, &mut current_len, &mut chunks);
        }
        current.push(word);
        current_len += word_len;
    }
    flush(&sentence.text, &mut current, &mut current_len, &mut chunks);
    chunks
}

fn flush(
    text: &str,
    current: &mut Vec<PhonemeWord>,
    current_len: &mut usize,
    chunks: &mut Vec<PhonemeSentence>,
) {
    if current.is_empty() {
        return;
    }
    *current_len = 0;
    chunks.push(PhonemeSentence {
        text: text.to_string(),
        words: std::mem::take(current),
    });
}
