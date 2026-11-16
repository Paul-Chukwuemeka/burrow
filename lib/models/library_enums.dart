enum LibraryTab { books, authors, collections }

enum SortMode { recent, added, title }

enum LayoutMode { grid, list }

/// Where a book sits outside the active library.
///
/// `archive` keeps the file, cover, progress, bookmarks and collection links
/// while hiding the book from the active library views. Books stay readable
/// by tapping them on the archive screen.
enum ArchiveTier { none, archive }
