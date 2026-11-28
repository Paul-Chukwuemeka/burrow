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
    // Every action keeps its full 48dp target. When the row does not fit
    // (small phones with the read-aloud actions), it wraps onto another line
    // instead of scaling the whole toolbar down below the touch minimum.
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (singleWord) ...[
          _toolbarButton(
            label: 'Define',
            icon: Icons.menu_book_outlined,
            onTap: onDefine,
          ),
          _toolbarDivider(),
        ],
        _toolbarButton(label: 'Copy', icon: Icons.copy_outlined, onTap: onCopy),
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
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.standard,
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
