import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/services/read_aloud_platform.dart';
import 'package:flutter/material.dart';

/// Squircle media card shown at the top of the reader while read aloud is
/// playing or paused.
///
/// The first row holds playback controls. The second row holds speed, pitch,
/// voice and sleep timer dropdowns so the card stays compact.
class ReadAloudCard extends StatelessWidget {
  const ReadAloudCard({
    super.key,
    required this.theme,
    required this.playing,
    required this.rate,
    required this.pitch,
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
      BoxConstraints.tightFor(width: 36, height: 40);

  @override
  Widget build(BuildContext context) {
    final iconColor = theme.text;
    return Center(
      child: Container(
        key: const Key('read-aloud-card-surface'),
        width: MediaQuery.sizeOf(context).width - 16,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        decoration: BoxDecoration(
          color: theme.chrome,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              key: const Key('read-aloud-playback-row'),
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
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
                IconButton(
                  constraints: _buttonConstraints,
                  padding: EdgeInsets.zero,
                  tooltip: 'Now reading',
                  icon: Icon(Icons.queue_music, color: iconColor),
                  onPressed: onNowReading,
                ),
              ],
            ),
            Row(
              key: const Key('read-aloud-settings-row'),
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _menu<double>(
                  tooltip: 'Speed ${rate.toStringAsFixed(1)}×',
                  icon: Icons.speed,
                  iconColor: iconColor,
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
                _menu<double>(
                  tooltip: 'Pitch ${pitch.toStringAsFixed(1)}×',
                  icon: Icons.tune,
                  iconColor: iconColor,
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
                _menu<String?>(
                  tooltip: 'Voice',
                  icon: Icons.record_voice_over,
                  iconColor: iconColor,
                  items: [
                    PopupMenuItem<String?>(
                      value: null,
                      child: Text(
                        'System default',
                        style: TextStyle(color: theme.text),
                      ),
                    ),
                    ...voices.map(
                      (v) => PopupMenuItem<String?>(
                        value: v.name,
                        child: Text(
                          v.label,
                          style: TextStyle(color: theme.text),
                        ),
                      ),
                    ),
                  ],
                  onSelected: onVoiceChanged,
                ),
                _menu<Duration?>(
                  tooltip: 'Sleep timer',
                  icon: Icons.timer_outlined,
                  iconColor: iconColor,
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
                  // A negative duration is the "stop at chapter end" sentinel.
                  onSelected: onSleepTimerChanged,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _menu<T>({
    required String tooltip,
    required IconData icon,
    required Color iconColor,
    required List<PopupMenuEntry<T>> items,
    required ValueChanged<T> onSelected,
  }) {
    return PopupMenuButton<T>(
      tooltip: tooltip,
      color: theme.chrome,
      onSelected: onSelected,
      itemBuilder: (context) => items,
      child: SizedBox(
        width: 36,
        height: 40,
        child: Center(child: Icon(icon, color: iconColor)),
      ),
    );
  }
}
