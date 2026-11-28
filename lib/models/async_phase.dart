/// Shared vocabulary for asynchronous UI states.
///
/// Screens map their own booleans onto these phases so the same words mean the
/// same thing everywhere: a spinner only appears while work is real, loaded
/// content survives a refresh, and a failure always ends the busy state.
///
/// Not every screen needs every phase. Use the subset that describes the
/// work it actually does.
enum AsyncPhase {
  /// First load with nothing on screen yet.
  initialLoading,

  /// Content is shown and usable.
  ready,

  /// The work completed but returned nothing to show.
  empty,

  /// Content is already visible while new content loads.
  refreshing,

  /// The user pressed an action that writes or submits.
  submitting,

  /// The last action completed successfully.
  success,

  /// The last action failed; retry is safe.
  error,

  /// The failure is a connectivity problem.
  offline,

  /// Cached content is still shown but the latest refresh failed.
  staleWithError,
}

extension AsyncPhaseX on AsyncPhase {
  /// Whether work is currently running and controls should be guarded.
  bool get isBusy =>
      this == AsyncPhase.initialLoading ||
      this == AsyncPhase.refreshing ||
      this == AsyncPhase.submitting;

  /// Whether the phase carries a failure the user must see.
  bool get hasError =>
      this == AsyncPhase.error ||
      this == AsyncPhase.offline ||
      this == AsyncPhase.staleWithError;

  /// Whether existing content should stay visible during this phase.
  bool get keepsContent =>
      this == AsyncPhase.refreshing || this == AsyncPhase.staleWithError;
}
