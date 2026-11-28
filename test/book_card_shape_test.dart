import 'package:burrow/models/book.dart';
import 'package:burrow/theme/burrow_tokens.dart';
import 'package:burrow/widgets/book_card.dart';
import 'package:burrow/widgets/book_cover.dart';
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
      find
          .byWidgetPredicate(
            (w) => w is Material && w.shape is RoundedSuperellipseBorder,
          )
          .first,
    );
    final shape = material.shape! as RoundedSuperellipseBorder;
    expect(shape.borderRadius, BorderRadius.circular(Burrow.shapeMd));
    expect(shape.side, BorderSide.none);
    final scheme = Theme.of(
      tester.element(find.byType(MaterialApp)),
    ).colorScheme;
    expect(material.color, scheme.surfaceContainerHighest);

    final decorated = tester.widget<DecoratedBox>(
      find.byType(DecoratedBox).first,
    );
    final decoration = decorated.decoration as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(Burrow.shapeMd));
  });

  testWidgets('list card uses the chip colour and no border', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BookListCard(book: _book(), onTap: () {}),
        ),
      ),
    );

    final material = tester.widget<Material>(
      find
          .byWidgetPredicate(
            (w) => w is Material && w.shape is RoundedSuperellipseBorder,
          )
          .first,
    );
    final shape = material.shape! as RoundedSuperellipseBorder;
    expect(shape.side, BorderSide.none);
    final scheme = Theme.of(
      tester.element(find.byType(MaterialApp)),
    ).colorScheme;
    expect(material.color, scheme.surfaceContainerHighest);
  });

  testWidgets('fixed metadata block gives every card the same cover size', (
    tester,
  ) async {
    final withAuthor = _book();
    final withoutAuthor = Book(
      id: 'no-author',
      title: 'Big Book',
      author: '',
      path: '/tmp/no-author.epub',
      format: BookFormat.epub,
      addedAt: 0,
    );

    Widget card(Book book) => SizedBox(
      width: 182,
      height: 319,
      child: BookCard(book: book, onTap: () {}),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(children: [card(withoutAuthor), card(withAuthor)]),
        ),
      ),
    );

    final covers = find
        .byType(BookCover)
        .evaluate()
        .map((e) => (e.renderObject! as RenderBox).size)
        .toList();
    expect(covers, hasLength(2));
    expect(covers[1], covers[0]);
  });
}
