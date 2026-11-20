import 'package:burrow/models/neural_voice.dart';
import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/services/read_aloud_platform.dart';
import 'package:burrow/widgets/read_aloud_settings_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('neural voices appear in the picker and pitch is hidden', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ReadAloudSettingsSection(
          settings: ReaderSettings(
            readAloudEngine: ReadAloudEngineKind.neural,
          ),
          voices: const [
            ReadAloudVoice(
              name: 'neural:af_heart',
              label: 'Heart (US)',
              engine: ReadAloudEngineKind.neural,
            ),
          ],
          onEngineChanged: (_) {},
          onVoiceChanged: (_) {},
          onPitchChanged: (_) {},
          onDownloadVoice: (_) async => true,
        ),
      ),
    );

    expect(find.text('Heart (US)'), findsOneWidget);
    expect(find.text('Pitch'), findsNothing);
    expect(find.text('System'), findsNothing);
  });

  testWidgets('system voices show pitch', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ReadAloudSettingsSection(
          settings: ReaderSettings(),
          voices: const [
            ReadAloudVoice(name: 'en-US-voice', label: 'Device voice'),
          ],
          onEngineChanged: (_) {},
          onVoiceChanged: (_) {},
          onPitchChanged: (_) {},
          onDownloadVoice: (_) async => true,
        ),
      ),
    );

    expect(find.text('Device voice'), findsOneWidget);
    expect(find.text('Pitch'), findsOneWidget);
  });
}
