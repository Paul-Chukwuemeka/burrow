import 'package:burrow/models/neural_voice.dart';
import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/services/read_aloud_platform.dart';
import 'package:flutter/material.dart';

import '../theme/touch_target.dart';

/// Short pill shown at the bottom left of the reader while read aloud is
/// playing or paused. The options menu opens above the pill and holds every
/// action that does not fit on the pill.
class ReadAloudCard extends StatelessWidget {
  const ReadAloudCard({
    super.key,
    required this.theme,
    required this.playing,
    required this.rate,
    required this.pitch,
    this.showPitch = true,
    this.voice,
    this.voices = const [],
    required this.onTogglePlay,
    required this.onPrevious,
    required this.onNext,
    required this.onDismiss,
    required this.onNowReading,
    required this.onRateChanged,
    required this.onPitchChanged,
    required this.onVoiceChanged,
    required this.onSleepTimerChanged,
  });

  final ReaderTheme theme;
  final bool playing;
  final double rate;
  final double pitch;
  final bool showPitch;
  final String? voice;
  final List<ReadAloudVoice> voices;

  final VoidCallback onTogglePlay;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onDismiss;
  final VoidCallback onNowReading;
  final ValueChanged<double> onRateChanged;
  final ValueChanged<double> onPitchChanged;
  final ValueChanged<String?> onVoiceChanged;
  final ValueChanged<Duration?> onSleepTimerChanged;

  static const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  static const _buttonConstraints =
      BoxConstraints(minWidth: kMinTouchTarget, minHeight: kMinTouchTarget);
  static final _pillKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final iconColor = theme.text;
    return RepaintBoundary(
      key: _pillKey,
      child: Container(
        key: const Key('read-aloud-card-surface'),
        margin: const EdgeInsets.only(left: 8),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        decoration: BoxDecoration(
          color: readerColorScheme(theme).surfaceContainerLow,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              constraints: _buttonConstraints,
              padding: EdgeInsets.zero,
              tooltip: 'Dismiss player',
              icon: Icon(Icons.close, color: iconColor, size: 20),
              onPressed: onDismiss,
            ),
            IconButton(
              constraints: _buttonConstraints,
              padding: EdgeInsets.zero,
              tooltip: 'Previous sentence',
              icon: Icon(Icons.skip_previous, color: iconColor),
              onPressed: playing ? onPrevious : null,
            ),
            IconButton(
              constraints: _buttonConstraints,
              padding: EdgeInsets.zero,
              tooltip: playing ? 'Pause' : 'Play',
              icon: Icon(
                playing ? Icons.pause : Icons.play_arrow,
                color: theme.accent,
              ),
              onPressed: onTogglePlay,
            ),
            IconButton(
              constraints: _buttonConstraints,
              padding: EdgeInsets.zero,
              tooltip: 'Next sentence',
              icon: Icon(Icons.skip_next, color: iconColor),
              onPressed: playing ? onNext : null,
            ),
            withMinTouchTarget(
              PopupMenuButton<void>(
                tooltip: 'Read aloud options',
                elevation: 0,
                color: readerColorScheme(theme).surfaceContainerLow,
                icon: Icon(Icons.expand_more, color: iconColor),
                position: PopupMenuPosition.over,
                offset: const Offset(0, -264),
                itemBuilder: (_) => [
                  _action(
                    label: 'Now reading',
                    onTap: onNowReading,
                    theme: theme,
                  ),
                  _submenu<double>(
                    label: 'Speed ${rate.toStringAsFixed(1)}×',
                    theme: theme,
                    items: [
                      for (final value in _speeds)
                        PopupMenuItem<double>(
                          value: value,
                          child: Text(
                            '${value.toStringAsFixed(1)}×',
                            style: TextStyle(color: theme.text),
                          ),
                        ),
                    ],
                    onSelected: onRateChanged,
                  ),
                  if (showPitch)
                    _submenu<double>(
                      label: 'Pitch ${pitch.toStringAsFixed(1)}×',
                      theme: theme,
                      items: [
                        for (final value in _speeds)
                          PopupMenuItem<double>(
                            value: value,
                            child: Text(
                              '${value.toStringAsFixed(1)}×',
                              style: TextStyle(color: theme.text),
                            ),
                          ),
                      ],
                      onSelected: onPitchChanged,
                    ),
                  _submenu<String?>(
                    label: 'Voice',
                    theme: theme,
                    items: [
                      PopupMenuItem<String?>(
                        value: null,
                        child: Text(
                          'System default',
                          style: TextStyle(color: theme.text),
                        ),
                      ),
                      if (voices.any((v) => v.engine == ReadAloudEngineKind.neural)) ...[
                        PopupMenuItem<String?>(
                          enabled: false,
                          child: Text(
                            'Neural',
                            style: TextStyle(color: theme.muted),
                          ),
                        ),
                        ...voices
                            .where((v) => v.engine == ReadAloudEngineKind.neural)
                            .map(_voiceItem),
                      ],
                      if (voices.any((v) => v.engine == ReadAloudEngineKind.system)) ...[
                        PopupMenuItem<String?>(
                          enabled: false,
                          child: Text(
                            'System',
                            style: TextStyle(color: theme.muted),
                          ),
                        ),
                        ...voices
                            .where((v) => v.engine == ReadAloudEngineKind.system)
                            .map(_voiceItem),
                      ],
                    ],
                    onSelected: onVoiceChanged,
                  ),
                  _submenu<Duration?>(
                    label: 'Sleep timer',
                    theme: theme,
                    items: const [
                      PopupMenuItem<Duration?>(
                        value: null,
                        child: Text('Cancel sleep timer'),
                      ),
                      PopupMenuItem<Duration?>(
                        value: Duration(minutes: 5),
                        child: Text('Stop in 5 minutes'),
                      ),
                      PopupMenuItem<Duration?>(
                        value: Duration(minutes: 10),
                        child: Text('Stop in 10 minutes'),
                      ),
                      PopupMenuItem<Duration?>(
                        value: Duration(minutes: 15),
                        child: Text('Stop in 15 minutes'),
                      ),
                      PopupMenuItem<Duration?>(
                        value: Duration(minutes: 30),
                        child: Text('Stop in 30 minutes'),
                      ),
                      PopupMenuItem<Duration?>(
                        value: Duration(days: -1),
                        child: Text('Stop at chapter end'),
                      ),
                    ],
                    // Negative duration is the "stop at chapter end" sentinel.
                    onSelected: onSleepTimerChanged,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  PopupMenuItem<String?> _voiceItem(ReadAloudVoice voice) => PopupMenuItem<String?>(
    value: voice.name,
    child: Text(voice.label, style: TextStyle(color: theme.text)),
  );

  PopupMenuItem<void> _action({
    required String label,
    required VoidCallback? onTap,
    required ReaderTheme theme,
  }) {
    return PopupMenuItem<void>(
      enabled: onTap != null,
      onTap: onTap,
      child: Text(label, style: TextStyle(color: theme.text)),
    );
  }

  PopupMenuItem<void> _submenu<T>({
    required String label,
    required ReaderTheme theme,
    required List<PopupMenuEntry<T>> items,
    required ValueChanged<T> onSelected,
  }) {
    return PopupMenuItem<void>(
      child: PopupMenuButton<T>(
        padding: EdgeInsets.zero,
        elevation: 0,
        color: readerColorScheme(theme).surfaceContainerLow,
        onSelected: onSelected,
        itemBuilder: (context) => items,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: TextStyle(color: theme.text)),
            Icon(Icons.arrow_right, color: theme.text),
          ],
        ),
      ),
    );
  }
}
