import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../data/compendium.dart';
import 'book_images.dart';
import 'links.dart';
import 'srd_book.dart';
import 'widgets.dart';

/// The books to read: the imported ones, or the bundled SRD while none
/// have been imported.
List<BookDef> readableBooks(BuildContext context) {
  final state = AppScope.of(context);
  final books = state.data.books;
  return books.isEmpty ? [srdBook(state.srd)] : books;
}

/// The full text of imported books, in tabs for rulebooks, adventures and
/// accessories (DM screens, cookbooks…).
class BooksScreen extends StatelessWidget {
  const BooksScreen({super.key});

  static const _icons = {'rules': Icons.menu_book, 'adventure': Icons.map_outlined, 'accessory': Icons.style_outlined};

  @override
  Widget build(BuildContext context) {
    final books = readableBooks(context);
    return DefaultTabController(
      length: bookCategories.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Books'),
          actions: [
            IconButton(
              tooltip: 'Image source',
              icon: const Icon(Icons.image_outlined),
              onPressed: () => editImageSource(context),
            ),
          ],
          bottom: TabBar(
            tabs: [
              for (final MapEntry(:key, :value) in bookCategories.entries)
                Tab(text: '$value (${books.where((b) => b.category == key).length})'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            for (final category in bookCategories.keys) _list(context, books.where((b) => b.category == category)),
          ],
        ),
      ),
    );
  }

  Widget _list(BuildContext context, Iterable<BookDef> books) => books.isEmpty
      ? const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'Nothing here yet. Import the "book" and "adventure" folders from external sources on the '
              'Game data screen, or pick homebrew books that contain book text.',
              textAlign: TextAlign.center,
            ),
          ),
        )
      : ListView(
          padding: const EdgeInsets.all(8),
          children: [
            for (final b in books)
              Card(
                child: ListTile(
                  leading: Icon(_icons[b.category] ?? Icons.menu_book),
                  title: Text(b.name),
                  subtitle: Text('${b.source} · ${b.chapters.length} chapters'),
                  onTap: () =>
                      Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => BookReaderScreen(bookId: b.id))),
                ),
              ),
          ],
        );
}

/// Reads a book page by page (one section per page), with the table of
/// contents beside it on wide screens and in a drawer on phones.
class BookReaderScreen extends StatefulWidget {
  final String bookId;

  /// Where to open: a chapter index and, optionally, a section name.
  final int? chapter;
  final String header;
  const BookReaderScreen({super.key, required this.bookId, this.chapter, this.header = ''});

  @override
  State<BookReaderScreen> createState() => _BookReaderScreenState();
}

class _BookReaderScreenState extends State<BookReaderScreen> {
  int _page = 0;
  bool _placed = false;
  final _scaffold = GlobalKey<ScaffoldState>();

  /// A heading inside the page to scroll to once it is shown.
  String? _anchor;
  final _anchorKey = GlobalKey();

  /// The page for a chapter index and heading: a section of that name, or
  /// the page whose text has that heading; else the chapter's first page.
  /// Without a chapter, the whole book is searched for the heading.
  int? _pageFor(BookDef b, int? chapter, String header) {
    final hasChapter = chapter != null && chapter >= 0 && chapter < b.chapters.length;
    final h = header.toLowerCase();
    if (!hasChapter && h.isEmpty) return null;
    final pages = _pages(b);
    final chapters = hasChapter ? [chapter] : [for (var c = 0; c < b.chapters.length; c++) c];
    final tests = <bool Function((String, String))>[
      (x) => x.$1.toLowerCase() == h,
      (x) => x.$2.toLowerCase().contains('**$h'),
      (x) => x.$2.toLowerCase().contains(h),
    ];
    if (h.isNotEmpty) {
      for (final test in tests) {
        for (final c in chapters) {
          final s = b.chapters[c].sections.indexWhere(test);
          if (s >= 0) return pages.indexOf((c, s));
        }
      }
    }
    return hasChapter ? pages.indexOf((chapter, 0)) : null;
  }

  void _scrollToAnchor() {
    if (_anchor == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _anchorKey.currentContext;
      _anchor = null;
      if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.05);
    });
  }

  void _follow(BookDef current, String target) => openReference(
    context,
    target,
    onBook: (bookId, chapter, header) {
      if (bookId == current.id) {
        final page = _pageFor(current, chapter, header);
        if (page != null) {
          setState(() {
            _page = page;
            _anchor = header.isEmpty ? null : header;
          });
        } else {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('"$header" isn\'t in this book.')));
        }
        return;
      }
      final exists = readableBooks(context).any((b) => b.id == bookId);
      if (!exists) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('That book isn\'t imported.')));
        return;
      }
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BookReaderScreen(bookId: bookId, chapter: chapter, header: header),
        ),
      );
    },
  );

  BookDef? get _book {
    for (final b in readableBooks(context)) {
      if (b.id == widget.bookId) return b;
    }
    return null;
  }

  /// Every page as (chapter index, section index).
  List<(int, int)> _pages(BookDef b) => [
    for (var c = 0; c < b.chapters.length; c++)
      for (var s = 0; s < b.chapters[c].sections.length; s++) (c, s),
  ];

  void _go(int page, int count) {
    if (page < 0 || page >= count) return;
    setState(() => _page = page);
  }

  Widget _toc(BookDef b, List<(int, int)> pages, {bool closeDrawer = false}) {
    final (currentChapter, _) = pages[_page];
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        for (var c = 0; c < b.chapters.length; c++)
          ExpansionTile(
            key: PageStorageKey('chapter-$c'),
            initiallyExpanded: c == currentChapter,
            title: Text(
              b.chapters[c].name,
              style: c == currentChapter ? const TextStyle(fontWeight: FontWeight.bold) : null,
            ),
            childrenPadding: const EdgeInsets.only(left: 12),
            children: [
              for (var s = 0; s < b.chapters[c].sections.length; s++)
                ListTile(
                  dense: true,
                  selected: pages[_page] == (c, s),
                  title: Text(b.chapters[c].sections[s].$1.isEmpty ? 'Opening' : b.chapters[c].sections[s].$1),
                  onTap: () {
                    _go(pages.indexOf((c, s)), pages.length);
                    if (closeDrawer) Navigator.of(context).pop();
                  },
                ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = _book;
    if (b == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This book is not available.')),
      );
    }
    final pages = _pages(b);
    if (!_placed) {
      _placed = true;
      _page = _pageFor(b, widget.chapter, widget.header) ?? 0;
      if (widget.header.isNotEmpty) _anchor = widget.header;
    }
    if (_page >= pages.length) _page = pages.length - 1;
    final (c, s) = pages[_page];
    final chapter = b.chapters[c];
    final (sectionName, text) = chapter.sections[s];
    final wide = MediaQuery.sizeOf(context).width > 900;
    _scrollToAnchor();
    final t = Theme.of(context).textTheme;

    final page = ListView(
      // A new list per page, so each page starts at the top.
      key: ValueKey(_page),
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
      children: [
        Text(chapter.name, style: t.labelLarge?.copyWith(color: Theme.of(context).colorScheme.primary)),
        if (sectionName.isNotEmpty) Text(sectionName, style: t.headlineSmall),
        const SizedBox(height: 16),
        MarkdownText(
          text,
          onLink: (target) => _follow(b, target),
          anchor: _anchor,
          anchorKey: _anchorKey,
          imageBuilder: (target, caption) => BookImage(target, caption),
        ),
      ],
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(_page + 1, pages.length),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(_page - 1, pages.length),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _go(_page + 1, pages.length),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _go(_page - 1, pages.length),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          key: _scaffold,
          appBar: AppBar(
            title: Text(b.name, overflow: TextOverflow.ellipsis),
            actions: [
              IconButton(
                tooltip: 'Image source',
                icon: const Icon(Icons.image_outlined),
                onPressed: () => editImageSource(context),
              ),
              if (!wide)
                IconButton(
                  tooltip: 'Contents',
                  icon: const Icon(Icons.toc),
                  onPressed: () => _scaffold.currentState?.openEndDrawer(),
                ),
            ],
          ),
          endDrawer: wide ? null : Drawer(child: SafeArea(child: _toc(b, pages, closeDrawer: true))),
          body: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 320, child: _toc(b, pages)),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 820), child: page),
                      ),
                    ),
                  ],
                )
              : page,
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Previous page',
                    icon: const Icon(Icons.chevron_left),
                    onPressed: _page > 0 ? () => _go(_page - 1, pages.length) : null,
                  ),
                  Expanded(
                    child: Text(
                      'Page ${_page + 1} of ${pages.length}',
                      textAlign: TextAlign.center,
                      style: t.bodySmall,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next page',
                    icon: const Icon(Icons.chevron_right),
                    onPressed: _page < pages.length - 1 ? () => _go(_page + 1, pages.length) : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
