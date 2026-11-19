import 'package:burrow/widgets/dispose_on_unmount.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('disposes the controller only when the field unmounts', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'draft');
    var mounted = true;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                TextButton(
                  onPressed: () => setState(() => mounted = false),
                  child: const Text('close'),
                ),
                if (mounted)
                  DisposeOnUnmount(
                    onDispose: controller.dispose,
                    child: TextField(controller: controller),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.byType(TextField), findsOneWidget);
    expect(controller.text, 'draft');

    await tester.tap(find.text('close'));
    await tester.pump();

    expect(find.byType(TextField), findsNothing);
    expect(() => controller.addListener(() {}), throwsAssertionError);
  });
}
