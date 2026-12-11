import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/neural_voice.dart';
import '../models/reader_settings.dart';
import '../services/read_aloud_platform.dart';
import '../theme/burrow_tokens.dart';
import '../theme/motion.dart';
import '../utils/read_aloud_voices.dart';
import 'scallop_badge.dart';

/// Opens a centred sort-style popup.
///
/// Engine and voice are exclusive choices shown as radio cards. Choosing a
/// voice applies it and closes the popup; changing engine keeps the popup open
/// so a voice from that engine can be picked next.
Future<void> showReadAloudPopup({
  required BuildContext context,
  required ReaderSettings settings,
  required List<ReadAloudVoice> voices,
  required Future<void> Function(ReadAloudEngineKind) onEngineChanged,
  required Future<void> Function(String?) onVoiceChanged,
  required ValueChanged<double> onPitchChanged,
  VoidCallback? onPitchChangeEnd,
  required Future<List<ReadAloudVoice>> Function(String id) onDownloadVoice,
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
      onEngineChanged: onEngineChanged,
      onVoiceChanged: onVoiceChanged,
      onPitchChanged: onPitchChanged,
      onPitchChangeEnd: onPitchChangeEnd,
      onDownloadVoice: onDownloadVoice,
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) => child,
  );
}

class _PopupPage extends StatelessWidget {
  const _PopupPage({
    required this.settings,
    required this.voices,
    required this.onEngineChanged,
    required this.onVoiceChanged,
    required this.onPitchChanged,
    required this.onPitchChangeEnd,
    required this.onDownloadVoice,
  });

  final ReaderSettings settings;
  final List<ReadAloudVoice> voices;
  final Future<void> Function(ReadAloudEngineKind) onEngineChanged;
  final Future<void> Function(String?) onVoiceChanged;
  final ValueChanged<double> onPitchChanged;
  final VoidCallback? onPitchChangeEnd;
  final Future<List<ReadAloudVoice>> Function(String id) onDownloadVoice;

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
                        onEngineChanged: onEngineChanged,
                        onVoiceChanged: onVoiceChanged,
                        onPitchChanged: onPitchChanged,
                        onPitchChangeEnd: onPitchChangeEnd,
                        onDownloadVoice: onDownloadVoice,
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
    required this.onEngineChanged,
    required this.onVoiceChanged,
    required this.onPitchChanged,
    required this.onPitchChangeEnd,
    required this.onDownloadVoice,
  });

  final ReaderSettings settings;
  final List<ReadAloudVoice> voices;
  final Future<void> Function(ReadAloudEngineKind) onEngineChanged;
  final Future<void> Function(String?) onVoiceChanged;
  final ValueChanged<double> onPitchChanged;
  final VoidCallback? onPitchChangeEnd;
  final Future<List<ReadAloudVoice>> Function(String id) onDownloadVoice;

  @override
  State<_PopupBody> createState() => _PopupBodyState();
}

class _PopupBodyState extends State<_PopupBody> {
  static const maxSystemVoices = 6;

  late ReadAloudEngineKind _engine = widget.settings.readAloudEngine;
  late String? _voice = widget.settings.readAloudVoice;
  late List<ReadAloudVoice> _voices = widget.voices;
  late double _pitch = widget.settings.readAloudPitch;

  Future<void> _changeEngine(ReadAloudEngineKind? kind) async {
    if (kind == null || kind == _engine) return;
    await widget.onEngineChanged(kind);
    if (!mounted) return;
    setState(() {
      _engine = widget.settings.readAloudEngine;
      _voice = widget.settings.readAloudVoice;
    });
  }

  Future<void> _changeVoice(String? name) async {
    if (name == null) return;
    await widget.onVoiceChanged(name);
    if (!mounted) return;
    setState(() => _voice = widget.settings.readAloudVoice);
    if (context.mounted) Navigator.of(context).pop();
  }

  Future<void> _download(String id) async {
    final updated = await widget.onDownloadVoice(id);
    if (!mounted) return;
    setState(() => _voices = updated);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final matching = _voices.where((voice) => voice.engine == _engine);
    final voices = _engine == ReadAloudEngineKind.system
        ? selectCommonVoices(matching.toList(), limit: maxSystemVoices)
        : matching.toList();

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
              _EngineCard(
                engine: _engine,
                onTap: () => _changeEngine(
                  _engine == ReadAloudEngineKind.system
                      ? ReadAloudEngineKind.neural
                      : ReadAloudEngineKind.system,
                ),
              ),
              RadioGroup<String>(
                groupValue: _voice,
                onChanged: _changeVoice,
                child: Column(
                  spacing: 5,
                  children: [
                    for (final voice in voices) ...[
                      _VoiceRow(
                        voice: voice,
                        selected: _voice == voice.name,
                        onTap: () => _changeVoice(voice.name),
                        onDownload:
                            voice.engine == ReadAloudEngineKind.neural &&
                                !voice.downloaded
                            ? () => _download(voice.name)
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
              if (_engine == ReadAloudEngineKind.system)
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

class _EngineCard extends StatelessWidget {
  const _EngineCard({required this.engine, required this.onTap});

  final ReadAloudEngineKind engine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = scheme.onSecondaryContainer;
    final label = switch (engine) {
      ReadAloudEngineKind.system => 'System',
      ReadAloudEngineKind.neural => 'Neural',
    };

    return Semantics(
      button: true,
      toggled: engine == ReadAloudEngineKind.neural,
      label: 'Engine, $label',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Ink(
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(22),
            ),
            child: SizedBox(
              height: 64,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    AnimatedScallopBadge(
                      key: const Key('read-aloud-badge'),
                      color: scheme.secondary.withValues(alpha: 0.30),
                      active: engine == ReadAloudEngineKind.neural,
                      child: Icon(
                        engine == ReadAloudEngineKind.system
                            ? Icons.equalizer_rounded
                            : Icons.graphic_eq_rounded,
                        size: 20,
                        color: foreground,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Engine',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: foreground.withValues(alpha: 0.70),
                                  fontWeight: FontWeight.w400,
                                ),
                          ),
                          Text(
                            label,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: foreground,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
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
    this.showSelection = true,
    required this.onTap,
  });

  final T value;
  final String label;
  final IconData icon;
  final bool selected;

  /// Undownloaded voices are not yet selectable, so they show no radio.
  final bool showSelection;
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
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: Burrow.r(Burrow.shapeSm),
          child: AnimatedContainer(
            duration: motionDuration(
              context,
              const Duration(milliseconds: 150),
            ),
            curve: MotionTokens.effectsCurve,
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: selected
                  ? scheme.secondaryContainer
                  : scheme.surfaceContainerLowest,
              borderRadius: Burrow.r(Burrow.shapeSm),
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
                    child: showSelection
                        ? FittedBox(
                            fit: BoxFit.contain,
                            child: RadioTheme(
                              data: RadioThemeData(
                                fillColor: WidgetStateProperty.resolveWith((
                                  states,
                                ) {
                                  if (states.contains(WidgetState.selected)) {
                                    return scheme.onSecondaryContainer;
                                  }
                                  return scheme.onSurfaceVariant;
                                }),
                              ),
                              child: Radio<T>(
                                value: value,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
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

class _VoiceRow extends StatelessWidget {
  const _VoiceRow({
    required this.voice,
    required this.selected,
    required this.onTap,
    required this.onDownload,
  });

  final ReadAloudVoice voice;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _OptionCard<String>(
            key: Key('read-aloud-voice-${voice.name}'),
            value: voice.name,
            label: voice.label,
            icon: voice.engine == ReadAloudEngineKind.neural
                ? Icons.graphic_eq_outlined
                : Icons.volume_up_outlined,
            selected: selected && onDownload == null,
            showSelection: onDownload == null,
            onTap: onTap,
          ),
        ),
        if (onDownload != null)
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: onDownload,
            child: const Text('Download'),
          ),
      ],
    );
  }
}
