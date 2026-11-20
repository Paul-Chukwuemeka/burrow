use rust_lib_burrow::tts::chunk::chunk_sentence;
use rust_lib_burrow::tts::g2p::{PhonemeSentence, PhonemeWord};

fn word(text: &str, n: usize) -> PhonemeWord {
    PhonemeWord {
        text: text.into(),
        token_ids: vec![1; n],
    }
}

#[test]
fn splits_only_between_words() {
    let sentence = PhonemeSentence {
        text: "a b c".into(),
        words: vec![word("a", 300), word("b", 300), word("c", 300)],
    };
    let chunks = chunk_sentence(sentence, 512);
    assert_eq!(chunks.len(), 3);
    assert_eq!(
        chunks.iter().map(|c| c.words.len()).collect::<Vec<_>>(),
        vec![1, 1, 1]
    );
}

#[test]
fn packs_words_until_the_limit() {
    let sentence = PhonemeSentence {
        text: "a b c d".into(),
        words: vec![
            word("a", 200),
            word("b", 200),
            word("c", 200),
            word("d", 200),
        ],
    };
    let chunks = chunk_sentence(sentence, 512);
    assert_eq!(
        chunks.iter().map(|c| c.words.len()).collect::<Vec<_>>(),
        vec![2, 2]
    );
}
