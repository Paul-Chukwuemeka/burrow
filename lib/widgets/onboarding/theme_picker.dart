import 'package:flutter/material.dart';

import '../../models/reader_settings.dart';
import '../../services/library_service.dart';
import '../../theme/burrow_tokens.dart';
import '../../theme/motion.dart';

class ThemePicker extends StatelessWidget {
  const ThemePicker({
    super.key,
    required this.library,
    required this.onChanged,
  });

  final LibraryService library;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _ThemeCard(
            library: library,
            mode: AppThemeMode.light,
            onChanged: onChanged,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _ThemeCard(
            library: library,
            mode: AppThemeMode.dark,
            onChanged: onChanged,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _ThemeCard(
            library: library,
            mode: AppThemeMode.oled,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _ThemeCard extends StatefulWidget {
  const _ThemeCard({
    required this.library,
    required this.mode,
    required this.onChanged,
  });

  final LibraryService library;
  final AppThemeMode mode;
  final VoidCallback onChanged;

  @override
  State<_ThemeCard> createState() => _ThemeCardState();
}

class _ThemeCardState extends State<_ThemeCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.library.settings.appThemeMode == widget.mode;
    final id = widget.mode.name;
    final preview = switch (widget.mode) {
      AppThemeMode.light => const Color(0xFFFAFAF7),
      AppThemeMode.dark => const Color(0xFF121212),
      AppThemeMode.oled => Colors.black,
    };
    final label = switch (widget.mode) {
      AppThemeMode.light => 'Light',
      AppThemeMode.dark => 'Dark',
      AppThemeMode.oled => 'OLED',
    };
    final sublabel = switch (widget.mode) {
      AppThemeMode.light => 'warm paper',
      AppThemeMode.dark => 'soft dark',
      AppThemeMode.oled => 'true black',
    };
    final onPreview = widget.mode == AppThemeMode.light
        ? const Color(0xFF1A1A1A)
        : const Color(0xFFE6E6E1);

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: Burrow.r(Burrow.shapeMd),
          splashFactory: NoSplash.splashFactory,
          onHighlightChanged: (value) => setState(() => _pressed = value),
          onTap: () {
            widget.library.settings.appThemeMode = widget.mode;
            widget.library.saveSettings();
            widget.onChanged();
          },
          child: AnimatedScale(
            scale: _pressed ? 0.97 : (selected ? 1.04 : 1),
            duration: motionDuration(context, const Duration(milliseconds: 180)),
            curve: Curves.easeOut,
            child: AnimatedContainer(
              key: Key('theme-card-$id'),
              duration: motionDuration(
                context,
                const Duration(milliseconds: 220),
              ),
              curve: Easing.emphasizedDecelerate,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: selected
                    ? Burrow.onboardingCardSelected
                    : Burrow.onboardingCard,
                borderRadius: Burrow.r(Burrow.shapeMd),
                border: Border.all(
                  color: selected
                      ? Burrow.brandGreen
                      : Burrow.onboardingCardBorder,
                  width: selected ? 2 : 1,
                ),
              ),
              child: Column(
                children: [
                  Container(
                    key: Key('theme-preview-$id'),
                    height: 92,
                    width: double.infinity,
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: preview,
                      borderRadius: Burrow.r(12),
                      border: Border.all(
                        color: onPreview.withValues(alpha: 0.18),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Aa',
                          style: TextStyle(
                            fontFamily: 'Fraunces',
                            fontSize: 20,
                            height: 1,
                            color: onPreview,
                          ),
                        ),
                        const SizedBox(height: 7),
                        _PreviewLine(
                          color: onPreview.withValues(alpha: 0.4),
                          widthFactor: 0.78,
                        ),
                        const SizedBox(height: 4),
                        _PreviewLine(
                          color: onPreview.withValues(alpha: 0.26),
                          widthFactor: 0.52,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: selected
                          ? Burrow.brandGreen
                          : Burrow.onboardingInk,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    sublabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Burrow.onboardingInkMuted,
                      height: 1.2,
                    ),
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

class _PreviewLine extends StatelessWidget {
  const _PreviewLine({required this.color, required this.widthFactor});

  final Color color;
  final double widthFactor;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: widthFactor,
      child: Container(
        height: 3,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
