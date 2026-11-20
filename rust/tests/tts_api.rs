use rust_lib_burrow::api::tts::phonemize_chapter;

#[test]
fn chapter_returns_ordered_chunks_within_the_limit() {
    let chunks = phonemize_chapter("One. Two!".into(), false).unwrap();
    assert_eq!(chunks.len(), 2);
    assert!(chunks.iter().all(|c| c.token_ids.len() <= 512));
    assert!(chunks.iter().all(|c| !c.token_ids.is_empty()));
}
