import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/reader_settings.dart';
import '../services/read_aloud_platform.dart';
import '../theme/burrow_tokens.dart';
import '../theme/motion.dart';
import '../utils/read_aloud_voices.dart';
import 'press_morph.dart';

/// Opens a centred sort-style popup.
///
/// Voices are exclusive choices shown as radio cards. Choosing a voice applies
/// it and closes the popup.
Future<void> showReadAloudPopup({
  required BuildContext context,
  required ReaderSettings settings,
  required List<ReadAloudVoice> voices,
  required Future<void> Function(String?) onVoiceChanged,
  required ValueChanged<double> onPitchChanged,
  VoidCallback? onPitchChangeEnd,
}) async {
  final reduceMotion = shouldReduceMotion(context);

  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss read-aloud menu',
    barrierColor: Colors.transparent,
    transitionDuration: reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 200),
    pageBuilder: (context, animation, secondaryAnimation) => _PopupPage(
      settings: settings,
      voices: voices,
      onVoiceChanged: onVoiceChanged,
      onPitchChanged: onPitchChanged,
      onPitchChangeEnd: onPitchChangeEnd,
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) => child,
  );
}

class _PopupPage extends StatelessWidget {
  const _PopupPage({
    required this.settings,
    required this.voices,
    required this.onVoiceChanged,
    required this.onPitchChanged,
    required this.onPitchChangeEnd,
  });

  final ReaderSettings settings;
  final List<ReadAloudVoice> voices;
  final Future<void> Function(String?) onVoiceChanged;
  final ValueChanged<double> onPitchChanged;
  final VoidCallback? onPitchChangeEnd;

  static const double _maxWidth = 480;
  static const double _margin = 40;

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    final animation = route?.animation ?? const AlwaysStoppedAnimation(1.0);
    final size = MediaQuery.sizeOf(context);
    final maxHeight = math.max(220.0, size.height - _margin * 2);

    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(animation.value);
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: _margin),
            child: Opacity(
              opacity: t,
              child: Transform.scale(
                scale: 0.92 + 0.08 * t,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: _maxWidth,
                    maxHeight: maxHeight,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: SingleChildScrollView(
                      child: _PopupBody(
                        settings: settings,
                        voices: voices,
                        onVoiceChanged: onVoiceChanged,
                        onPitchChanged: onPitchChanged,
                        onPitchChangeEnd: onPitchChangeEnd,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PopupBody extends StatefulWidget {
  const _PopupBody({
    required this.settings,
    required this.voices,
    required this.onVoiceChanged,
    required this.onPitchChanged,
    required this.onPitchChangeEnd,
  });

  final ReaderSettings settings;
  final List<ReadAloudVoice> voices;
  final Future<void> Function(String?) onVoiceChanged;
  final ValueChanged<double> onPitchChanged;
  final VoidCallback? onPitchChangeEnd;

  @override
  State<_PopupBody> createState() => _PopupBodyState();
}

class _PopupBodyState extends State<_PopupBody> {
  static const maxSystemVoices = 6;

  late String? _voice = widget.settings.readAloudVoice;
  late double _pitch = widget.settings.readAloudPitch;

  Future<void> _changeVoice(String? name) async {
    if (name == null) return;
    await widget.onVoiceChanged(name);
    if (!mounted) return;
    setState(() => _voice = widget.settings.readAloudVoice);
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final voices = selectCommonVoices(
      widget.voices.toList(),
      limit: maxSystemVoices,
    );

    return Semantics(
      label: 'Read aloud options',
      child: Material(
        key: const Key('read-aloud-popup'),
        color: scheme.surfaceContainer,
        elevation: 3,
        shadowColor: scheme.shadow,
        borderRadius: Burrow.r(Burrow.shapeLg),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 5,
            children: [
              RadioGroup<String>(
                groupValue: _voice,
                onChanged: _changeVoice,
                child: Column(
                  spacing: 5,
                  children: [
                    for (final voice in voices)
                      _VoiceRow(
                        voice: voice,
                        selected: _voice == voice.name,
                        onTap: () => _changeVoice(voice.name),
                      ),
                  ],
                ),
              ),
              _PitchCard(
                pitch: _pitch,
                onChanged: (value) {
                  setState(() => _pitch = value);
                  widget.onPitchChanged(value);
                },
                onChangeEnd: widget.onPitchChangeEnd,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PitchCard extends StatelessWidget {
  const _PitchCard({
    required this.pitch,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final double pitch;
  final ValueChanged<double> onChanged;
  final VoidCallback? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLowest,
      borderRadius: Burrow.r(Burrow.shapeSm),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.tune, size: 18, color: scheme.onSurfaceVariant),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'Pitch',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                Text(
                  '${pitch.toStringAsFixed(1)}×',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
            Slider(
              value: pitch.clamp(0.5, 2.0),
              min: 0.5,
              max: 2.0,
              divisions: 6,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd == null ? null : (_) => onChangeEnd!(),
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionCard<T> extends StatelessWidget {
  const _OptionCard({
    super.key,
    required this.value,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final T value;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = selected
        ? scheme.onSecondaryContainer
        : scheme.onSurface;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: PressMorphSurface(
        onTap: onTap,
        active: selected,
        restShape: RoundedRectangleBorder(
          borderRadius: Burrow.r(Burrow.shapeSm),
        ),
        builder: (context, shape, pressed) => AnimatedContainer(
          duration: motionDuration(context, const Duration(milliseconds: 150)),
          curve: MotionTokens.effectsCurve,
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected
                ? scheme.secondaryContainer
                : scheme.surfaceContainerLowest,
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: selected
                    ? scheme.onSecondaryContainer
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              IgnorePointer(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: RadioTheme(
                      data: RadioThemeData(
                        fillColor: WidgetStateProperty.resolveWith((states) {
                          if (states.contains(WidgetState.selected)) {
                            return scheme.onSecondaryContainer;
                          }
                          return scheme.onSurfaceVariant;
                        }),
                      ),
                      child: Radio<T>(
                        value: value,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VoiceRow extends StatelessWidget {
  const _VoiceRow({
    required this.voice,
    required this.selected,
    required this.onTap,
  });

  final ReadAloudVoice voice;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _OptionCard<String>(
      key: Key('read-aloud-voice-${voice.name}'),
      value: voice.name,
      label: voice.label,
      icon: Icons.volume_up_outlined,
      selected: selected,
      onTap: onTap,
    );
  }
}
