/// Small process-local map from a temporary picker path to the durable copy
/// that replaced it. LibraryService consults it when callers pass the original
/// picker path after the temporary copy has been cleaned up.
class ImportPathMap {
  static final Map<String, String> _targets = <String, String>{};

  static void record(String source, String target) {
    if (_targets.length > 512) {
      _targets.remove(_targets.keys.first);
    }
    _targets[source] = target;
  }

  static String resolve(String path) => _targets[path] ?? path;
}
