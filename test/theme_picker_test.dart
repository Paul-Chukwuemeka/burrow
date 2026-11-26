import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/theme/burrow_theme.dart';
import 'package:burrow/theme/burrow_tokens.dart';
import 'package:burrow/widgets/onboarding/theme_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('cards expose distinct previews and sublabels', (tester) async {
    final library = LibraryService()..debugAddAll(const []);
    await tester.pumpWidget(
      MaterialApp(
        theme: burrowTheme(ColorScheme.fromSeed(seedColor: Burrow.brandGreen)),
        home: Scaffold(
          body: ThemePicker(library: library, onChanged: () {}),
        ),
      ),
    );

    expect(find.text('warm paper'), findsOneWidget);
    expect(find.text('soft dark'), findsOneWidget);
    expect(find.text('true black'), findsOneWidget);
    expect(
      tester
          .widget<Container>(find.byKey(const Key('theme-preview-dark')))
          .decoration,
      isA<BoxDecoration>().having(
        (d) => d.color,
        'color',
        const Color(0xFF121212),
      ),
    );
    expect(
      tester
          .widget<Container>(find.byKey(const Key('theme-preview-oled')))
          .decoration,
      isA<BoxDecoration>().having((d) => d.color, 'color', Colors.black),
    );
  });

  testWidgets('selected card gets a brand border and tap saves the mode', (
    tester,
  ) async {
    final library = LibraryService()..debugAddAll(const []);
    var changed = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: burrowTheme(ColorScheme.fromSeed(seedColor: Burrow.brandGreen)),
        home: Scaffold(
          body: ThemePicker(library: library, onChanged: () => changed++),
        ),
      ),
    );

    AnimatedContainer card() => tester.widget<AnimatedContainer>(
      find.byKey(const Key('theme-card-light')),
    );
    final border = (card().decoration! as BoxDecoration).border! as Border;
    expect(
      border.top.color,
      ColorScheme.fromSeed(seedColor: Burrow.brandGreen).primary,
    );
    expect(border.top.width, 2);

    await tester.tap(find.byKey(const Key('theme-card-dark')));
    await tester.pumpAndSettle();
    expect(library.settings.appThemeMode, AppThemeMode.dark);
    expect(changed, 1);
  });

  testWidgets('cards survive text scale 1.3 without overflow', (tester) async {
    final library = LibraryService()..debugAddAll(const []);
    await tester.pumpWidget(
      MaterialApp(
        theme: burrowTheme(ColorScheme.fromSeed(seedColor: Burrow.brandGreen)),
        home: MediaQuery(
          data: MediaQueryData.fromView(
            tester.view,
          ).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: Scaffold(
            body: ThemePicker(library: library, onChanged: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('cards announce button role and selected state', (tester) async {
    final semantics = tester.ensureSemantics();
    final library = LibraryService()..debugAddAll(const []);
    await tester.pumpWidget(
      MaterialApp(
        theme: burrowTheme(ColorScheme.fromSeed(seedColor: Burrow.brandGreen)),
        home: Scaffold(
          body: ThemePicker(library: library, onChanged: () {}),
        ),
      ),
    );

    final light = tester.getSemantics(find.bySemanticsLabel(RegExp('Light')));
    final dark = tester.getSemantics(find.bySemanticsLabel(RegExp('Dark')));

    expect(light.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(light.hasFlag(SemanticsFlag.isSelected), isTrue);
    expect(dark.hasFlag(SemanticsFlag.isSelected), isFalse);
    semantics.dispose();
  });

  testWidgets('reduced motion collapses card press animations', (tester) async {
    final library = LibraryService()..debugAddAll(const []);
    await tester.pumpWidget(
      MaterialApp(
        theme: burrowTheme(ColorScheme.fromSeed(seedColor: Burrow.brandGreen)),
        home: MediaQuery(
          data: MediaQueryData.fromView(
            tester.view,
          ).copyWith(disableAnimations: true),
          child: Scaffold(
            body: ThemePicker(library: library, onChanged: () {}),
          ),
        ),
      ),
    );

    for (final scale in tester.widgetList<AnimatedScale>(
      find.byType(AnimatedScale),
    )) {
      expect(scale.duration, Duration.zero);
    }
    for (final card in tester.widgetList<AnimatedContainer>(
      find.byType(AnimatedContainer),
    )) {
      expect(card.duration, Duration.zero);
    }
  });
}
