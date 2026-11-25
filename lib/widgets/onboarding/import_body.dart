import 'package:flutter/material.dart';

import '../../models/book.dart';
import '../../theme/burrow_tokens.dart';
import 'imported_book_fan.dart';

enum ScanStatus { none, running, done, error }

class ImportBody extends StatelessWidget {
  const ImportBody({
    super.key,
    required this.scanStatus,
    required this.permissionDenied,
    this.onOpenSettings,
    this.recentBooks = const [],
    this.addedCount = 0,
  });

  final ScanStatus scanStatus;
  final bool permissionDenied;
  final VoidCallback? onOpenSettings;
  final List<Book> recentBooks;

  /// The real number added, which can exceed the three covers shown.
  final int addedCount;

  @override
  Widget build(BuildContext context) {
    switch (scanStatus) {
      case ScanStatus.running:
        return const SizedBox.shrink();
      case ScanStatus.done:
        if (recentBooks.isEmpty) return const SizedBox.shrink();
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ImportedBookFan(
              books: recentBooks,
              totalCount: addedCount,
              key: const Key('imported-book-fan'),
            ),
          ],
        );
      case ScanStatus.error:
      case ScanStatus.none:
        if (permissionDenied) {
          return _PermissionDeniedHint(onOpenSettings: onOpenSettings);
        }
        return const SizedBox.shrink();
    }
  }
}

class _PermissionDeniedHint extends StatelessWidget {
  const _PermissionDeniedHint({this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(
            color: Color(0xFFFFDAD6),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.folder_off_rounded,
            size: 30,
            color: Color(0xFF410002),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'storage access denied',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Burrow.onboardingInk,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'you can still add books one at a time, or pick a folder instead.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13,
            color: Burrow.onboardingInkMuted,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 12),
        if (onOpenSettings != null)
          TextButton.icon(
            onPressed: onOpenSettings,
            icon: const Icon(Icons.settings_rounded, size: 16),
            label: const Text('Open settings'),
            style: TextButton.styleFrom(
              foregroundColor: Burrow.brandGreen,
              textStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}
