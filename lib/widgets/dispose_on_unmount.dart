import 'package:flutter/widgets.dart';

/// Runs [onDispose] when this subtree leaves the widget tree.
///
/// Use this around bottom-sheet content that owns a [TextEditingController].
/// Disposing from `showModalBottomSheet(...).whenComplete` is too early: the
/// future completes when the route pops, but the sheet's TextField is still
/// mounted for the exit animation and can rebuild against a disposed
/// controller. Widget unmount is the correct lifecycle boundary.
class DisposeOnUnmount extends StatefulWidget {
  const DisposeOnUnmount({
    super.key,
    required this.onDispose,
    required this.child,
  });

  final VoidCallback onDispose;
  final Widget child;

  @override
  State<DisposeOnUnmount> createState() => _DisposeOnUnmountState();
}

class _DisposeOnUnmountState extends State<DisposeOnUnmount> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
