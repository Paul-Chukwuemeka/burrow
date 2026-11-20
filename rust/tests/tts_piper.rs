use rust_lib_burrow::tts::piper::piper_codepoints;

#[test]
fn gives_one_codepoint_list_per_sentence() {
    let sentences = piper_codepoints("Hello, world! How are you?", false).unwrap();
    assert_eq!(sentences.len(), 2);
    assert!(sentences.iter().all(|sentence| !sentence.is_empty()));
    assert!(sentences.iter().flatten().all(|codepoint| *codepoint > 0));
}

#[test]
fn splits_affricates_into_the_piper_symbols() {
    let sentences = piper_codepoints("judge", false).unwrap();
    let phonemes: String = sentences[0]
        .iter()
        .filter_map(|codepoint| char::from_u32(*codepoint as u32))
        .collect();
    assert!(phonemes.contains("dʒ"), "got {phonemes}");
    assert!(!phonemes.contains('ʤ'), "got {phonemes}");
}
