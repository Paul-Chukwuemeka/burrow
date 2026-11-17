import 'package:flutter/material.dart';

import '../models/reader_settings.dart';

/// The action row shown in the word/selection toolbar.
///
/// [singleWord] controls whether the dictionary action is offered: Define only
/// makes sense for a single word, so multi-word selections show Copy and Share.
class SelectionToolbar extends StatelessWidget {
  const SelectionToolbar({
    super.key,
    required this.singleWord,
    required this.onDefine,
    required this.onCopy,
    required this.onShare,
    required this.onHighlight,
    required this.onNote,
    this.onReadFromHere,
    this.onReadSelection,
    required this.theme,
  });

  final bool singleWord;
  final VoidCallback onDefine;
  final VoidCallback onCopy;
  final VoidCallback onShare;
  final VoidCallback onHighlight;
  final VoidCallback onNote;
  final VoidCallback? onReadFromHere;
  final VoidCallback? onReadSelection;
  final ReaderTheme theme;

  @override
  Widget build(BuildContext context) {
    // A single row keeps every action visible in reading order; when it will
    // not fit (small phones) it scales down proportionally instead of
    // scrolling actions out of reach.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (singleWord) ...[
            _toolbarButton(
              label: 'Define',
              icon: Icons.menu_book_outlined,
              onTap: onDefine,
            ),
            _toolbarDivider(),
          ],
          _toolbarButton(
            label: 'Copy',
            icon: Icons.copy_outlined,
            onTap: onCopy,
          ),
          _toolbarDivider(),
          _toolbarButton(
            label: 'Share',
            icon: Icons.share_outlined,
            onTap: onShare,
          ),
          _toolbarDivider(),
          if (onReadFromHere != null) ...[
            _toolbarButton(
              label: 'Read from here',
              icon: Icons.play_arrow_rounded,
              onTap: onReadFromHere!,
            ),
            _toolbarDivider(),
          ],
          if (onReadSelection != null) ...[
            _toolbarButton(
              label: 'Read selection',
              icon: Icons.record_voice_over_outlined,
              onTap: onReadSelection!,
            ),
            _toolbarDivider(),
          ],
          _toolbarButton(
            label: 'Highlight',
            icon: Icons.highlight_outlined,
            onTap: onHighlight,
          ),
          _toolbarDivider(),
          _toolbarButton(
            label: 'Note',
            icon: Icons.sticky_note_2_outlined,
            onTap: onNote,
          ),
        ],
      ),
    );
  }

  Widget _toolbarButton({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return IconButton(
      tooltip: label,
      icon: Icon(icon, color: theme.text),
      onPressed: onTap,
    );
  }

  Widget _toolbarDivider() {
    return Container(
      width: 1,
      height: 20,
      color: theme.muted.withValues(alpha: 0.3),
    );
  }
}
