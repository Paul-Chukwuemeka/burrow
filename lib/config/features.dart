/// Feature switches for capabilities that are temporarily turned off.
///
/// Flip a value back to `true` to restore the feature without deleting its
/// implementation.
class Features {
  /// Text to speech, including the reader "Listen" action, the in-reader
  /// playback card, and the "Read aloud" settings row.
  static const bool readAloud = false;
}
