# Async feedback contract

Burrow uses one vocabulary for asynchronous work: `AsyncPhase` in
`lib/models/async_phase.dart`. A screen maps its own booleans onto those
phases so a spinner means work is real, loaded content survives a refresh,
and every failure ends the busy state.

## Rules

1. A loader is shown only while work is actually running. It stops in the
   same state change that records the error or the result.
2. A failure always carries recovery copy. If repeating the action is safe,
   it also carries a Retry action.
3. Loaded content stays visible while a refresh runs. A full-screen spinner
   is for a first load with nothing to show.
4. Determinate progress is used only when the total work is known. Otherwise
   the indicator is indeterminate and labelled.
5. A second submit is ignored while one is running. Buttons also show that
   state by disabling.
6. Reduced motion collapses transition durations to zero but never removes
   the feedback itself.

## Workflow coverage

| Workflow | Where | Phases used | Retry | Notes |
| --- | --- | --- | --- | --- |
| Library scan | `library_screen.dart`, `StatusBanner` | initialLoading, submitting, success, error | Retry and Dismiss on the failed banner | Failure banner stays until dismissed; one scan at a time |
| File import | `library_screen.dart` | submitting, success, error | Retry toast when every file failed | Duplicate import guarded by an in-flight flag |
| Metadata extraction | `metadata_fetch_screen.dart` | initialLoading, refreshing, empty, ready, offline, error | Retry beside the error | Results stay visible during a refresh; older responses are discarded |
| Offline dictionary | `settings_screen.dart` | initialLoading, submitting, ready, offline, error | Refresh icon and the tile itself | Percent progress when known, "Connecting…" otherwise |
| Backup | `settings_screen.dart` | submitting, success, error | Retry toast | In-flight guard; loader in the tile trailing slot |
| Restore | `settings_screen.dart` | submitting, success, error | Retry toast | In-flight guard; preview sheet before writing |
| Reader open | `reader_screen.dart` | initialLoading, ready, error | Error view with relink | Parsing and pagination show distinct labelled waits |
| PDF open | `reader_screen.dart` | initialLoading, ready, error | Error view | Loading overlay is cleared on document load or error |

## Known gaps

- Library scanning does not distinguish "offline" from other failures; the
  scan walks local storage, so connectivity is not the expected failure.
- The dictionary download path is covered by manual testing rather than an
  automated test because it reaches the network.
- Backup and restore retries are covered by manual testing; the archive
  codec and merge logic have their own tests.
