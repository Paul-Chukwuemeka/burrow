import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../models/book.dart';
import '../services/book_search.dart';
import '../models/document.dart';

class ReaderSearchController extends ChangeNotifier {
  ReaderSearchController({required this.book});

  final Book book;

  BookSearch? _search;
  PdfTextSearcher? _pdfSearcher;
  VoidCallback? _pdfSearcherListener;
  bool _searchOpen = false;
  final TextEditingController searchController = TextEditingController();
  final FocusNode searchFocusNode = FocusNode();
  List<SearchResult> _searchResults = const [];
  UnmodifiableListView<SearchResult> _resultsView = UnmodifiableListView(
    const <SearchResult>[],
  );
  int _currentResultIndex = -1;
  bool _searchDone = false;

  bool get isPdf => book.format == BookFormat.pdf;
  bool get searchOpen => _searchOpen;
  List<SearchResult> get searchResults => _resultsView;
  int get currentResultIndex => _currentResultIndex;
  bool get searchDone => _searchDone;

  /// True when the underlying EPUB scan stopped at the result cap.
  bool get isTruncated => _search?.isTruncated ?? false;

  void _replaceResults(List<SearchResult> results) {
    _searchResults = results;
    _resultsView = UnmodifiableListView(results);
  }

  void initPdfSearch(PdfViewerController pdfController) {
    if (!isPdf) return;
    if (_pdfSearcher != null) return;
    _pdfSearcher = PdfTextSearcher(pdfController);
    _pdfSearcherListener = onPdfSearchChanged;
    _pdfSearcher!.addListener(_pdfSearcherListener!);
  }

  PdfTextSearcher? get pdfSearcher => _pdfSearcher;

  BookSearch? get bookSearch => _search;

  void setChapters(List<Chapter> chapters, {int startChapter = 0}) {
    if (isPdf || _search != null) return;
    _search = BookSearch(
      chapters: chapters,
      startChapter: startChapter,
      onResults: (results) {
        _replaceResults(results);
        if (results.isEmpty) {
          _currentResultIndex = -1;
        } else if (_currentResultIndex >= results.length) {
          _currentResultIndex = results.length - 1;
        }
        notifyListeners();
      },
      onDone: () {
        _searchDone = true;
        notifyListeners();
      },
    );
  }

  void onPdfSearchChanged() {
    if (_pdfSearcher == null) return;
    final matches = _pdfSearcher!.matches;
    _replaceResults([
      for (final m in matches)
        SearchResult(
          chapter: m.pageNumber,
          offset: m.start,
          length: m.end - m.start,
          snippet: _pdfSnippet(m),
        ),
    ]);
    _currentResultIndex = _pdfSearcher!.currentIndex ?? -1;
    if (!_pdfSearcher!.isSearching) {
      _searchDone = true;
    }
    notifyListeners();
  }

  /// A short excerpt around a PDF match, so the result card shows the search
  /// text instead of a bare page number.
  static String _pdfSnippet(PdfPageTextRange match) {
    const context = 30;
    final text = match.pageText.fullText;
    final start = (match.start - context).clamp(0, text.length);
    final end = (match.end + context).clamp(0, text.length);
    final raw = text
        .substring(start, end)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return '${start > 0 ? '…' : ''}$raw${end < text.length ? '…' : ''}';
  }

  void onSearchTextChanged() {
    final q = searchController.text.trim();
    if (q.isEmpty) {
      _search?.cancel();
      _pdfSearcher?.resetTextSearch();
      _replaceResults(const []);
      _currentResultIndex = -1;
      _searchDone = false;
      notifyListeners();
      return;
    }
    _searchDone = false;
    _replaceResults(const []);
    _currentResultIndex = -1;
    if (isPdf) {
      _pdfSearcher?.startTextSearch(q);
    } else {
      _search?.search(q);
    }
    notifyListeners();
  }

  void submitSearch() {
    final q = searchController.text.trim();
    if (q.isEmpty) return;
    _searchDone = false;
    _replaceResults(const []);
    _currentResultIndex = -1;
    if (isPdf) {
      _pdfSearcher?.startTextSearch(q, searchImmediately: true);
    } else {
      _search?.searchImmediate(q);
    }
    notifyListeners();
  }

  void toggleSearch() {
    _searchOpen = !_searchOpen;
    if (_searchOpen) {
      searchFocusNode.requestFocus();
    } else {
      _clearSearch();
    }
    notifyListeners();
  }

  /// Hide the overlay but keep the query, its matches and the selected match.
  /// The reader uses this after a result is tapped so the page can keep
  /// showing the matches while the search list is gone.
  void dismissSearch() {
    if (!_searchOpen) return;
    _searchOpen = false;
    searchFocusNode.unfocus();
    notifyListeners();
  }

  /// End the search and drop its matches. The reader calls this when the
  /// reader taps the page, which also removes the painted match highlights.
  void endSearch() {
    if (_searchOpen || _searchResults.isNotEmpty) {
      _searchOpen = false;
      _clearSearch();
      searchFocusNode.unfocus();
      notifyListeners();
    }
  }

  void _clearSearch() {
    searchController.clear();
    _replaceResults(const []);
    _currentResultIndex = -1;
    _searchDone = false;
    // Safe: `?.` short-circuits without evaluating the argument when the
    // receiver is null, so `_pdfSearcherListener!` never throws here — but
    // only while both fields are always set/cleared together (see below).
    if (_pdfSearcherListener != null) {
      _pdfSearcher?.removeListener(_pdfSearcherListener!);
    }
    _pdfSearcher?.resetTextSearch();
    _pdfSearcher?.dispose();
    _pdfSearcher = null;
    _pdfSearcherListener = null;
    _search?.dispose();
    _search = null;
  }

  void jumpToResult(int index) {
    if (index < 0 || index >= _searchResults.length) return;
    _currentResultIndex = index;
    notifyListeners();
    if (isPdf) {
      _pdfSearcher?.goToMatchOfIndex(index);
    }
  }

  void prevResult() {
    if (_searchResults.isEmpty) return;
    final idx = _currentResultIndex <= 0
        ? _searchResults.length - 1
        : _currentResultIndex - 1;
    jumpToResult(idx);
  }

  void nextResult() {
    if (_searchResults.isEmpty) return;
    final idx = _currentResultIndex >= _searchResults.length - 1
        ? 0
        : _currentResultIndex + 1;
    jumpToResult(idx);
  }

  @override
  void dispose() {
    _search?.dispose();
    // Same `?.` short-circuit guarantee as in toggleSearch: both fields are
    // set together in initPdfSearch and nulled together above/below.
    if (_pdfSearcherListener != null) {
      _pdfSearcher?.removeListener(_pdfSearcherListener!);
    }
    _pdfSearcher?.resetTextSearch();
    _pdfSearcher?.dispose();
    _pdfSearcher = null;
    _pdfSearcherListener = null;
    searchController.dispose();
    searchFocusNode.dispose();
    super.dispose();
  }
}
