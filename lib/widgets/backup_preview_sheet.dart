import 'package:flutter/material.dart';

import '../services/backup_service.dart';
import '../theme/burrow_tokens.dart';
import '../utils/date_format.dart';

/// Shows what a backup holds and asks whether to merge it.
///
/// Returns true when the user confirms, false when they cancel, and null when
/// the sheet is dismissed without choosing.
Future<bool?> showBackupPreviewSheet(
  BuildContext context, {
  required BackupCounts counts,
  required DateTime exportedAt,
  required String appVersion,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => _BackupPreviewSheet(
      counts: counts,
      exportedAt: exportedAt,
      appVersion: appVersion,
    ),
  );
}

class _BackupPreviewSheet extends StatelessWidget {
  const _BackupPreviewSheet({
    required this.counts,
    required this.exportedAt,
    required this.appVersion,
  });

  final BackupCounts counts;
  final DateTime exportedAt;
  final String appVersion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Restore from backup?', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Exported ${formatDate(exportedAt.millisecondsSinceEpoch)} · '
              'app $appVersion',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            Text(_describe(counts), style: theme.textTheme.bodyLarge),
            const SizedBox(height: 12),
            Text(
              'Merging adds what is missing and keeps your newer reading '
              'progress. Hidden-archive books are never included.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: Burrow.r(Burrow.shapeSm),
                    ),
                  ),
                  child: const Text('Restore'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _describe(BackupCounts counts) {
  final parts = <String>[
    if (counts.books > 0) _count(counts.books, 'book'),
    if (counts.highlights > 0) _count(counts.highlights, 'highlight'),
    if (counts.bookmarks > 0) _count(counts.bookmarks, 'bookmark'),
    if (counts.readingSessions > 0) _count(counts.readingSessions, 'session'),
    if (counts.collections > 0) _count(counts.collections, 'collection'),
  ];
  return parts.isEmpty ? 'This backup is empty.' : parts.join(' · ');
}

String _count(int count, String noun) => '$count $noun${count == 1 ? '' : 's'}';
