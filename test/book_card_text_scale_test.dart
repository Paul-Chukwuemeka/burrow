import 'package:burrow/models/book.dart';
import 'package:burrow/widgets/book_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _title = 'A long enough title to wrap onto two lines when enlarged';
const _author = 'Author Name';

Book _book() => Book(
  id: 'text-scale-card',
  title: _title,
  author: _author,
  path: '/tmp/text-scale.epub',
  format: BookFormat.epub,
  addedAt: 0,
  lastReadAt: 0,
  progress: 0.4,
);

Widget _harness(Widget child) => MaterialApp(
  home: MediaQuery(
    data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
    child: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('grid card metadata scales to 200% without overflow', (
    tester,
  ) async {
    await tester.pumpWidget(
      _harness(
        Center(
          child: SizedBox(
            width: 160,
            height: 260,
            child: BookCard(book: _book(), onTap: () {}),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    // The cover fallback also draws the title, so measure the metadata copy.
    expect(find.text(_title), findsNWidgets(2));
    expect(find.text(_author), findsNWidgets(2));
    // A 12.5dp title at 200% is about 30dp tall; noScaling kept it near 15dp.
    expect(tester.getSize(find.text(_title).last).height, greaterThan(20));
    expect(tester.getSize(find.text(_author).last).height, greaterThan(15));
  });

  testWidgets('list card metadata scales to 200% without overflow', (
    tester,
  ) async {
    await tester.pumpWidget(
      _harness(
        Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 360,
            child: BookListCard(book: _book(), onTap: () {}),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text(_title), findsNWidgets(2));
    expect(find.text(_author), findsNWidgets(2));
    expect(tester.getSize(find.text(_title).last).height, greaterThan(20));
    expect(tester.getSize(find.text(_author).last).height, greaterThan(15));
  });
}
