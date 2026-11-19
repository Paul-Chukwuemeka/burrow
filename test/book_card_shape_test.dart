import 'package:burrow/models/book.dart';
import 'package:burrow/theme/burrow_tokens.dart';
import 'package:burrow/widgets/book_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Book _book() => Book(
      id: 'card-shape-test',
      title: 'Shape test',
      author: 'Author',
      path: '/tmp/book.epub',
      format: BookFormat.epub,
      addedAt: 0,
      lastReadAt: 0,
      progress: 0,
    );

void main() {
  testWidgets('grid card uses the shapeMd radius token', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 160,
              height: 240,
              child: BookCard(book: _book(), onTap: () {}),
            ),
          ),
        ),
      ),
    );

    final material = tester.widget<Material>(
      find.byWidgetPredicate(
        (w) => w is Material && w.shape is RoundedSuperellipseBorder,
      ).first,
    );
    final shape = material.shape! as RoundedSuperellipseBorder;
    expect(shape.borderRadius, BorderRadius.circular(Burrow.shapeMd));

    final decorated = tester.widget<DecoratedBox>(find.byType(DecoratedBox).first);
    final decoration = decorated.decoration as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(Burrow.shapeMd));
  });
}
