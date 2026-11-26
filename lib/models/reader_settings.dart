import 'package:flutter/material.dart';

import 'highlight_palette.dart';
import 'neural_voice.dart';

/// Minimum brightness level (0–1). A low floor keeps the UI recoverable on
/// devices where the hardware minimum backlight is very dim.
const kMinBrightness = 0.05;

/// Marker for `ReaderSettings.defaultDictionary` meaning "define with the
/// built-in offline dictionary". Any other non-null value is an Android
/// package name of an external dictionary app.
const String burrowDefaultDictionary = 'burrow';

/// App-wide theme mode — controls the library, settings and chrome.
enum AppThemeMode { light, dark, oled }

/// Per-reader color scheme — chosen independently from the app theme.
enum ReaderThemeMode { light, sepia, dark, dusk, oled }

enum PdfLayoutDirection { vertical, horizontalLtr, horizontalRtl }

/// Reading mode for image-based comics (CBR/CBZ).
enum ComicReadingMode { paginated, vertical }

/// Scroll direction for paginated comics (CBR/CBZ).
enum ComicReadingDirection { ltr, rtl }

/// Text alignment for reflowable documents.
enum TextJustification { left, justify }

/// Image fit mode for comic pages.
enum ComicFitMode { contain, fitWidth, fitHeight }

/// Which scan runs when the user taps "Scan": a full device walk or a single
/// chosen folder.
enum ScanMode { device, folder }

/// App-level Material 3 brightness mapping.
class AppTheme {
  const AppTheme._({required this.brightness});

  final Brightness brightness;

  static const AppTheme light = AppTheme._(brightness: Brightness.light);
  static const AppTheme dark = AppTheme._(brightness: Brightness.dark);
  static const AppTheme oled = AppTheme._(brightness: Brightness.dark);

  static AppTheme byMode(AppThemeMode mode) => switch (mode) {
    AppThemeMode.light => light,
    AppThemeMode.dark => dark,
    AppThemeMode.oled => oled,
  };
}

class ReaderTheme {
  const ReaderTheme({
    required this.background,
    required this.chrome,
    required this.text,
    required this.muted,
    required this.accent,
    required this.selection,
    required this.brightness,
  });

  final Color background;

  /// Surface color for the reader chrome (top/bottom bars) and bottom sheets.
  ///
  /// This is a gentle wash of the theme's [accent], deliberately a step away
  /// from [background] so those surfaces read as distinct UI instead of
  /// blending into the page being read.
  final Color chrome;

  final Color text;
  final Color muted;
  final Color accent;

  /// Background tint behind selected text.
  ///
  /// Each theme gets an opaque, pre-tuned tint rather than a translucent
  /// accent: at 25% the accent was almost invisible on sepia and dark pages.
  /// Every value keeps at least 2:1 against [background] and 5:1 for [text]
  /// on top of it, so the selection reads clearly without hurting legibility.
  final Color selection;

  final Brightness brightness;

  static const ReaderTheme light = ReaderTheme(
    background: Color(0xFFFAFAF7),
    chrome: Color(0xFFE9EFE9),
    text: Color(0xFF1A1A1A),
    muted: Color(0xFF6A6A66),
    accent: Color(0xFF2E6E4E),
    selection: Color(0xFF9AB8A7),
    brightness: Brightness.light,
  );

  static const ReaderTheme sepia = ReaderTheme(
    background: Color(0xFFF4E8D1),
    chrome: Color(0xFFEDDFC8),
    text: Color(0xFF3B2F20),
    muted: Color(0xFF716045),
    // Darkened from 0xFF9C5B2B so accent text clears 4.5:1 on the chrome
    // (4.79:1) as well as the page (5.18:1), not just 3:1 large text.
    accent: Color(0xFF8F5024),
    selection: Color(0xFFC49C76),
    brightness: Brightness.light,
  );

  static const ReaderTheme dark = ReaderTheme(
    background: Color(0xFF121212),
    chrome: Color(0xFF1D2420),
    text: Color(0xFFCFCFC8),
    muted: Color(0xFF8B8B85),
    accent: Color(0xFF7FB894),
    selection: Color(0xFF3E5446),
    brightness: Brightness.dark,
  );

  static const ReaderTheme oled = ReaderTheme(
    background: Color(0xFF000000),
    chrome: Color(0xFF0C120E),
    text: Color(0xFFE6E6E1),
    muted: Color(0xFF868681),
    accent: Color(0xFF7FB894),
    selection: Color(0xFF334A3B),
    brightness: Brightness.dark,
  );

  static const ReaderTheme dusk = ReaderTheme(
    background: Color(0xFF1A1A2E),
    chrome: Color(0xFF232B38),
    text: Color(0xFFC8C8D4),
    muted: Color(0xFF9292A2),
    accent: Color(0xFF7FB894),
    selection: Color(0xFF3A524E),
    brightness: Brightness.dark,
  );

  static ReaderTheme byMode(ReaderThemeMode mode) => switch (mode) {
    ReaderThemeMode.light => light,
    ReaderThemeMode.sepia => sepia,
    ReaderThemeMode.dark => dark,
    ReaderThemeMode.dusk => dusk,
    ReaderThemeMode.oled => oled,
  };
}

final Map<ReaderTheme, ColorScheme> _readerSchemes = {};

/// The M3 tonal scheme for a reader theme.
///
/// The page colors stay reader specific, but every M3 component inside the
/// reader (sheets, bars, buttons, indicators) is coloured from this scheme
/// instead of a hardcoded hex. One scheme per [ReaderTheme], cached because
/// the themes are const singletons.
ColorScheme readerColorScheme(ReaderTheme theme) => _readerSchemes.putIfAbsent(
  theme,
  () => ColorScheme.fromSeed(
    seedColor: theme.accent,
    brightness: theme.brightness,
  ),
);

/// Describes a font available in the reader font picker.
class ReaderFont {
  const ReaderFont({required this.family, required this.label, this.subtitle});

  /// The `fontFamily` value stored in settings. `null` means system default.
  final String? family;

  /// Short display name for the dropdown.
  final String label;

  /// Optional description shown below the label.
  final String? subtitle;

  static const kDefault = 'Fraunces';
}

/// All fonts offered in the reader font picker.
const kReaderFonts = <ReaderFont>[
  ReaderFont(
    family: null,
    label: 'System default',
    subtitle: 'Respect the EPUB embedded font',
  ),
  ReaderFont(family: 'Fraunces', label: 'Fraunces'),
  ReaderFont(
    family: 'Literata',
    label: 'Literata',
    subtitle: 'Google reading serif',
  ),
  ReaderFont(family: 'Bitter', label: 'Bitter', subtitle: 'Slab serif'),
  ReaderFont(family: 'PT Serif', label: 'PT Serif'),
  ReaderFont(family: 'Georgia', label: 'Georgia', subtitle: 'System serif'),
  ReaderFont(
    family: 'Atkinson Hyperlegible',
    label: 'Atkinson Hyperlegible',
    subtitle: 'Accessibility first',
  ),
  ReaderFont(
    family: 'Source Sans 3',
    label: 'Source Sans 3',
    subtitle: 'Sans serif',
  ),
  ReaderFont(
    family: 'Public Sans',
    label: 'Public Sans',
    subtitle: 'Sans serif',
  ),
];

/// Default app UI font, used when the user hasn't picked one (`family: null`).
const kDefaultUiFont = 'Inter';

/// All fonts offered in the app UI font picker (settings screen). Sans-serif
/// only — the reader keeps its own serif-inclusive list in [kReaderFonts].
const kUiFonts = <ReaderFont>[
  ReaderFont(family: null, label: 'Inter', subtitle: 'Default sans'),
  ReaderFont(family: 'Roboto', label: 'Roboto', subtitle: 'System sans'),
  ReaderFont(
    family: 'Source Sans 3',
    label: 'Source Sans 3',
    subtitle: 'Warm grotesque',
  ),
  ReaderFont(
    family: 'Public Sans',
    label: 'Public Sans',
    subtitle: 'Neutral workhorse',
  ),
  ReaderFont(
    family: 'Atkinson Hyperlegible',
    label: 'Atkinson Hyperlegible',
    subtitle: 'Accessibility first',
  ),
];

class ReaderSettings {
  ReaderSettings({
    this.fontSize = 18,
    this.lineHeight = 1.6,
    this.appThemeMode = AppThemeMode.light,
    this.readerTheme = ReaderThemeMode.sepia,
    this.fontFamily,
    this.keepScreenOn = false,
    this.autoResumeOnRelaunch = false,
    this.readerOpenAtLastExit = false,
    this.brightness,
    this.volumeKeyTurns = false,
    this.pdfLayoutDirection = PdfLayoutDirection.vertical,
    this.pdfContinuousScroll = true,
    this.comicReadingMode = ComicReadingMode.paginated,
    this.comicReadingDirection = ComicReadingDirection.ltr,
    this.textJustification = TextJustification.justify,
    this.horizontalMargin = 20,
    this.comicFitMode = ComicFitMode.contain,
    this.lastZoomLevel = 1.0,
    this.uiFontFamily,
    this.uiTextScale = 1.0,
    this.respectCssStyles = true,
    this.overrideCssFontSize = false,
    this.overrideCssFontFamily = false,
    this.overrideCssColor = false,
    this.overrideCssTextAlign = false,
    this.overrideCssMargin = false,
    this.scanMode = ScanMode.device,
    this.scanFolder = '',
    this.defaultDictionary,
    this.highlightColorIndex = 0,
    this.readAloudRate = 1.0,
    this.readAloudEngine = ReadAloudEngineKind.system,
    this.readAloudPitch = 1.0,
    this.readAloudVoice,
    this.readAloudBookId,
    this.readAloudChapter = 0,
    this.readAloudOffset = 0,
  });

  double fontSize;
  double lineHeight;
  AppThemeMode appThemeMode;
  ReaderThemeMode readerTheme;
  String? fontFamily;
  bool keepScreenOn;

  /// When true, a relaunch (cold start) lands straight in the most recently
  /// read, unfinished book instead of the library.
  bool autoResumeOnRelaunch;

  /// Whether a reader screen was on screen when the app last died.
  ///
  /// True while a reader is open, cleared when the reader backs out. It is
  /// persisted under that name, so a process kill (foreground or background)
  /// leaves it true and a close from any other screen leaves it false.
  /// [autoResumeOnRelaunch] only resumes when this is also true.
  bool readerOpenAtLastExit;

  /// Screen brightness level (0.05–1.0). Null means follow system brightness.
  double? brightness;

  bool volumeKeyTurns;

  PdfLayoutDirection pdfLayoutDirection;
  bool pdfContinuousScroll;
  ComicReadingMode comicReadingMode;
  ComicReadingDirection comicReadingDirection;
  TextJustification textJustification;
  double horizontalMargin;
  ComicFitMode comicFitMode;

  /// Last zoom level used in PDF/comic reader (persists across sessions).
  double lastZoomLevel;

  String? uiFontFamily;
  double uiTextScale;

  /// Whether to apply CSS-derived styles from EPUB stylesheets.
  bool respectCssStyles;

  /// When [respectCssStyles] is true, these override specific CSS properties,
  /// forcing the user's preference instead of the EPUB stylesheet value.
  bool overrideCssFontSize;
  bool overrideCssFontFamily;
  bool overrideCssColor;
  bool overrideCssTextAlign;
  bool overrideCssMargin;

  /// Preferred scan type for the library's scan actions.
  ScanMode scanMode;

  /// Remembered folder for [ScanMode.folder]; empty until the user picks one.
  String scanFolder;

  /// Default dictionary used for word lookups.
  ///
  /// Null means ask every time (show the picker); [burrowDefaultDictionary]
  /// means the built-in offline dictionary; any other value is the Android
  /// package name of an external dictionary app.
  String? defaultDictionary;

  /// Index into [kHighlightColors] used by the selection toolbar.
  int highlightColorIndex;
  double readAloudRate;
  ReadAloudEngineKind readAloudEngine;
  double readAloudPitch;

  /// Android system TTS voice name. Null follows the device default voice.
  String? readAloudVoice;

  /// Resumable audiobook checkpoint. Cleared only when playback reaches the
  /// end of the book; retained across closing/reopening the reader.
  String? readAloudBookId;
  int readAloudChapter;
  int readAloudOffset;

  ReaderTheme get colors => ReaderTheme.byMode(readerTheme);

  TextStyle textStyle(BuildContext context) {
    return TextStyle(
      fontSize: fontSize,
      height: lineHeight,
      color: colors.text,
      fontFamily: fontFamily,
    );
  }

  Map<String, dynamic> toJson() => {
    'fontSize': fontSize,
    'lineHeight': lineHeight,
    'appThemeMode': appThemeMode.name,
    'readerTheme': readerTheme.name,
    'fontFamily': fontFamily,
    'keepScreenOn': keepScreenOn,
    'autoResumeOnRelaunch': autoResumeOnRelaunch,
    'readerOpenAtLastExit': readerOpenAtLastExit,
    'brightness': brightness,
    'volumeKeyTurns': volumeKeyTurns,
    'pdfLayoutDirection': pdfLayoutDirection.name,
    'pdfContinuousScroll': pdfContinuousScroll,
    'comicReadingMode': comicReadingMode.name,
    'comicReadingDirection': comicReadingDirection.name,
    'textJustification': textJustification.name,
    'horizontalMargin': horizontalMargin,
    'comicFitMode': comicFitMode.name,
    'lastZoomLevel': lastZoomLevel,
    'uiFontFamily': uiFontFamily,
    'uiTextScale': uiTextScale,
    'respectCssStyles': respectCssStyles,
    'overrideCssFontSize': overrideCssFontSize,
    'overrideCssFontFamily': overrideCssFontFamily,
    'overrideCssColor': overrideCssColor,
    'overrideCssTextAlign': overrideCssTextAlign,
    'overrideCssMargin': overrideCssMargin,
    'scanMode': scanMode.name,
    'scanFolder': scanFolder,
    'defaultDictionary': defaultDictionary,
    'highlightColorIndex': highlightColorIndex,
    'readAloudRate': readAloudRate,
    'readAloudEngine': readAloudEngine.name,
    'readAloudPitch': readAloudPitch,
    'readAloudVoice': readAloudVoice,
    'readAloudBookId': readAloudBookId,
    'readAloudChapter': readAloudChapter,
    'readAloudOffset': readAloudOffset,
  };

  /// Slider ranges the UI offers; persisted values are clamped to them so a
  /// corrupt or hand-edited pref can't produce a degenerate text style.
  static const fontSizeRange = (13.0, 30.0);
  static const lineHeightRange = (1.2, 2.2);
  static const uiTextScaleRange = (0.8, 1.2);

  static double _clampTo((double, double) range, double v, double fallback) {
    if (v.isNaN || v.isInfinite) return fallback;
    return v.clamp(range.$1, range.$2);
  }

  static ReaderSettings fromJson(Map<String, dynamic> json) => ReaderSettings(
    fontSize: _clampTo(
      fontSizeRange,
      (json['fontSize'] as num?)?.toDouble() ?? 18,
      18,
    ),
    lineHeight: _clampTo(
      lineHeightRange,
      (json['lineHeight'] as num?)?.toDouble() ?? 1.6,
      1.6,
    ),
    appThemeMode: AppThemeMode.values.firstWhere(
      (m) => m.name == json['appThemeMode'],
      orElse: () => AppThemeMode.light,
    ),
    readerTheme: ReaderThemeMode.values.firstWhere(
      (m) => m.name == (json['readerTheme'] ?? json['theme']),
      orElse: () => ReaderThemeMode.sepia,
    ),
    fontFamily: _migrateFontFamily(json),
    keepScreenOn: json['keepScreenOn'] as bool? ?? false,
    autoResumeOnRelaunch: json['autoResumeOnRelaunch'] as bool? ?? false,
    readerOpenAtLastExit: json['readerOpenAtLastExit'] as bool? ?? false,
    brightness: _parseBrightness(json),
    volumeKeyTurns: json['volumeKeyTurns'] as bool? ?? false,
    pdfLayoutDirection: PdfLayoutDirection.values.firstWhere(
      (d) => d.name == json['pdfLayoutDirection'],
      orElse: () => PdfLayoutDirection.vertical,
    ),
    pdfContinuousScroll: json['pdfContinuousScroll'] as bool? ?? true,
    comicReadingMode: ComicReadingMode.values.firstWhere(
      (m) => m.name == json['comicReadingMode'],
      orElse: () => ComicReadingMode.paginated,
    ),
    comicReadingDirection: ComicReadingDirection.values.firstWhere(
      (d) => d.name == json['comicReadingDirection'],
      orElse: () => ComicReadingDirection.ltr,
    ),
    textJustification: TextJustification.values.firstWhere(
      (j) => j.name == json['textJustification'],
      orElse: () => TextJustification.justify,
    ),
    horizontalMargin: _clampTo(
      const (8.0, 40.0),
      (json['horizontalMargin'] as num?)?.toDouble() ?? 20,
      20,
    ),
    comicFitMode: ComicFitMode.values.firstWhere(
      (m) => m.name == json['comicFitMode'],
      orElse: () => ComicFitMode.contain,
    ),
    lastZoomLevel: _clampTo(
      const (0.5, 5.0),
      (json['lastZoomLevel'] as num?)?.toDouble() ?? 1.0,
      1.0,
    ),
    uiFontFamily: _migrateUiFontFamily(json),
    uiTextScale: _clampTo(
      uiTextScaleRange,
      (json['uiTextScale'] as num?)?.toDouble() ?? 1.0,
      1.0,
    ),
    respectCssStyles: json['respectCssStyles'] as bool? ?? true,
    overrideCssFontSize: json['overrideCssFontSize'] as bool? ?? false,
    overrideCssFontFamily: json['overrideCssFontFamily'] as bool? ?? false,
    overrideCssColor: json['overrideCssColor'] as bool? ?? false,
    overrideCssTextAlign: json['overrideCssTextAlign'] as bool? ?? false,
    overrideCssMargin: json['overrideCssMargin'] as bool? ?? false,
    scanMode: ScanMode.values.firstWhere(
      (m) => m.name == json['scanMode'],
      orElse: () => ScanMode.device,
    ),
    scanFolder: json['scanFolder'] as String? ?? '',
    defaultDictionary: json['defaultDictionary'] as String?,
    highlightColorIndex: ((json['highlightColorIndex'] as num?)?.toInt() ?? 0)
        .clamp(0, kHighlightColorCount - 1),
    readAloudRate: _clampTo(
      const (0.5, 2.0),
      (json['readAloudRate'] as num?)?.toDouble() ?? 1.0,
      1.0,
    ),
    readAloudPitch: _clampTo(
      const (0.5, 2.0),
      (json['readAloudPitch'] as num?)?.toDouble() ?? 1.0,
      1.0,
    ),
    readAloudEngine: ReadAloudEngineKind.values.firstWhere(
      (kind) => kind.name == json['readAloudEngine'],
      orElse: () => ReadAloudEngineKind.system,
    ),
    readAloudVoice: json['readAloudVoice'] as String?,
    readAloudBookId: json['readAloudBookId'] as String?,
    readAloudChapter: (json['readAloudChapter'] as num?)?.toInt() ?? 0,
    readAloudOffset: (json['readAloudOffset'] as num?)?.toInt() ?? 0,
  );

  /// Migrate the legacy `serif` bool to the new `fontFamily` string.
  static String? _migrateFontFamily(Map<String, dynamic> json) {
    final saved = json['fontFamily'] as String?;
    if (saved != null) {
      // Validate against known fonts; fall back to null (system default) for
      // removed or unknown values (e.g. old 'Roboto Flex', 'serif', 'sans-serif').
      return kReaderFonts.any((f) => f.family == saved) ? saved : null;
    }
    final serif = json['serif'] as bool?;
    if (serif == true) return 'Georgia';
    return null;
  }

  /// Validate the saved UI font against [kUiFonts]. Old serif choices (e.g.
  /// 'Fraunces', 'Bitter') fall back to null so the picker shows the new
  /// sans-serif default instead of a value no longer in the list.
  static String? _migrateUiFontFamily(Map<String, dynamic> json) {
    final saved = json['uiFontFamily'] as String?;
    if (saved == null) return null;
    return kUiFonts.any((f) => f.family == saved) ? saved : null;
  }

  /// Migrate legacy `dimmer` (0.3–1.0, 1.0 = no dim) into `brightness`
  /// (0.05–1.0, null = follow system). Legacy values at 1.0 become null.
  static double? _parseBrightness(Map<String, dynamic> json) {
    final raw = json['brightness'] as num?;
    if (raw != null) {
      final v = raw.toDouble();
      // Non-finite values must never reach the platform brightness channel.
      if (!v.isFinite) return null; // follow system
      return v.clamp(kMinBrightness, 1.0);
    }
    // Legacy dimmer migration.
    final dimmer = json['dimmer'] as num?;
    if (dimmer != null) {
      final v = dimmer.toDouble();
      if (!v.isFinite || v >= 1.0) return null; // 100% → follow system
      return v.clamp(kMinBrightness, 1.0);
    }
    return null; // no value saved → follow system
  }
}
