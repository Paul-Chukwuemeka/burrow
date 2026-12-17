import 'dart:async';

import 'package:flutter/material.dart';
import '../theme/burrow_tokens.dart';

import '../models/book.dart';
import '../models/reader_settings.dart';
import '../services/brightness_controller.dart';
import '../theme/touch_target.dart';
import '../theme/motion.dart';
import '../utils/scrubber_haptics.dart';

/// Bottom sheet for reading preferences. Mutates the passed [settings] object
/// and calls [onChanged] when a tweak is *settled* so the reader can
/// repaginate.
///
/// Notification is deliberately not per-frame: font size and line height
/// change the text layout, and repagination is far too expensive to run on
/// every division a slider drag crosses. Sliders therefore update the shared
/// settings object continuously (so labels track the thumb) but only notify on
/// [Slider.onChangeEnd], with a debounce as a safety net. Discrete controls
/// notify immediately.
abstract final class SettingsSheet {
  /// Safety net for callers/gestures that never deliver `onChangeEnd`. Longer
  /// than a plausible gap between slider divisions during a drag, so a fast
  /// drag commits exactly once (on release) rather than mid-drag.
  static const commitDebounce = Duration(milliseconds: 400);

  static Future<void> show(
    BuildContext context, {
    required ReaderSettings settings,
    required VoidCallback onChanged,
    BookFormat format = BookFormat.epub,
    VoidCallback? onPdfFitWidth,
    VoidCallback? onPdfFitPage,
    ReaderOrientationMode orientation = ReaderOrientationMode.system,
    ValueChanged<ReaderOrientationMode>? onOrientationChanged,
  }) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      showDragHandle: false,
      builder: (_) => _ThemedSheet(
        settings: settings,
        onChanged: onChanged,
        format: format,
        onPdfFitWidth: onPdfFitWidth,
        onPdfFitPage: onPdfFitPage,
        orientation: orientation,
        onOrientationChanged: onOrientationChanged,
      ),
    );
  }
}

class _ThemedSheet extends StatefulWidget {
  const _ThemedSheet({
    required this.settings,
    required this.onChanged,
    this.format = BookFormat.epub,
    this.onPdfFitWidth,
    this.onPdfFitPage,
    this.orientation = ReaderOrientationMode.system,
    this.onOrientationChanged,
  });
  final ReaderSettings settings;
  final VoidCallback onChanged;
  final BookFormat format;
  final VoidCallback? onPdfFitWidth;
  final VoidCallback? onPdfFitPage;
  final ReaderOrientationMode orientation;
  final ValueChanged<ReaderOrientationMode>? onOrientationChanged;

  @override
  State<_ThemedSheet> createState() => _ThemedSheetState();
}

class _ThemedSheetState extends State<_ThemedSheet> {
  Timer? _debounce;

  /// Ticks while the brightness slider crosses a division.
  final ScrubberHaptics _brightnessHaptics = ScrubberHaptics();

  /// Current system brightness, used only to show a truthful slider position
  /// while the setting is on Auto. It is never written back to the setting.
  double? _systemLevel;

  late ReaderOrientationMode _orientation;

  ReaderSettings get settings => widget.settings;

  @override
  void initState() {
    super.initState();
    _orientation = widget.orientation;
    if (settings.brightness == null) {
      unawaited(_refreshSystemLevel());
    }
  }

  Future<void> _refreshSystemLevel() async {
    final value = await BrightnessController.instance.current();
    if (!mounted || settings.brightness != null) return;
    setState(() {
      _systemLevel = value.isFinite
          ? value.clamp(kMinBrightness, 1.0).toDouble()
          : 1.0;
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  /// Notify now, cancelling any pending debounce.
  void _commit() {
    _debounce?.cancel();
    _debounce = null;
    widget.onChanged();
  }

  /// Notify once the value stops changing. Used while a slider or a held
  /// stepper is changing so an in-progress gesture never repaginates per step.
  void _commitDebounced() {
    _debounce?.cancel();
    _debounce = Timer(SettingsSheet.commitDebounce, () {
      _debounce = null;
      widget.onChanged();
    });
  }

  /// A discrete change: apply and notify immediately.
  void _update(void Function() mutate) {
    setState(mutate);
    _commit();
  }

  /// A continuous change mid-gesture: apply so labels track the value, but
  /// defer notification.
  void _preview(void Function() mutate) {
    setState(mutate);
    _commitDebounced();
  }

  // ── Shared sections ────────────────────────────────────────────────────────

  Widget _buildBrightness(ReaderTheme theme, ColorScheme scheme) {
    final auto = settings.brightness == null;
    final level = (settings.brightness ?? _systemLevel ?? 1.0)
        .clamp(kMinBrightness, 1.0)
        .toDouble();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.brightness_6_outlined, color: theme.muted, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Brightness',
                style: TextStyle(
                  fontSize: BurrowType.bodyMedium,
                  color: theme.text,
                ),
              ),
            ),
            _AutoChip(
              selected: auto,
              theme: theme,
              onTap: _toggleBrightnessAuto,
            ),
          ],
        ),
        const SizedBox(height: 2),
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 14,
            trackShape: const _BrightnessTrackShape(),
            thumbShape: const _PillThumbShape(),
            overlayShape: SliderComponentShape.noOverlay,
            tickMarkShape: SliderTickMarkShape.noTickMark,
            activeTrackColor: theme.accent,
            inactiveTrackColor: theme.muted.withValues(alpha: 0.28),
            thumbColor: theme.accent,
            valueIndicatorColor: scheme.inverseSurface,
            valueIndicatorTextStyle: TextStyle(color: scheme.onInverseSurface),
            showValueIndicator: ShowValueIndicator.onlyForDiscrete,
          ),
          child: Slider(
            value: level,
            min: kMinBrightness,
            max: 1.0,
            divisions: 19,
            label: '${(level * 100).round()}%',
            semanticFormatterCallback: (v) =>
                'Brightness ${(v * 100).round()} percent',
            onChanged: (v) {
              _brightnessHaptics.tick();
              _preview(() => settings.brightness = v);
              unawaited(BrightnessController.instance.apply(v));
            },
            onChangeEnd: (_) {
              _brightnessHaptics.reset();
              _commit();
            },
          ),
        ),
      ],
    );
  }

  void _toggleBrightnessAuto() {
    if (settings.brightness != null) {
      _update(() => settings.brightness = null);
      unawaited(_refreshSystemLevel());
      return;
    }
    BrightnessController.instance.current().then((value) {
      if (!mounted) return;
      final level = value.isFinite
          ? value.clamp(kMinBrightness, 1.0).toDouble()
          : 1.0;
      _update(() => settings.brightness = level);
    });
  }

  Widget _buildThemeSwatches(ReaderTheme theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.palette_outlined, color: theme.muted, size: 20),
            const SizedBox(width: 12),
            Text(
              'Theme',
              style: TextStyle(
                fontSize: BurrowType.bodyMedium,
                color: theme.text,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final mode in ReaderThemeMode.values)
              _ThemeSwatch(
                mode: mode,
                selected: settings.readerTheme == mode,
                onTap: () => _update(() => settings.readerTheme = mode),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildOrientationRow(ReaderTheme theme) {
    return _SettingRow(
      theme: theme,
      stack: true,
      icon: Icons.screen_rotation,
      label: 'Rotation',
      trailing: SegmentedButton<ReaderOrientationMode>(
        segments: [
          ButtonSegment(
            value: ReaderOrientationMode.system,
            label: Text('Auto', style: TextStyle(color: theme.text)),
          ),
          ButtonSegment(
            value: ReaderOrientationMode.portrait,
            label: Text('Portrait', style: TextStyle(color: theme.text)),
          ),
          ButtonSegment(
            value: ReaderOrientationMode.landscape,
            label: Text('Landscape', style: TextStyle(color: theme.text)),
          ),
        ],
        selected: {_orientation},
        showSelectedIcon: false,
        style: const ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(0, kMinTouchTarget)),
        ),
        onSelectionChanged: (selection) {
          final mode = selection.first;
          setState(() => _orientation = mode);
          widget.onOrientationChanged?.call(mode);
        },
      ),
    );
  }

  Widget _buildFontRow(ReaderTheme theme, ColorScheme scheme) {
    final current = kReaderFonts.firstWhere(
      (font) => font.family == settings.fontFamily,
      orElse: () => kReaderFonts.first,
    );
    final disabled = settings.respectCssStyles;
    return Semantics(
      button: true,
      enabled: !disabled,
      label: disabled
          ? 'Font, ${current.label}, unavailable while Respect EPUB styles is on'
          : 'Font, ${current.label}',
      onTap: disabled ? null : () => _openFontPicker(theme),
      excludeSemantics: true,
      child: Opacity(
        opacity: disabled ? 0.42 : 1,
        child: IgnorePointer(
          ignoring: disabled,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _openFontPicker(theme),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Row(
                  children: [
                    Icon(
                      Icons.font_download_outlined,
                      color: theme.muted,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Font',
                            style: TextStyle(
                              color: theme.muted,
                              fontSize: BurrowType.bodySmall,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            current.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: theme.text,
                              fontSize: BurrowType.titleSmall,
                              fontFamily: current.family,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: theme.muted, size: 22),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openFontPicker(ReaderTheme theme) {
    if (settings.respectCssStyles) return Future<void>.value();
    final scheme = readerColorScheme(theme);
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      showDragHandle: false,
      builder: (sheetContext) => _FontPickerSheet(
        theme: theme,
        selected: settings.fontFamily,
        onSelected: (family) {
          Navigator.of(sheetContext).pop();
          _update(() => settings.fontFamily = family);
        },
        scheme: scheme,
      ),
    );
  }

  Widget _buildStepperRow(
    ReaderTheme theme,
    ColorScheme scheme, {
    required IconData icon,
    required String label,
    required String value,
    required String semanticValue,
    required bool enabled,
    required VoidCallback? onDecrease,
    required VoidCallback? onIncrease,
  }) {
    return Opacity(
      opacity: enabled ? 1 : 0.42,
      child: IgnorePointer(
        ignoring: !enabled,
        child: _SettingRow(
          theme: theme,
          icon: icon,
          label: label,
          trailing: _StepperPill(
            value: value,
            semanticValue: semanticValue,
            enabled: enabled,
            theme: theme,
            scheme: scheme,
            decreaseLabel: 'Decrease $label',
            increaseLabel: 'Increase $label',
            onDecrease: onDecrease,
            onIncrease: onIncrease,
            onStepEnd: _commit,
          ),
        ),
      ),
    );
  }

  Widget _buildTextGroup(ReaderTheme theme, ColorScheme scheme) {
    final css = settings.respectCssStyles;
    return _SectionGroup(
      label: 'Text',
      scheme: scheme,
      children: [
        _buildStepperRow(
          theme,
          scheme,
          icon: Icons.text_fields,
          label: 'Font size',
          value: '${settings.fontSize.round()}',
          semanticValue: '${settings.fontSize.round()} points',
          enabled: !css,
          onDecrease: settings.fontSize > ReaderSettings.fontSizeRange.$1
              ? () => _preview(
                  () => settings.fontSize = (settings.fontSize - 1).clamp(
                    ReaderSettings.fontSizeRange.$1,
                    ReaderSettings.fontSizeRange.$2,
                  ),
                )
              : null,
          onIncrease: settings.fontSize < ReaderSettings.fontSizeRange.$2
              ? () => _preview(
                  () => settings.fontSize = (settings.fontSize + 1).clamp(
                    ReaderSettings.fontSizeRange.$1,
                    ReaderSettings.fontSizeRange.$2,
                  ),
                )
              : null,
        ),
        _buildStepperRow(
          theme,
          scheme,
          icon: Icons.format_line_spacing,
          label: 'Line height',
          value: settings.lineHeight.toStringAsFixed(1),
          semanticValue: settings.lineHeight.toStringAsFixed(1),
          enabled: !css,
          onDecrease: settings.lineHeight > ReaderSettings.lineHeightRange.$1
              ? () => _preview(
                  () => settings.lineHeight = (settings.lineHeight - 0.1).clamp(
                    ReaderSettings.lineHeightRange.$1,
                    ReaderSettings.lineHeightRange.$2,
                  ),
                )
              : null,
          onIncrease: settings.lineHeight < ReaderSettings.lineHeightRange.$2
              ? () => _preview(
                  () => settings.lineHeight = (settings.lineHeight + 0.1).clamp(
                    ReaderSettings.lineHeightRange.$1,
                    ReaderSettings.lineHeightRange.$2,
                  ),
                )
              : null,
        ),
        _SettingRow(
          theme: theme,
          icon: Icons.format_align_left,
          label: 'Justification',
          trailing: _SegmentedPill<TextJustification>(
            theme: theme,
            scheme: scheme,
            width: 176,
            selected: settings.textJustification,
            segments: const [
              (value: TextJustification.left, label: 'Left'),
              (value: TextJustification.justify, label: 'Justify'),
            ],
            onChanged: (value) =>
                _update(() => settings.textJustification = value),
          ),
        ),
        _buildStepperRow(
          theme,
          scheme,
          icon: Icons.swap_horiz,
          label: 'Margin',
          value: '${settings.horizontalMargin.round()}',
          semanticValue: '${settings.horizontalMargin.round()} points',
          enabled: true,
          onDecrease: settings.horizontalMargin > 8
              ? () => _preview(
                  () => settings.horizontalMargin =
                      (settings.horizontalMargin - 2).clamp(8.0, 40.0),
                )
              : null,
          onIncrease: settings.horizontalMargin < 40
              ? () => _preview(
                  () => settings.horizontalMargin =
                      (settings.horizontalMargin + 2).clamp(8.0, 40.0),
                )
              : null,
        ),
      ],
    );
  }

  List<Widget> _buildMisc(ReaderTheme theme, ColorScheme scheme) => [
    _ToggleRow(
      icon: Icons.screen_lock_portrait,
      label: 'Keep screen on',
      description: 'Stop the screen from sleeping.',
      value: settings.keepScreenOn,
      theme: theme,
      scheme: scheme,
      onChanged: (v) => _update(() => settings.keepScreenOn = v),
    ),
  ];

  Widget _buildBehaviorGroup(
    ReaderTheme theme,
    ColorScheme scheme, {
    required bool includeEpubStyles,
  }) {
    return _SectionGroup(
      label: 'Behavior',
      scheme: scheme,
      children: [
        if (includeEpubStyles)
          _ToggleRow(
            icon: Icons.code,
            label: 'Respect EPUB styles',
            description: settings.respectCssStyles
                ? 'Font and spacing come from the book.'
                : "Use the book's embedded typography.",
            value: settings.respectCssStyles,
            theme: theme,
            scheme: scheme,
            onChanged: (v) => _update(() => settings.respectCssStyles = v),
          ),
        ..._buildMisc(theme, scheme),
      ],
    );
  }

  // ── Format-specific panels ─────────────────────────────────────────────────

  List<Widget> _buildReflowableGroups(ReaderTheme theme, ColorScheme scheme) {
    return [
      _SectionGroup(
        label: 'Appearance',
        scheme: scheme,
        children: [
          _buildBrightness(theme, scheme),
          _buildThemeSwatches(theme),
          if (widget.onOrientationChanged != null) _buildOrientationRow(theme),
          _buildFontRow(theme, scheme),
        ],
      ),
      _buildTextGroup(theme, scheme),
      _buildBehaviorGroup(theme, scheme, includeEpubStyles: true),
    ];
  }

  List<Widget> _buildPdfGroups(ReaderTheme theme, ColorScheme scheme) {
    return [
      _SectionGroup(
        label: 'Appearance',
        scheme: scheme,
        children: [
          _buildBrightness(theme, scheme),
          _buildThemeSwatches(theme),
          if (widget.onOrientationChanged != null) _buildOrientationRow(theme),
        ],
      ),
      _SectionGroup(
        label: 'Reading',
        scheme: scheme,
        children: [
          _SettingRow(
            theme: theme,
            stack: true,
            icon: Icons.swap_horiz,
            label: 'Scroll direction',
            trailing: SegmentedButton<PdfLayoutDirection>(
              segments: [
                ButtonSegment(
                  value: PdfLayoutDirection.vertical,
                  label: Text('Vert', style: TextStyle(color: theme.text)),
                  icon: Icon(Icons.swap_vert, size: 16),
                ),
                ButtonSegment(
                  value: PdfLayoutDirection.horizontalLtr,
                  label: Text('\u2190', style: TextStyle(color: theme.text)),
                  icon: Icon(Icons.arrow_back, size: 16),
                ),
                ButtonSegment(
                  value: PdfLayoutDirection.horizontalRtl,
                  label: Text('\u2192', style: TextStyle(color: theme.text)),
                  icon: Icon(Icons.arrow_forward, size: 16),
                ),
              ],
              selected: {settings.pdfLayoutDirection},
              showSelectedIcon: false,
              style: const ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size(0, kMinTouchTarget)),
              ),
              onSelectionChanged: (s) =>
                  _update(() => settings.pdfLayoutDirection = s.first),
            ),
          ),
          _ToggleRow(
            icon: Icons.view_stream,
            label: 'Continuous scroll',
            value: settings.pdfContinuousScroll,
            theme: theme,
            scheme: scheme,
            onChanged: (v) => _update(() => settings.pdfContinuousScroll = v),
          ),
          _ToggleRow(
            icon: Icons.auto_stories,
            label: 'Landscape spreads',
            description: 'Show two pages side by side in landscape.',
            value: settings.landscapeSpreads,
            theme: theme,
            scheme: scheme,
            onChanged: (v) => _update(() => settings.landscapeSpreads = v),
          ),
          if (widget.onPdfFitWidth != null || widget.onPdfFitPage != null)
            _SettingRow(
              theme: theme,
              icon: Icons.zoom_in,
              label: 'Zoom fit',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.onPdfFitWidth != null)
                    TextButton(
                      onPressed: widget.onPdfFitWidth,
                      child: Text(
                        'Width',
                        style: TextStyle(color: theme.accent, fontSize: 13),
                      ),
                    ),
                  if (widget.onPdfFitPage != null)
                    TextButton(
                      onPressed: widget.onPdfFitPage,
                      child: Text(
                        'Page',
                        style: TextStyle(color: theme.accent, fontSize: 13),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
      _buildBehaviorGroup(theme, scheme, includeEpubStyles: false),
    ];
  }

  List<Widget> _buildComicGroups(ReaderTheme theme, ColorScheme scheme) {
    return [
      _SectionGroup(
        label: 'Appearance',
        scheme: scheme,
        children: [
          _buildBrightness(theme, scheme),
          _buildThemeSwatches(theme),
          if (widget.onOrientationChanged != null) _buildOrientationRow(theme),
        ],
      ),
      _SectionGroup(
        label: 'Reading',
        scheme: scheme,
        children: [
          _ToggleRow(
            icon: Icons.menu_book,
            label: 'Paginated reading',
            value: settings.comicReadingMode == ComicReadingMode.paginated,
            theme: theme,
            scheme: scheme,
            onChanged: (v) => _update(
              () => settings.comicReadingMode = v
                  ? ComicReadingMode.paginated
                  : ComicReadingMode.vertical,
            ),
          ),
          if (settings.comicReadingMode == ComicReadingMode.paginated)
            _ToggleRow(
              icon: Icons.auto_stories,
              label: 'Landscape spreads',
              description: 'Show two pages side by side in landscape.',
              value: settings.landscapeSpreads,
              theme: theme,
              scheme: scheme,
              onChanged: (v) => _update(() => settings.landscapeSpreads = v),
            ),
          if (settings.comicReadingMode == ComicReadingMode.paginated)
            _SettingRow(
              theme: theme,
              stack: true,
              icon: Icons.swap_horiz,
              label: 'Scroll direction',
              trailing: SegmentedButton<ComicReadingDirection>(
                segments: [
                  ButtonSegment(
                    value: ComicReadingDirection.ltr,
                    label: Text('\u2190', style: TextStyle(color: theme.text)),
                    icon: Icon(Icons.arrow_back, size: 16),
                  ),
                  ButtonSegment(
                    value: ComicReadingDirection.rtl,
                    label: Text('\u2192', style: TextStyle(color: theme.text)),
                    icon: Icon(Icons.arrow_forward, size: 16),
                  ),
                ],
                selected: {settings.comicReadingDirection},
                showSelectedIcon: false,
                style: const ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(Size(0, kMinTouchTarget)),
                ),
                onSelectionChanged: (s) =>
                    _update(() => settings.comicReadingDirection = s.first),
              ),
            ),
          _SettingRow(
            theme: theme,
            stack: true,
            icon: Icons.fit_screen,
            label: 'Image fit',
            trailing: SegmentedButton<ComicFitMode>(
              segments: [
                ButtonSegment(
                  value: ComicFitMode.contain,
                  label: Text('Fit', style: TextStyle(color: theme.text)),
                ),
                ButtonSegment(
                  value: ComicFitMode.fitWidth,
                  label: Text('Width', style: TextStyle(color: theme.text)),
                ),
                ButtonSegment(
                  value: ComicFitMode.fitHeight,
                  label: Text('Height', style: TextStyle(color: theme.text)),
                ),
              ],
              selected: {settings.comicFitMode},
              showSelectedIcon: false,
              style: const ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size(0, kMinTouchTarget)),
              ),
              onSelectionChanged: (s) =>
                  _update(() => settings.comicFitMode = s.first),
            ),
          ),
        ],
      ),
      _buildBehaviorGroup(theme, scheme, includeEpubStyles: false),
    ];
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = settings.colors;
    final scheme = readerColorScheme(theme);
    final groups = switch (widget.format) {
      BookFormat.epub ||
      BookFormat.txt => _buildReflowableGroups(theme, scheme),
      BookFormat.pdf => _buildPdfGroups(theme, scheme),
      BookFormat.cbz || BookFormat.cbr => _buildComicGroups(theme, scheme),
    };

    return _SheetSurface(
      theme: theme,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < groups.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              groups[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// The shared sheet shell: tonal surface, 28dp top corners, drag handle and a
/// bounded height so the content scrolls instead of running off a small phone.
class _SheetSurface extends StatelessWidget {
  const _SheetSurface({required this.theme, required this.child});

  final ReaderTheme theme;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = readerColorScheme(theme);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.92,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tonal container holding one labelled group of settings.
class _SectionGroup extends StatelessWidget {
  const _SectionGroup({
    required this.label,
    required this.scheme,
    required this.children,
  });

  final String label;
  final ColorScheme scheme;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Semantics(
            header: true,
            child: Text(
              label,
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: BurrowType.labelMedium,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              children[i],
            ],
          ],
        ),
      ],
    );
  }
}

/// A label row with an optional description and a trailing control.
class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.theme,
    required this.icon,
    required this.label,
    required this.trailing,
    this.stack = false,
  });

  final ReaderTheme theme;
  final IconData icon;
  final String label;
  final Widget trailing;

  /// Put the control on its own line even when the row has room. Used for wide
  /// segmented controls whose labels cannot shrink like text.
  final bool stack;

  @override
  Widget build(BuildContext context) {
    final leading = Row(
      children: [
        Icon(icon, color: theme.muted, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: BurrowType.bodyMedium,
              color: theme.text,
            ),
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (stack || constraints.maxWidth < 320) {
          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                leading,
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerRight, child: trailing),
              ],
            ),
          );
        }
        return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Expanded(child: leading),
              const SizedBox(width: 8),
              trailing,
            ],
          ),
        );
      },
    );
  }
}

class _AutoChip extends StatelessWidget {
  const _AutoChip({
    required this.selected,
    required this.theme,
    required this.onTap,
  });

  final bool selected;
  final ReaderTheme theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: 'Auto brightness',
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: selected ? 'Auto brightness on' : 'Auto brightness off',
        excludeFromSemantics: true,
        child: withMinTouchTarget(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Material(
                color: selected
                    ? theme.accent.withValues(alpha: 0.16)
                    : Colors.transparent,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: selected
                        ? theme.accent.withValues(alpha: 0.5)
                        : theme.muted.withValues(alpha: 0.35),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onTap,
                  customBorder: const StadiumBorder(),
                  child: SizedBox(
                    height: 36,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (selected) ...[
                            Icon(Icons.check, size: 16, color: theme.accent),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            'Auto',
                            style: TextStyle(
                              color: selected ? theme.accent : theme.muted,
                              fontSize: BurrowType.labelLarge,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeSwatch extends StatefulWidget {
  const _ThemeSwatch({
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final ReaderThemeMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ThemeSwatch> createState() => _ThemeSwatchState();
}

class _ThemeSwatchState extends State<_ThemeSwatch> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = ReaderTheme.byMode(widget.mode);
    final label = _themeLabel(widget.mode);
    final duration = motionDuration(context, const Duration(milliseconds: 150));
    return Semantics(
      button: true,
      selected: widget.selected,
      label: '$label theme',
      onTap: widget.onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: SizedBox(
          width: kMinTouchTarget,
          height: kMinTouchTarget,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(
                end: widget.selected || _pressed ? 16 : kMinTouchTarget / 2,
              ),
              duration: duration,
              curve: Curves.easeOut,
              builder: (context, radius, _) {
                final side = BorderSide(
                  color: widget.selected ? colors.accent : colors.muted,
                  width: widget.selected ? 3 : 1.5,
                );
                final shape = radius >= kMinTouchTarget / 2 - 0.1
                    ? CircleBorder(side: side)
                    : RoundedSuperellipseBorder(
                        borderRadius: BorderRadius.circular(radius),
                        side: side,
                      );
                return Material(
                  color: colors.background,
                  shape: shape,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    customBorder: shape,
                    onTap: widget.onTap,
                    onHighlightChanged: (value) {
                      if (_pressed == value) return;
                      setState(() => _pressed = value);
                    },
                    child: Center(
                      child: widget.selected
                          ? Icon(Icons.check, size: 20, color: colors.accent)
                          : _themeIcon(widget.mode, colors),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

Icon? _themeIcon(ReaderThemeMode mode, ReaderTheme colors) {
  return switch (mode) {
    ReaderThemeMode.dark => Icon(
      Icons.dark_mode_outlined,
      size: 18,
      color: colors.muted,
    ),
    ReaderThemeMode.dusk => Icon(
      Icons.nightlight_outlined,
      size: 18,
      color: colors.muted,
    ),
    ReaderThemeMode.oled => Icon(
      Icons.lens_blur_outlined,
      size: 18,
      color: colors.muted,
    ),
    _ => null,
  };
}

String _themeLabel(ReaderThemeMode mode) => switch (mode) {
  ReaderThemeMode.light => 'Light',
  ReaderThemeMode.sepia => 'Sepia',
  ReaderThemeMode.dark => 'Dark',
  ReaderThemeMode.dusk => 'Dusk',
  ReaderThemeMode.oled => 'OLED',
};

class _StepperPill extends StatelessWidget {
  const _StepperPill({
    required this.value,
    required this.semanticValue,
    required this.enabled,
    required this.theme,
    required this.scheme,
    required this.decreaseLabel,
    required this.increaseLabel,
    required this.onDecrease,
    required this.onIncrease,
    required this.onStepEnd,
  });

  final String value;
  final String semanticValue;
  final bool enabled;
  final ReaderTheme theme;
  final ColorScheme scheme;
  final String decreaseLabel;
  final String increaseLabel;
  final VoidCallback? onDecrease;
  final VoidCallback? onIncrease;
  final VoidCallback onStepEnd;

  @override
  Widget build(BuildContext context) {
    final divider = Container(
      width: 1,
      height: 24,
      color: scheme.outlineVariant.withValues(alpha: 0.6),
    );
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      shape: StadiumBorder(
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: kMinTouchTarget,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _StepperButton(
              icon: Icons.remove,
              label: decreaseLabel,
              semanticValue: semanticValue,
              onStep: enabled ? onDecrease : null,
              onStepEnd: onStepEnd,
              color: theme.accent,
            ),
            divider,
            SizedBox(
              width: 46,
              child: Semantics(
                label: semanticValue,
                excludeSemantics: true,
                child: Text(
                  value,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: enabled ? theme.text : theme.muted,
                    fontSize: BurrowType.bodyMedium,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            divider,
            _StepperButton(
              icon: Icons.add,
              label: increaseLabel,
              semanticValue: semanticValue,
              onStep: enabled ? onIncrease : null,
              onStepEnd: onStepEnd,
              color: theme.accent,
            ),
          ],
        ),
      ),
    );
  }
}

class _StepperButton extends StatefulWidget {
  const _StepperButton({
    required this.icon,
    required this.label,
    required this.semanticValue,
    required this.onStep,
    required this.onStepEnd,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String semanticValue;
  final VoidCallback? onStep;
  final VoidCallback onStepEnd;
  final Color color;

  @override
  State<_StepperButton> createState() => _StepperButtonState();
}

class _StepperButtonState extends State<_StepperButton> {
  static const _holdDelay = Duration(milliseconds: 450);
  static const _repeat = Duration(milliseconds: 90);

  Timer? _holdTimer;
  Timer? _repeatTimer;
  bool _repeating = false;
  bool _suppressTap = false;

  @override
  void dispose() {
    _holdTimer?.cancel();
    _repeatTimer?.cancel();
    super.dispose();
  }

  void _pointerDown(PointerDownEvent _) {
    if (widget.onStep == null) return;
    _suppressTap = false;
    _holdTimer?.cancel();
    _holdTimer = Timer(_holdDelay, () {
      if (!mounted || widget.onStep == null) return;
      _repeating = true;
      widget.onStep!();
      _repeatTimer = Timer.periodic(_repeat, (_) {
        if (!mounted || widget.onStep == null) return;
        widget.onStep!();
      });
    });
  }

  void _pointerUp(PointerUpEvent _) {
    _holdTimer?.cancel();
    _holdTimer = null;
    _repeatTimer?.cancel();
    _repeatTimer = null;
    if (_repeating) {
      _repeating = false;
      _suppressTap = true;
      widget.onStepEnd();
    }
  }

  void _pointerCancel(PointerCancelEvent _) {
    _holdTimer?.cancel();
    _holdTimer = null;
    _repeatTimer?.cancel();
    _repeatTimer = null;
    if (_repeating) {
      _repeating = false;
      widget.onStepEnd();
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onStep != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: '${widget.label}, ${widget.semanticValue}',
      onTap: enabled ? widget.onStep : null,
      excludeSemantics: true,
      child: Tooltip(
        message: widget.label,
        excludeFromSemantics: true,
        child: SizedBox(
          width: kMinTouchTarget,
          height: kMinTouchTarget,
          child: Listener(
            onPointerDown: _pointerDown,
            onPointerUp: _pointerUp,
            onPointerCancel: _pointerCancel,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: enabled
                    ? () {
                        if (_suppressTap) {
                          _suppressTap = false;
                          return;
                        }
                        widget.onStep!();
                        widget.onStepEnd();
                      }
                    : null,
                child: Icon(
                  widget.icon,
                  size: 20,
                  color: enabled
                      ? widget.color
                      : widget.color.withValues(alpha: 0.38),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SegmentedPill<T> extends StatelessWidget {
  const _SegmentedPill({
    required this.theme,
    required this.scheme,
    required this.width,
    required this.selected,
    required this.segments,
    required this.onChanged,
  });

  final ReaderTheme theme;
  final ColorScheme scheme;
  final double width;
  final T selected;
  final List<({T value, String label})> segments;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: kMinTouchTarget,
      child: Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        shape: StadiumBorder(
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            for (var i = 0; i < segments.length; i++) ...[
              if (i > 0)
                Container(
                  width: 1,
                  height: 24,
                  color: scheme.outlineVariant.withValues(alpha: 0.6),
                ),
              Expanded(
                child: Semantics(
                  button: true,
                  selected: selected == segments[i].value,
                  label: segments[i].label,
                  onTap: () => onChanged(segments[i].value),
                  excludeSemantics: true,
                  child: Material(
                    color: selected == segments[i].value
                        ? scheme.secondaryContainer
                        : Colors.transparent,
                    child: InkWell(
                      onTap: () => onChanged(segments[i].value),
                      child: Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (selected == segments[i].value) ...[
                              Icon(
                                Icons.check,
                                size: 16,
                                color: scheme.onSecondaryContainer,
                              ),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: Text(
                                segments[i].label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: selected == segments[i].value
                                      ? scheme.onSecondaryContainer
                                      : theme.text,
                                  fontSize: BurrowType.labelLarge,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.theme,
    required this.scheme,
    required this.onChanged,
    this.description,
  });

  final IconData icon;
  final String label;
  final String? description;
  final bool value;
  final ReaderTheme theme;
  final ColorScheme scheme;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    void toggle() => onChanged(!value);
    return Semantics(
      container: true,
      toggled: value,
      label: label,
      hint: description,
      onTap: toggle,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: toggle,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Row(
              children: [
                Icon(icon, color: theme.muted, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: BurrowType.bodyMedium,
                          color: theme.text,
                        ),
                      ),
                      if (description != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          description!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.muted,
                            fontSize: BurrowType.bodySmall,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ExcludeSemantics(
                  child: Switch(
                    value: value,
                    activeThumbColor: scheme.primary,
                    onChanged: onChanged,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FontPickerSheet extends StatelessWidget {
  const _FontPickerSheet({
    required this.theme,
    required this.scheme,
    required this.selected,
    required this.onSelected,
  });

  final ReaderTheme theme;
  final ColorScheme scheme;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    return _SheetSurface(
      theme: theme,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
              child: Text(
                'Font',
                style: TextStyle(
                  color: theme.text,
                  fontSize: BurrowType.titleLarge,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            for (final font in kReaderFonts)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _FontOption(
                  font: font,
                  theme: theme,
                  scheme: scheme,
                  selected: selected == font.family,
                  onTap: () => onSelected(font.family),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FontOption extends StatelessWidget {
  const _FontOption({
    required this.font,
    required this.theme,
    required this.scheme,
    required this.selected,
    required this.onTap,
  });

  final ReaderFont font;
  final ReaderTheme theme;
  final ColorScheme scheme;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: '${font.label}, ${_fontDescription(font)}',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          font.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: selected
                                ? scheme.onSecondaryContainer
                                : theme.text,
                            fontSize: BurrowType.titleSmall,
                            fontFamily: font.family,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _fontDescription(font),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: selected
                                ? scheme.onSecondaryContainer.withValues(
                                    alpha: 0.75,
                                  )
                                : theme.muted,
                            fontSize: BurrowType.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (selected)
                    Icon(
                      Icons.check,
                      size: 20,
                      color: scheme.onSecondaryContainer,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _fontDescription(ReaderFont font) {
  if (font.family == null) return "Use the book's font";
  return switch (font.family) {
    'Fraunces' => 'Expressive reading serif',
    'Literata' => 'Google reading serif',
    'Bitter' => 'Slab serif',
    'PT Serif' => 'Classic serif',
    'Georgia' => 'System serif',
    'Atkinson Hyperlegible' => 'Accessibility first',
    'Source Sans 3' => 'Sans serif',
    'Public Sans' => 'Sans serif',
    _ => 'Reader typeface',
  };
}

/// Paints the brightness track as two rounded segments with a real gap around
/// the vertical pill handle, matching the reader's page scrubber.
class _BrightnessTrackShape extends SliderTrackShape with BaseSliderTrackShape {
  const _BrightnessTrackShape();

  static const double _handleWidth = 6;
  static const double _handleGap = 6;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 0,
  }) {
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final activeColor = sliderTheme.activeTrackColor ?? Colors.transparent;
    final inactiveColor = sliderTheme.inactiveTrackColor ?? Colors.transparent;
    final radius = Radius.circular(rect.height / 2);
    final activeEnd = (thumbCenter.dx - _handleWidth / 2 - _handleGap).clamp(
      rect.left,
      rect.right,
    );
    final inactiveStart = (thumbCenter.dx + _handleWidth / 2 + _handleGap)
        .clamp(rect.left, rect.right);
    if (activeEnd > rect.left) {
      context.canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(rect.left, rect.top, activeEnd, rect.bottom),
          topLeft: radius,
          bottomLeft: radius,
          topRight: const Radius.circular(2),
          bottomRight: const Radius.circular(2),
        ),
        Paint()..color = activeColor,
      );
    }
    if (inactiveStart < rect.right) {
      context.canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(inactiveStart, rect.top, rect.right, rect.bottom),
          topLeft: const Radius.circular(2),
          bottomLeft: const Radius.circular(2),
          topRight: radius,
          bottomRight: radius,
        ),
        Paint()..color = inactiveColor,
      );
    }
  }
}

/// The 6 by 28 vertical pill that acts as the brightness thumb.
class _PillThumbShape extends SliderComponentShape {
  const _PillThumbShape();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(6, 28);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final rect = Rect.fromCenter(center: center, width: 6, height: 28);
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(3)),
      Paint()..color = sliderTheme.thumbColor ?? Colors.transparent,
    );
  }
}
