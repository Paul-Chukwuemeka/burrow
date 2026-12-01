import 'package:flutter/foundation.dart';

import '../models/library_enums.dart';

/// Shared library tab selection for the persistent sidebar. The shell owns the
/// rail and the library screen owns the list, so both read this value.
class LibraryTabController extends ChangeNotifier {
  LibraryTabController([LibraryTab initial = LibraryTab.books])
    : _tab = initial;

  LibraryTab _tab;

  LibraryTab get tab => _tab;

  void select(LibraryTab tab) {
    if (_tab == tab) return;
    _tab = tab;
    notifyListeners();
  }
}
