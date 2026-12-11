import 'package:flutter/material.dart';

import '../../models/book.dart';
import '../../theme/onboarding_palette.dart';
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
    this.libraryCount = 0,
  });

  final ScanStatus scanStatus;
  final bool permissionDenied;
  final VoidCallback? onOpenSettings;
  final List<Book> recentBooks;

  /// The real number added by this scan, which can exceed the three covers.
  final int addedCount;

  /// Books already in the library, used when a scan finds nothing new so the
  /// screen does not announce "0 books added" to someone with a full shelf.
  final int libraryCount;

  @override
  Widget build(BuildContext context) {
    switch (scanStatus) {
      case ScanStatus.running:
        return const SizedBox.shrink();
      case ScanStatus.done:
        if (addedCount <= 0) {
          if (libraryCount <= 0) return const SizedBox.shrink();
          final palette = OnboardingPalette.of(context);
          return Text(
            libraryCount == 1
                ? 'No new books found. 1 book in your library.'
                : 'No new books found. $libraryCount books in your library.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: palette.muted, height: 1.4),
          );
        }
        if (recentBooks.isEmpty) return const SizedBox.shrink();
        return ImportedBookFan(
          books: recentBooks,
          totalCount: addedCount,
          key: const Key('imported-book-fan'),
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
    final palette = OnboardingPalette.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: palette.errorCircle,
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.folder_off_rounded,
            size: 30,
            color: palette.errorInk,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'storage access denied',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: palette.ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'you can still add books one at a time, or pick a folder instead.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: palette.muted,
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
              foregroundColor: palette.accent,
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
