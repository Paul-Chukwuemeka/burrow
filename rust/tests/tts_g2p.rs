use rust_lib_burrow::tts::g2p::phonemize;

#[test]
fn phonemizes_a_sentence_into_word_tokens() {
    let sentences = phonemize("Hello, world!", false).unwrap();
    assert_eq!(sentences.len(), 1);
    assert!(sentences[0].words.len() >= 2);
    assert!(sentences[0].words.iter().all(|w| !w.token_ids.is_empty()));
    assert!(sentences[0]
        .words
        .iter()
        .flat_map(|w| &w.token_ids)
        .all(|id| *id > 0));
}

#[test]
fn splits_two_sentences() {
    let sentences = phonemize("One. Two!", false).unwrap();
    assert_eq!(sentences.len(), 2);
}

#[test]
fn unknown_words_are_not_dropped() {
    let sentences = phonemize("qzxwv", false).unwrap();
    assert_eq!(sentences[0].words.len(), 1);
    assert!(!sentences[0].words[0].token_ids.is_empty());
}
