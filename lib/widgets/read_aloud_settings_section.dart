import 'package:burrow/models/neural_voice.dart';
import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/services/read_aloud_platform.dart';
import 'package:flutter/material.dart';

/// Read-aloud engine, voice and pitch controls.
///
/// Neural voices cannot change pitch, so the pitch row is hidden when the
/// neural engine is selected.
class ReadAloudSettingsSection extends StatelessWidget {
  const ReadAloudSettingsSection({
    super.key,
    required this.settings,
    required this.voices,
    required this.onEngineChanged,
    required this.onVoiceChanged,
    required this.onPitchChanged,
    required this.onDownloadVoice,
    this.onPitchChangeEnd,
  });

  final ReaderSettings settings;
  final List<ReadAloudVoice> voices;
  final ValueChanged<ReadAloudEngineKind> onEngineChanged;
  final ValueChanged<String> onVoiceChanged;
  final ValueChanged<double> onPitchChanged;
  final Future<bool> Function(String id) onDownloadVoice;
  final VoidCallback? onPitchChangeEnd;

  @override
  Widget build(BuildContext context) {
    final neural = settings.readAloudEngine == ReadAloudEngineKind.neural;
    final onPitchEnd = onPitchChangeEnd;
    final neuralVoices = voices
        .where((voice) => voice.engine == ReadAloudEngineKind.neural)
        .toList();
    final systemVoices = voices
        .where((voice) => voice.engine == ReadAloudEngineKind.system)
        .toList();

    return Material(
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownMenu<ReadAloudEngineKind>(
            initialSelection: settings.readAloudEngine,
            expandedInsets: EdgeInsets.zero,
            onSelected: (kind) {
              if (kind != null) onEngineChanged(kind);
            },
            dropdownMenuEntries: const [
              DropdownMenuEntry(
                value: ReadAloudEngineKind.system,
                label: 'System',
              ),
              DropdownMenuEntry(
                value: ReadAloudEngineKind.neural,
                label: 'Neural',
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (neuralVoices.isNotEmpty) ...[
            const Text('Neural', style: TextStyle(fontWeight: FontWeight.w600)),
            ...neuralVoices.map(_voiceTile),
          ],
          if (systemVoices.isNotEmpty) ...[
            const Text('System', style: TextStyle(fontWeight: FontWeight.w600)),
            ...systemVoices.map(_voiceTile),
          ],
          if (!neural) ...[
            const SizedBox(height: 8),
            const Text('Pitch'),
            Text('${settings.readAloudPitch.toStringAsFixed(1)}×'),
            Slider(
              value: settings.readAloudPitch.clamp(0.5, 2.0),
              min: 0.5,
              max: 2.0,
              divisions: 6,
              onChanged: onPitchChanged,
              onChangeEnd: onPitchEnd == null ? null : (_) => onPitchEnd(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _voiceTile(ReadAloudVoice voice) {
    return ListTile(
      dense: true,
      selected: settings.readAloudVoice == voice.name,
      title: Text(voice.label),
      trailing: voice.engine == ReadAloudEngineKind.neural && !voice.downloaded
          ? TextButton(
              onPressed: () => onDownloadVoice(voice.name),
              child: const Text('Download'),
            )
          : null,
      onTap: () => onVoiceChanged(voice.name),
    );
  }
}
