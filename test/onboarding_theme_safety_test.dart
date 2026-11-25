import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/screens/onboarding_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/theme/burrow_theme.dart';
import 'package:burrow/theme/burrow_tokens.dart';
import 'package:burrow/widgets/onboarding/scan_status_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ColorScheme get _darkScheme => ColorScheme.fromSeed(
  seedColor: Burrow.brandGreen,
  brightness: Brightness.dark,
);

class _ThemeHarness extends StatefulWidget {
  const _ThemeHarness({required this.library});

  final LibraryService library;

  @override
  State<_ThemeHarness> createState() => _ThemeHarnessState();
}

class _ThemeHarnessState extends State<_ThemeHarness> {
  @override
  void initState() {
    super.initState();
    widget.library.addListener(_rebuild);
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.library.removeListener(_rebuild);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brightness = AppTheme.byMode(
      widget.library.settings.appThemeMode,
    ).brightness;
    return MaterialApp(
      theme: burrowTheme(
        ColorScheme.fromSeed(seedColor: Burrow.brandGreen),
      ),
      darkTheme: burrowTheme(
        widget.library.settings.appThemeMode == AppThemeMode.oled
            ? _darkScheme.copyWith(surface: Colors.black)
            : _darkScheme,
      ),
      themeMode:
          brightness == Brightness.light ? ThemeMode.light : ThemeMode.dark,
      home: OnboardingScreen(
        library: widget.library,
        onDone: (_, {openBook}) {},
        requestPermission: () async => true,
        scanDevice: () async => const <String>[],
        scanFolder: () async => const <String>[],
        pickFile: () async => const <String>[],
      ),
    );
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('selecting dark updates the onboarding surface and icons', (
    tester,
  ) async {
    final library = LibraryService()..debugAddAll(const []);
    await tester.pumpWidget(_ThemeHarness(library: library));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tuck in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find my books'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan documents'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('make it yours'), findsOneWidget);

    Scaffold scaffold() => tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold().backgroundColor, Burrow.onboardingSurface);

    await tester.tap(find.byKey(const Key('theme-card-dark')));
    await tester.pumpAndSettle();

    expect(scaffold().backgroundColor, _darkScheme.surface);
    expect(
      tester
          .widget<CircularProgressIndicator>(
            find.byKey(const Key('onboarding-progress-arc')),
          )
          .color,
      _darkScheme.primary,
    );
    final overlay = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
    );
    expect(overlay.value.statusBarIconBrightness, Brightness.light);
    expect(overlay.value.systemNavigationBarIconBrightness, Brightness.light);
  });

  testWidgets('selecting OLED keeps the onboarding readable', (tester) async {
    final library = LibraryService()..debugAddAll(const []);
    await tester.pumpWidget(_ThemeHarness(library: library));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tuck in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find my books'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan documents'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('theme-card-oled')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      Colors.black,
    );
    expect(
      tester
          .widget<CircularProgressIndicator>(
            find.byKey(const Key('onboarding-progress-arc')),
          )
          .color,
      _darkScheme.primary,
    );
  });

  testWidgets('scan status bar follows a dark app theme', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: burrowTheme(_darkScheme),
        home: const Scaffold(body: ScanStatusBar(completed: 2, total: 3)),
      ),
    );

    final bar = tester.widget<Container>(
      find.byKey(const Key('scan-status-bar')),
    );
    expect(
      (bar.decoration! as BoxDecoration).color,
      _darkScheme.surfaceContainerLow,
    );
    final label = tester.widget<Text>(find.text('Importing books… 2 / 3'));
    expect(label.style!.color, _darkScheme.onSurface);
  });
}
