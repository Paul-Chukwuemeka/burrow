use rust_lib_burrow::tts::normalize::normalize_for_speech;

#[test]
fn expands_years_currency_and_titles() {
    assert_eq!(
        normalize_for_speech("In 1969, Dr. Smith paid $5.99."),
        "In nineteen sixty nine, Doctor Smith paid five dollars and ninety nine cents."
    );
    assert_eq!(
        normalize_for_speech("See Chapter 12."),
        "See Chapter twelve."
    );
}

#[test]
fn expands_chapter_and_time() {
    assert_eq!(
        normalize_for_speech("Chapter 12 at 12:30"),
        "Chapter twelve at twelve thirty"
    );
}

#[test]
fn leaves_plain_words_alone() {
    assert_eq!(
        normalize_for_speech("The burrow was quiet."),
        "The burrow was quiet."
    );
}
