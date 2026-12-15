import 'package:file_picker/file_picker.dart';

import '../models/book.dart';
import '../models/reader_settings.dart';
import 'package:flutter/material.dart';

import '../services/import_helper.dart';
import '../services/library_service.dart';
import '../services/scan_service.dart';
import '../widgets/onboarding/import_body.dart';

/// Pick a set of files; returns absolute paths (empty when cancelled).
typedef PickFilesFn = Future<List<String>> Function();

/// Import a list of paths into the library; returns (added, failed).
typedef ImportPathsFn =
    Future<(List<Book> added, int failed)> Function(
      LibraryService library,
      List<String> paths,
    );

/// Resolve a list of book paths (scan or folder walk).
typedef ScanFn = Future<List<String>> Function();

/// Request storage access; returns whether access was granted.
typedef PermissionFn = Future<bool> Function();

enum _ScanKind { none, device }

/// Manages onboarding page order, scan state, and navigation.
///
/// Single source of truth for the onboarding flow. The [OnboardingScreen]
/// reads from it and calls its methods; individual page widgets never talk
/// to each other directly.
class OnboardingFlowController extends ChangeNotifier {
  OnboardingFlowController({
    required this.library,
    this.requestPermission,
    this.pickFolder,
    this.scanDevice,
    this.scanFolder,
    this.pickFile,
    this.importPaths = BookImporter.importPaths,
  });

  final LibraryService library;
  final PermissionFn? requestPermission;
  final ScanFn? scanDevice;
  final ScanFn? scanFolder;

  /// Pick the folder scan scope; seeded by tests.
  final Future<String?> Function()? pickFolder;
  final PickFilesFn? pickFile;

  /// Import chosen files; seeded by tests.
  final ImportPathsFn importPaths;

  int _currentPageIndex = 0;
  static const int _pageCount = 4;

  // Scan state
  ScanStatus scanStatus = ScanStatus.none;
  _ScanKind _pendingScanKind = _ScanKind.none;
  List<String> scanPaths = const [];
  int added = 0;
  int failed = 0;

  /// Books imported by the most recent scan or file pick. The finish screen
  /// shows these covers, not the whole shelf, so the fan matches the count.
  List<Book> addedBooks = const [];
  bool permissionGranted = false;
  bool permissionDenied = false;
  int scanProgress = 0;
  int scanTotal = 0;

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    // The scan keeps importing after onboarding is dismissed (the library
    // is updated directly); drop updates once nobody is listening.
    if (_disposed) return;
    super.notifyListeners();
  }

  // ---- Derived -----------------------------------------------------------

  int get pageCount => _pageCount;
  int get currentPageIndex => _currentPageIndex;
  bool get isFirstPage => _currentPageIndex == 0;
  bool get isScanRunning => scanStatus == ScanStatus.running;

  Set<String> get _knownPaths => library.books.map((b) => b.path).toSet();

  // ---- Navigation --------------------------------------------------------

  void goTo(int index) {
    final target = index.clamp(0, _pageCount - 1);
    if (target == _currentPageIndex) return;
    _currentPageIndex = target;
    notifyListeners();
  }

  void goBack() => goTo(_currentPageIndex - 1);

  void nextPage() => goTo(_currentPageIndex + 1);

  // ---- Permission / scan -------------------------------------------------

  Future<void> grantAndProceed() async {
    final granted = await requestStoragePermission();
    if (granted) goTo(2); // continue to the personalization step
  }

  /// Ask for storage access and stay on the current step. Returns whether the
  /// permission was granted so the page can enable its next action.
  Future<bool> requestStoragePermission() async {
    final granted = await (requestPermission ?? ScanService.ensurePermission)();
    permissionGranted = granted;
    permissionDenied = false;
    if (granted) _pendingScanKind = _ScanKind.device;
    notifyListeners();
    return granted;
  }

  Future<void> startFolderScan() async {
    final dir = await (pickFolder ?? FilePicker.getDirectoryPath)();
    if (dir == null || dir.isEmpty) return; // user backed out: keep the page

    // The onboarding choice carries into the library: the folder becomes the
    // remembered scan scope, so refreshes/scan actions follow it afterwards.
    library.settings
      ..scanMode = ScanMode.folder
      ..scanFolder = dir;
    await library.saveSettings();

    scanStatus = ScanStatus.running;
    permissionDenied = false;
    notifyListeners();
    goTo(2); // continue to personalization while the scan runs
    await _startScan(
      scanFolder ?? () => ScanService.scanFolder(dir, knownPaths: _knownPaths),
    );
  }

  /// Device scan started from the dedicated scan step. The caller stays on
  /// that page until the scan finishes and the result is shown there.
  Future<void> startDeviceScan() async {
    if (scanStatus == ScanStatus.running) return;
    permissionDenied = false;
    await _startScan(
      scanDevice ?? () => ScanService.scanDevice(knownPaths: _knownPaths),
    );
  }

  /// Imports the chosen files and returns the first added book (opened by
  /// the caller) — or null when nothing was picked/imported.
  /// Pick-file never scans: no scan runs and scan settings stay untouched.
  Future<Book?> pickAndImport() async {
    final paths =
        await (pickFile ??
            () async {
              final files = await FilePicker.pickFiles(
                type: FileType.custom,
                allowedExtensions: const ['epub', 'txt', 'pdf'],
              );
              return files.map((f) => f.path).whereType<String>().toList();
            })();
    if (paths.isEmpty) return null;
    final (addedResult, failedResult) = await importPaths(library, paths);
    scanStatus = ScanStatus.done;
    scanPaths = paths;
    added = addedResult.length;
    addedBooks = addedResult;
    failed = failedResult;
    notifyListeners();
    if (addedResult.isNotEmpty) return addedResult.first;
    return paths.length == 1 ? library.findExistingBook(paths.single) : null;
  }

  // ---- Internal helpers --------------------------------------------------

  Future<void> _startScan(Future<List<String>> Function() scan) async {
    scanStatus = ScanStatus.running;
    permissionDenied = false;
    _pendingScanKind = _ScanKind.none;
    // Drop the previous run's result so a failed scan cannot show a stale
    // "N books added" count.
    added = 0;
    addedBooks = const [];
    failed = 0;
    scanProgress = 0;
    scanTotal = 0;
    notifyListeners();

    try {
      final (paths, addedList, failedCount) = await BookImporter.runScan(
        library,
        scan(),
        onScanComplete: (pathCount) {
          scanTotal = pathCount;
          scanProgress = 0;
          notifyListeners();
        },
        onProgress: (completed, total) {
          scanProgress = completed;
          scanTotal = total;
          notifyListeners();
        },
      );
      scanStatus = ScanStatus.done;
      scanPaths = paths;
      added = addedList.length;
      addedBooks = addedList;
      failed = failedCount;
      scanProgress = 0;
      scanTotal = 0;
    } catch (_) {
      scanStatus = ScanStatus.error;
      scanProgress = 0;
      scanTotal = 0;
    }
    notifyListeners();
  }

  /// Hands off a pending device scan to [LibraryService] so it continues
  /// after the onboarding screen is disposed. Call this when the user taps
  /// "Browse library" while a scan is still running.
  void handOffScanToLibrary() {
    if (_pendingScanKind == _ScanKind.none) return;
    final scan =
        scanDevice ?? () => ScanService.scanDevice(knownPaths: _knownPaths);
    _pendingScanKind = _ScanKind.none;
    library.startBackgroundScan(scan());
  }
}
