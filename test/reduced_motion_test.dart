import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:burrow/screens/splash_screen.dart';
import 'package:burrow/widgets/library_header.dart';
import 'package:burrow/widgets/linear_progress_indicator.dart';

Widget _harness(Widget child, {required bool reduceMotion}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: child,
    ),
  );
}

TweenAnimationBuilder _firstTween(WidgetTester tester) =>
    tester.widget<TweenAnimationBuilder>(
      find.byWidgetPredicate((w) => w is TweenAnimationBuilder).first,
    );

void main() {
  testWidgets('progress bar has no tween duration when motion is reduced', (
    tester,
  ) async {
    await tester.pumpWidget(
      _harness(
        const BurrowLinearProgressIndicator(
          value: 0.5,
          trackColor: Colors.grey,
          color: Colors.green,
        ),
        reduceMotion: true,
      ),
    );

    expect(_firstTween(tester).duration, Duration.zero);
  });

  testWidgets('progress bar still animates when motion is not reduced', (
    tester,
  ) async {
    await tester.pumpWidget(
      _harness(
        const BurrowLinearProgressIndicator(
          value: 0.5,
          trackColor: Colors.grey,
          color: Colors.green,
        ),
        reduceMotion: false,
      ),
    );

    expect(_firstTween(tester).duration, const Duration(milliseconds: 600));
  });

  testWidgets('splash fade is instant when motion is reduced', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: SplashScreen(onReady: (_) async => const SizedBox.shrink()),
        ),
      ),
    );
    await tester.pump();

    final fade = tester.widget<FadeTransition>(
      find.byType(FadeTransition).first,
    );
    expect(fade.opacity.value, 1.0);

    // Splash schedules a short hold before handing off; drain its timer.
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets('FAB menu stagger has no tween duration when motion is reduced', (
    tester,
  ) async {
    await tester.pumpWidget(
      _harness(
        FabMenuItem(
          icon: Icons.add,
          label: 'Add',
          scheme: ColorScheme.fromSeed(seedColor: Colors.green),
          delay: 0.1,
          onTap: () {},
        ),
        reduceMotion: true,
      ),
    );

    expect(_firstTween(tester).duration, Duration.zero);
  });
}
