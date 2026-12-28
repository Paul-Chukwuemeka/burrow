import 'dart:io';

import 'package:flutter/material.dart';

import '../db/database.dart' as db;
import '../services/library_service.dart';
import '../theme/component_tokens.dart';
import 'book_card.dart';

class AuthorTile extends StatelessWidget {
  const AuthorTile({super.key, 
    required this.name,
    required this.bookCount,
    required this.onTap,
    this.coverPath,
  });

  final String name;
  final int bookCount;
  final VoidCallback onTap;

  /// Cover of the alphabetically first book with a real image, when any.
  final String? coverPath;

  ({Color container, Color ink}) _avatarColors(ColorScheme scheme) {
    final palette = <({Color container, Color ink})>[
      (container: scheme.primaryContainer, ink: scheme.onPrimaryContainer),
      (container: scheme.secondaryContainer, ink: scheme.onSecondaryContainer),
      (container: scheme.tertiaryContainer, ink: scheme.onTertiaryContainer),
      (container: scheme.primaryFixed, ink: scheme.onPrimaryFixed),
      (container: scheme.secondaryFixed, ink: scheme.onSecondaryFixed),
      (container: scheme.tertiaryFixed, ink: scheme.onTertiaryFixed),
    ];
    return palette[name.hashCode % palette.length];
  }

  Widget _authorInitial(Color ink) => Center(
    child: Text(
      name.isNotEmpty ? name[0].toUpperCase() : '?',
      style: TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 18),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final avatar = _avatarColors(scheme);
    return PressableScale(
      child: ListTile(
        minTileHeight: 56,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        leading: Container(
          width: 48,
          height: 48,
          clipBehavior: Clip.antiAlias,
          decoration: ShapeDecoration(
            color: avatar.container,
            shape: BurrowComponents.authorAvatarShape,
          ),
          child: coverPath != null && coverPath!.isNotEmpty
              ? Image.file(
                  File(coverPath!),
                  width: 48,
                  height: 48,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  cacheWidth: 96,
                  cacheHeight: 96,
                  errorBuilder: (_, _, _) => _authorInitial(avatar.ink),
                )
              : _authorInitial(avatar.ink),
        ),
        title: Text(
          name,
          style: const TextStyle(fontWeight: FontWeight.w600),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '$bookCount book${bookCount == 1 ? '' : 's'}',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
        ),
        trailing: Icon(
          Icons.chevron_right_rounded,
          color: scheme.onSurfaceVariant,
        ),
        onTap: onTap,
      ),
    );
  }
}

class CollectionTile extends StatefulWidget {
  const CollectionTile({super.key, 
    required this.collection,
    required this.library,
    required this.onTap,
    required this.onLongPress,
  });

  final db.Collection collection;
  final LibraryService library;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  State<CollectionTile> createState() => CollectionTileState();
}

class CollectionTileState extends State<CollectionTile> {
  int? _count;

  @override
  void initState() {
    super.initState();
    _loadCount();
  }

  Future<void> _loadCount() async {
    final count = await widget.library.getCollectionBookCount(
      widget.collection.id,
    );
    if (!mounted) return;
    setState(() => _count = count);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PressableScale(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        leading: CircleAvatar(
          radius: 24,
          backgroundColor: scheme.secondaryContainer,
          child: Icon(
            Icons.collections_bookmark_outlined,
            color: scheme.onSecondaryContainer,
          ),
        ),
        title: Text(
          widget.collection.name,
          style: const TextStyle(fontWeight: FontWeight.w600),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: _count != null && _count! > 0
            ? Text(
                '$_count book${_count == 1 ? '' : 's'}',
                style: TextStyle(color: scheme.onSurfaceVariant),
              )
            : null,
        trailing: Icon(
          Icons.chevron_right_rounded,
          color: scheme.onSurfaceVariant,
        ),
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
      ),
    );
  }
}

class SmartGroupTile extends StatelessWidget {
  const SmartGroupTile({super.key, 
    required this.icon,
    required this.label,
    required this.count,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PressableScale(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        leading: CircleAvatar(
          radius: 24,
          backgroundColor: scheme.tertiaryContainer,
          child: Icon(icon, color: scheme.onTertiaryContainer),
        ),
        title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          '$count book${count == 1 ? '' : 's'}',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
        ),
        trailing: Icon(
          Icons.chevron_right_rounded,
          color: scheme.onSurfaceVariant,
        ),
        onTap: onTap,
      ),
    );
  }
}
