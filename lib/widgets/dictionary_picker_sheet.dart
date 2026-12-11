import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/reader_settings.dart';
import '../services/external_dictionary_service.dart';
import '../theme/burrow_tokens.dart';
import '../theme/motion.dart';
import 'scallop_badge.dart';

/// Centred M3E popup listing the dictionary apps a Define action can resolve
/// through: the built-in offline dictionary plus every external app installed
/// on the device that handles word definitions.
///
/// Lookup ([word] != null): tapping a row resolves this one word now, pinning
/// a row ("Always") makes that choice the stored default. Management
/// ([word] == null, reached from Settings): tapping simply sets the default;
/// nothing launches.
abstract final class DictionaryPickerSheet {
  static Future<void> show(
    BuildContext context, {
    String? word,
    String? selected,
    required ReaderTheme theme,
    required List<ExternalDictionaryApp> apps,
    required void Function(String? defaultDictionary) onSetDefault,
    required void Function(ExternalDictionaryApp app, bool isBurrow) onUse,
  }) async {
    final scheme = readerColorScheme(theme);
    final reduceMotion = shouldReduceMotion(context);
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss dictionary picker',
      barrierColor: scheme.scrim.withValues(alpha: 0.42),
      transitionDuration: reduceMotion ? Duration.zero : MotionTokens.standard,
      pageBuilder: (context, animation, secondaryAnimation) => _PickerContent(
        word: word,
        selected: selected,
        theme: theme,
        apps: apps,
        onSetDefault: onSetDefault,
        onUse: onUse,
      ),
      transitionBuilder: (context, animation, secondaryAnimation, child) =>
          child,
    );
  }
}

/// A row's dictionary identity: either Burrow's built-in choice or an
/// external app's package name. Null means "ask every time".
class _PickerContent extends StatelessWidget {
  const _PickerContent({
    required this.word,
    required this.selected,
    required this.apps,
    required this.theme,
    required this.onSetDefault,
    required this.onUse,
  });

  final String? word;
  final String? selected;
  final List<ExternalDictionaryApp> apps;
  final ReaderTheme theme;
  final void Function(String?) onSetDefault;
  final void Function(ExternalDictionaryApp app, bool isBurrow) onUse;

  static const double _maxWidth = 480;
  static const double _margin = 40;

  bool get _managementMode => word == null;

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    final animation = route?.animation ?? const AlwaysStoppedAnimation(1.0);
    final size = MediaQuery.sizeOf(context);
    final maxHeight = math.max(220.0, size.height - _margin * 2);

    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(animation.value);
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: _margin),
            child: Opacity(
              opacity: t,
              child: Transform.scale(
                scale: 0.92 + 0.08 * t,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: _maxWidth,
                    maxHeight: maxHeight,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: SingleChildScrollView(child: _body(context)),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _body(BuildContext context) {
    final scheme = readerColorScheme(theme);
    final rows = <Widget>[
      if (_managementMode)
        _row(
          context,
          icon: Icons.help_outline,
          title: 'Ask every time',
          subtitle: 'Show this picker on every Define',
          choice: null,
          primaryAction: onSetDefault,
          pin: null,
        ),
      _row(
        context,
        icon: Icons.menu_book,
        title: 'Define with Burrow',
        subtitle: _managementMode ? null : 'Built-in offline dictionary',
        choice: ExternalDictionaryService.burrowChoice,
        primaryAction: _managementMode ? onSetDefault : (c) => _act(context, c),
        pin: _managementMode ? null : onSetDefault,
      ),
      for (final app in apps)
        _row(
          context,
          icon: Icons.translate,
          title: app.label,
          subtitle: _managementMode ? app.packageName : null,
          choice: app.packageName,
          primaryAction: _managementMode
              ? onSetDefault
              : (c) => onUse(app, false),
          pin: _managementMode ? null : onSetDefault,
        ),
    ];

    return Semantics(
      label: 'Dictionary picker',
      child: Material(
        key: const Key('dictionary-picker-popup'),
        color: scheme.surfaceContainer,
        elevation: 3,
        shadowColor: scheme.shadow,
        borderRadius: Burrow.r(Burrow.shapeLg),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 5,
            children: [
              _Header(
                theme: theme,
                title: _managementMode ? 'Default dictionary' : 'Define with',
              ),
              if (_managementMode)
                RadioGroup<String?>(
                  groupValue: selected,
                  onChanged: (value) {
                    Navigator.of(context).pop();
                    onSetDefault(value);
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 5,
                    children: rows,
                  ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 5,
                  children: rows,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context, {
    required IconData icon,
    required String title,
    String? subtitle,
    required String? choice,
    required void Function(String?) primaryAction,
    void Function(String?)? pin,
  }) {
    final scheme = readerColorScheme(theme);
    final isBurrow =
        choice == ExternalDictionaryService.burrowChoice && choice != null;
    final isSelected = _managementMode && selected == choice;
    final foreground = isSelected
        ? scheme.onSecondaryContainer
        : scheme.onSurface;
    final iconColor = isSelected
        ? scheme.onSecondaryContainer
        : isBurrow
        ? scheme.primary
        : scheme.onSurfaceVariant;

    return Material(
      color: isSelected
          ? scheme.secondaryContainer
          : scheme.surfaceContainerLowest,
      borderRadius: Burrow.r(Burrow.shapeSm),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: Burrow.r(Burrow.shapeSm)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: Icon(icon, color: iconColor),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: foreground,
            fontWeight: FontWeight.w500,
          ),
        ),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isSelected
                      ? scheme.onSecondaryContainer.withValues(alpha: 0.72)
                      : scheme.onSurfaceVariant,
                ),
              ),
        onTap: () {
          Navigator.of(context).pop();
          primaryAction(choice);
        },
        trailing: pin == null
            ? RadioTheme(
                data: RadioThemeData(
                  fillColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return scheme.onSecondaryContainer;
                    }
                    return scheme.onSurfaceVariant;
                  }),
                ),
                child: Radio<String?>(
                  value: choice,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
              )
            : IconButton(
                icon: const Icon(Icons.push_pin_outlined),
                tooltip: 'Always',
                color: scheme.onSurfaceVariant,
                onPressed: () {
                  Navigator.of(context).pop();
                  pin(choice);
                  if (!_managementMode) _act(context, choice);
                },
              ),
      ),
    );
  }

  /// Performs the row's lookup action (lookup mode): the built-in dictionary
  /// for Burrow, a launch for an external app. Android-chooser semantics:
  /// "Always" remembers and acts in the same tap.
  void _act(BuildContext context, String? choice) {
    if (choice == null) return;
    if (choice == ExternalDictionaryService.burrowChoice) {
      onUse(
        const ExternalDictionaryApp(
          packageName: ExternalDictionaryService.burrowChoice,
          label: 'Burrow',
        ),
        true,
      );
    } else {
      final app = apps.firstWhere(
        (a) => a.packageName == choice,
        orElse: () => ExternalDictionaryApp(packageName: choice, label: choice),
      );
      onUse(app, false);
    }
  }
}

/// Tonal header card shared by the sort and read-aloud popups: an expressive
/// scallop badge, a quiet label and the popup's actual title.
class _Header extends StatelessWidget {
  const _Header({required this.theme, required this.title});

  final ReaderTheme theme;
  final String title;

  @override
  Widget build(BuildContext context) {
    final scheme = readerColorScheme(theme);
    return Material(
      color: scheme.secondaryContainer,
      borderRadius: BorderRadius.circular(22),
      child: SizedBox(
        height: 64,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              ScallopBadge(
                color: scheme.secondary.withValues(alpha: 0.30),
                child: Icon(
                  Icons.menu_book_outlined,
                  size: 20,
                  color: scheme.onSecondaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Dictionary',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSecondaryContainer.withValues(
                          alpha: 0.70,
                        ),
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSecondaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
