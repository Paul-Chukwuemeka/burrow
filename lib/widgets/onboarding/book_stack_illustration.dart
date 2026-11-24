import 'package:flutter/material.dart';

/// Book-stack artwork from the welcome screen design, drawn at a fixed width
/// so it scales with the screen without changing its aspect ratio.
class BookStackIllustration extends StatelessWidget {
  const BookStackIllustration({super.key, this.width = 200});

  final double width;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'A stack of books with leaves',
      child: Image.asset(
        'assets/onboarding_books.png',
        width: width,
        fit: BoxFit.contain,
      ),
    );
  }
}
