import 'package:flutter/material.dart';

import '../db/database.dart' as db;
import '../models/book.dart';
import '../services/library_service.dart';
import '../theme/burrow_tokens.dart';
import '../widgets/dispose_on_unmount.dart';
import '../widgets/expressive_fab.dart';
import '../widgets/library_sheet_widgets.dart';
import '../widgets/library_state_widgets.dart';
import '../widgets/library_tile_widgets.dart';
import 'collection_screen.dart';
import 'smart_group_screen.dart';

/// Full collections view opened from the Shelves tab's "See all" action.
class CollectionsScreen extends StatefulWidget {
  const CollectionsScreen({super.key, required this.library});

  final LibraryService library;

  @override
  State<CollectionsScreen> createState() => _CollectionsScreenState();
}

class _CollectionsScreenState extends State<CollectionsScreen> {
  @override
  void initState() {
    super.initState();
    widget.library.addListener(_onLibraryChanged);
  }

  @override
  void dispose() {
    widget.library.removeListener(_onLibraryChanged);
    super.dispose();
  }

  void _onLibraryChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openCollectionScreen(db.Collection collection) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            CollectionScreen(collection: collection, library: widget.library),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openSmartGroup(String group) async {
    final active = widget.library.activeBooks;
    final books = switch (group) {
      'Reading' => active.where((b) => b.isStarted && !b.isFinished).toList(),
      'Finished' => active.where((b) => b.isFinished).toList(),
      'New' => active.where((b) => !b.isStarted).toList(),
      _ => <Book>[],
    };
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SmartGroupScreen(
          title: group,
          books: books,
          library: widget.library,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final collections = widget.library.collections;
    final activeBooks = widget.library.activeBooks;
    final readingCount = activeBooks
        .where((b) => b.isStarted && !b.isFinished)
        .length;
    final finishedCount = activeBooks.where((b) => b.isFinished).length;
    final newCount = activeBooks.where((b) => !b.isStarted).length;
    final hasSmartGroups =
        readingCount > 0 || finishedCount > 0 || newCount > 0;

    return Scaffold(
      appBar: AppBar(title: const Text('Collections')),
      floatingActionButton: ExpressiveFab(
        heroTag: null,
        onPressed: () => showCreateCollectionDialog(context, widget.library),
        tooltip: 'Create collection',
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
        child: const Icon(Icons.add_rounded, size: 28),
      ),
      body: CustomScrollView(
        slivers: [
          if (hasSmartGroups)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  if (readingCount > 0)
                    SmartGroupTile(
                      icon: Icons.auto_stories_outlined,
                      label: 'Reading',
                      count: readingCount,
                      onTap: () => _openSmartGroup('Reading'),
                    ),
                  if (finishedCount > 0)
                    SmartGroupTile(
                      icon: Icons.check_circle_outline_rounded,
                      label: 'Finished',
                      count: finishedCount,
                      onTap: () => _openSmartGroup('Finished'),
                    ),
                  if (newCount > 0)
                    SmartGroupTile(
                      icon: Icons.fiber_new_outlined,
                      label: 'New',
                      count: newCount,
                      onTap: () => _openSmartGroup('New'),
                    ),
                ]),
              ),
            ),
          if (collections.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyTabState(
                icon: Icons.collections_bookmark_outlined,
                message: 'No collections yet',
                detail:
                    'Use the button below to create one and organize your books',
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverList.builder(
                itemCount: collections.length,
                itemBuilder: (context, i) {
                  final c = collections[i];
                  return CollectionTile(
                    collection: c,
                    library: widget.library,
                    onTap: () => _openCollectionScreen(c),
                    onLongPress: () =>
                        showCollectionActionsSheet(context, widget.library, c),
                  );
                },
              ),
            ),
          const SliverPadding(
            padding: EdgeInsets.only(bottom: Burrow.fabClearance),
          ),
        ],
      ),
    );
  }
}

Future<void> showCreateCollectionDialog(
  BuildContext context,
  LibraryService library,
) {
  final controller = TextEditingController();
  final scheme = Theme.of(context).colorScheme;
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => DisposeOnUnmount(
      onDispose: controller.dispose,
      child: Dialog(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'New collection',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  border: OutlineInputBorder(),
                ),
                textCapitalization: TextCapitalization.words,
                onSubmitted: (_) async {
                  final name = controller.text.trim();
                  if (name.isNotEmpty) {
                    await library.createCollection(name);
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                    }
                  }
                },
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () async {
                        final name = controller.text.trim();
                        if (name.isNotEmpty) {
                          await library.createCollection(name);
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                        }
                      },
                      child: const Text('Create'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> showCollectionActionsSheet(
  BuildContext context,
  LibraryService library,
  db.Collection collection,
) {
  final scheme = Theme.of(context).colorScheme;
  return showModalBottomSheet<void>(
    context: context,
    builder: (sheetContext) => SafeArea(
      minimum: const EdgeInsets.only(bottom: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
            child: Text(
              collection.name,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
          SheetAction(
            icon: Icons.edit_outlined,
            label: 'Rename',
            iconColor: scheme.onTertiaryContainer,
            iconBg: scheme.tertiaryContainer,
            onTap: () {
              Navigator.pop(sheetContext);
              showRenameCollectionSheet(context, library, collection);
            },
          ),
          SheetAction(
            icon: Icons.delete_outline_rounded,
            label: 'Delete collection',
            iconColor: scheme.onErrorContainer,
            iconBg: scheme.errorContainer,
            labelColor: scheme.error,
            onTap: () {
              Navigator.pop(sheetContext);
              library.deleteCollection(collection.id);
            },
          ),
        ],
      ),
    ),
  );
}

Future<void> showRenameCollectionSheet(
  BuildContext context,
  LibraryService library,
  db.Collection collection,
) {
  final controller = TextEditingController(text: collection.name);
  final scheme = Theme.of(context).colorScheme;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => DisposeOnUnmount(
      onDispose: controller.dispose,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          MediaQuery.of(sheetContext).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Rename collection',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Name',
                border: OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) async {
                final name = controller.text.trim();
                if (name.isNotEmpty) {
                  await library.renameCollection(collection.id, name);
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                }
              },
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () async {
                      final name = controller.text.trim();
                      if (name.isNotEmpty) {
                        await library.renameCollection(collection.id, name);
                        if (sheetContext.mounted) Navigator.pop(sheetContext);
                      }
                    },
                    child: const Text('Save'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
