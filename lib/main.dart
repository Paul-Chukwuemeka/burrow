import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'db/database.dart';
import 'models/book.dart';
import 'models/reader_settings.dart';
import 'screens/app_shell.dart';
import 'screens/onboarding_screen.dart';
import 'screens/reader_screen.dart';
import 'screens/splash_screen.dart';
import 'services/archive_storage.dart';
import 'services/dictionary_service.dart';
import 'services/epub/rust_status.dart';
import 'services/comic_page_provider.dart';
import 'services/import_helper.dart';
import 'services/library_service.dart';
import 'services/system_ui.dart';
import 'src/rust/frb_generated.dart';
import 'theme/burrow_theme.dart';
import 'theme/ui_text_scale.dart';
import 'widgets/progressive_blur.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Compile the FAB scrim shader while the splash is visible so the first
  // open of the add-book menu already has the graduated blur.
  unawaited(preloadProgressiveBlur());
  await applyDefaultSystemUi();
  // The default content engine is the native Rust parser. Its FFI binding must
  // be initialized on this isolate before any engine call — without this
  // every EPUB open and OPF metadata extraction fails with
  // "flutter_rust_bridge has not been initialized".
  //
  // The library is packaged in the APK (Gradle `cargo-ndk` task), so reading
  // is initialized from the bundled copy and never waits on a download. The
  // availability flag is recorded for diagnostics; there is no Dart fallback
  // anymore (the Dart engine was retired), so a failed init surfaces FFI errors
  // to the caller instead of bricking on a missing engine. The `.so` is built
  // for Android only: no iOS `.so` is packaged, so reading hard-fails on iOS
  // until a cargokit/FFI packaging step lands.
  try {
    await RustLib.init();
    setRustEngineAvailable(true);
  } catch (e) {
    debugPrint('Rust engine unavailable: $e');
    setRustEngineAvailable(false);
  }
  // The speech libraries are optional and downloaded on first launch. Asking
  // for them after the reading engine is ready keeps a slow or offline pack
  // server from blocking or breaking document opens.
  try {
    await const MethodChannel(
      'burrow/engine_pack',
    ).invokeMapMethod<String, String>('ensure');
  } catch (e) {
    debugPrint('Speech engine pack unavailable: $e');
  }
  // file_picker stages picked files in the app cache dir on Android; the OS
  // can clear that at any time, leaving every imported book pointing at a
  // dead path (the recurring "Storage unavailable" banner). Register the
  // cache roots once so BookImporter copies picked files into permanent
  // storage during import. Failures degrade to the old behavior.
  try {
    final roots = <String>{};
    try {
      roots.add((await getTemporaryDirectory()).path);
    } catch (_) {}
    try {
      final cacheDir = await getApplicationCacheDirectory();
      roots.add(cacheDir.path);
      ComicPageProvider.configureCacheDirectory(cacheDir);
    } catch (_) {}
    final docs = await getApplicationDocumentsDirectory();
    BookImporter.configureEphemeralStorage(
      ephemeralRoots: roots.toList(),
      destinationDir: p.join(docs.path, 'library'),
    );
    ArchiveStorage.configure(archiveDir: p.join(docs.path, 'archive'));
  } catch (e) {
    debugPrint('Ephemeral import storage not configured: $e');
  }
  runApp(const BurrowApp());
}

class BurrowApp extends StatefulWidget {
  const BurrowApp({super.key, this.library, this.autoScanOnOpen = true});

  /// Test seam: when provided, this library is used instead of building and
  /// loading a fresh one, and the heavy plugin initialization is skipped.
  final LibraryService? library;

  /// Test seam as well: disables the on-open auto-scan (real device scan
  /// functions spawn isolates that a testWidgets zone cannot handle).
  final bool autoScanOnOpen;

  @override
  State<BurrowApp> createState() => _BurrowAppState();
}

class _BurrowAppState extends State<BurrowApp> {
  LibraryService? _library;

  @override
  void initState() {
    super.initState();
    // Apply after the view attaches too: an early call in main() can be
    // overwritten when Flutter sets up the edge-to-edge window.
    unawaited(applyDefaultSystemUi());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _library?.addListener(_onThemeChanged);
    });
  }

  @override
  void dispose() {
    _library?.removeListener(_onThemeChanged);
    _library?.dispose();
    DictionaryService.instance.close();
    super.dispose();
  }

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final library = _library;
    final appMode = library?.settings.appThemeMode;
    final isOled = appMode == AppThemeMode.oled;
    final settings = library?.settings;

    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: composeTextScaler(
          MediaQuery.textScalerOf(context),
          settings?.uiTextScale ?? 1.0,
        ),
      ),
      child: MaterialApp(
        title: 'burrow',
        debugShowCheckedModeBanner: false,
        builder: systemUiBuilder,
        theme: burrowTheme(
          ColorScheme.fromSeed(seedColor: const Color(0xFF2E6E4E)),
          uiFontFamily: settings?.uiFontFamily,
          reduceMotion: MediaQuery.disableAnimationsOf(context),
        ),
        darkTheme: burrowTheme(
          isOled
              ? ColorScheme.fromSeed(
                  seedColor: const Color(0xFF2E6E4E),
                  brightness: Brightness.dark,
                ).copyWith(
                  surface: Colors.black,
                  surfaceContainerLow: const Color(0xFF0A0A0A),
                  surfaceContainer: const Color(0xFF111111),
                  surfaceContainerHigh: const Color(0xFF1A1A1A),
                  surfaceContainerHighest: const Color(0xFF222222),
                )
              : ColorScheme.fromSeed(
                  seedColor: const Color(0xFF2E6E4E),
                  brightness: Brightness.dark,
                ),
          uiFontFamily: settings?.uiFontFamily,
          reduceMotion: MediaQuery.disableAnimationsOf(context),
        ),
        themeMode: library != null
            ? AppTheme.byMode(appMode!).brightness == Brightness.light
                  ? ThemeMode.light
                  : ThemeMode.dark
            : ThemeMode.system,
        home: SplashScreen(onReady: _buildHome),
      ),
    );
  }

  void _onOnboardingDone(
    BuildContext context,
    LibraryService library,
    Book? openBook,
  ) {
    library.markOnboardingComplete();
    Navigator.of(context, rootNavigator: true).pushReplacement(
      MaterialPageRoute(
        builder: (_) => AppShell(
          library: library,
          autoScanOnOpen: widget.autoScanOnOpen,
          onReturnToOnboarding: (ctx) => _showOnboarding(ctx),
        ),
      ),
    );
    if (openBook != null) {
      // Pick-file flow: land directly in the chosen book.
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => ReaderScreen(book: openBook, library: library),
        ),
      );
    }
  }

  /// Testing seam: return to the welcome flow from the blocked library.
  void _showOnboarding(BuildContext context) {
    final library = _library;
    if (library == null || !context.mounted) return;
    Navigator.of(context, rootNavigator: true).pushReplacement(
      MaterialPageRoute(
        builder: (_) => OnboardingScreen(
          library: library,
          onDone: (ctx, {openBook}) =>
              _onOnboardingDone(ctx, library, openBook),
        ),
      ),
    );
  }

  Future<Widget> _buildHome(BuildContext context) async {
    // Heavy initialization runs while the splash is visible.
    // Never throw: a rejected future bricks the splash (infinite spinner),
    // so failures degrade to a retryable error screen instead.
    try {
      final injected = widget.library;
      if (injected == null) {
        await PdfrxEntryFunctions.instance.init();
        await DictionaryService.instance.init();
      }
      final library = injected ?? LibraryService();
      _library = library;
      library.addListener(_onThemeChanged);
      if (injected == null) {
        try {
          await library.load();
        } catch (e) {
          library.removeListener(_onThemeChanged);
          library.dispose();
          // Don't dispose the injected/test instance; only our own partial.
          _library = null;
          debugPrint('Library load failed: $e');
          return _StartupErrorScreen(
            message: 'Could not open your library ($e)',
            onRetry: () => _retryStartup(context),
            onReset: () => _resetLibrary(context),
          );
        }
        // Finish metadata extraction for books left incomplete by an
        // interrupted scan/import.
        library.resumeMetadataExtraction();
      }

      if (library.onboardingComplete) {
        return AppShell(
          library: library,
          autoScanOnOpen: widget.autoScanOnOpen,
          openOnLaunch: _launchResumeCandidate(library),
          onReturnToOnboarding: _showOnboarding,
        );
      }
      return OnboardingScreen(
        library: library,
        onDone: (context, {openBook}) =>
            _onOnboardingDone(context, library, openBook),
      );
    } catch (e) {
      debugPrint('Startup failed: $e');
      return _StartupErrorScreen(
        message: 'Startup failed ($e)',
        onRetry: () => _retryStartup(context),
        onReset: () => _resetLibrary(context),
      );
    }
  }

  /// The book to open on top of the library at launch, or null.
  ///
  /// Auto-resume on relaunch: with [ReaderSettings.autoResumeOnRelaunch] on
  /// and a reader on screen when the app last died
  /// ([ReaderSettings.readerOpenAtLastExit]), the most recently read,
  /// unfinished book becomes the launch target. A file deleted while the app
  /// was closed is skipped — startup here runs on the platform thread long
  /// before any UI, so a cheap sync existence check is safe and keeps a
  /// vanished book from landing the user in a reader error screen.
  Book? _launchResumeCandidate(LibraryService library) {
    if (library.settings.autoResumeOnRelaunch != true) return null;
    // A reader the user backed out of cleared this; a kill with the reader on
    // screen never ran the clearing dispose, so only then do we resume.
    if (library.settings.readerOpenAtLastExit != true) return null;
    final candidate = library.mostRecent;
    if (candidate == null) return null;
    return File(candidate.path).existsSync() ? candidate : null;
  }

  Future<void> _retryStartup(BuildContext context) async {
    final home = await _buildHome(context);
    if (!context.mounted) return;
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => home));
  }

  Future<void> _resetLibrary(BuildContext context) async {
    // Dispose any partial library state before wiping the DB.
    _library?.removeListener(_onThemeChanged);
    _library?.dispose();
    _library = null;
    await AppDatabase.deleteDatabaseFile();
    // Clear the legacy snapshot + covers so load() can't resurrect them.
    await LibraryService.clearResetState();
    if (!mounted || !context.mounted) return;
    // Also clear the PDF plugin cache so a corrupt cache can't block startup.
    final home = await _buildHome(context);
    if (!context.mounted) return;
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => home));
  }
}

/// Shown when startup initialization fails instead of leaving the splash
/// spinning forever. Retry re-runs [_BurrowAppState._buildHome].
class _StartupErrorScreen extends StatelessWidget {
  const _StartupErrorScreen({
    required this.message,
    required this.onRetry,
    this.onReset,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48),
              const SizedBox(height: 16),
              const Text('Something went wrong'),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: const Text('Retry')),
              if (onReset != null) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: onReset,
                  child: const Text('Reset library'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
