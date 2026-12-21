import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../data/compendium.dart';
import 'book_images.dart';
import 'links.dart';
import 'widgets.dart';

/// The full text of imported books.
class BooksScreen extends StatelessWidget {
  const BooksScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final books = AppScope.of(context).data.books;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Books'),
        actions: [
          IconButton(
            tooltip: 'Image source',
            icon: const Icon(Icons.image_outlined),
            onPressed: () => editImageSource(context),
          ),
        ],
      ),
      body: books.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'No book text yet. Import the "book" folder (book/book-*.json) from external sources on the '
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
                      leading: const Icon(Icons.menu_book),
                      title: Text(b.name),
                      subtitle: Text('${b.source} · ${b.chapters.length} chapters'),
                      onTap: () =>
                          Navigator.of(context)
                              .push(MaterialPageRoute<void>(builder: (_) => BookReaderScreen(bookId: b.id))),
                    ),
                  ),
              ],
            ),
    );
  }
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

  /// The page for a chapter index and section name (the chapter's first
  /// page when the section isn't found).
  int? _pageFor(BookDef b, int? chapter, String header) {
    if (chapter == null || chapter < 0 || chapter >= b.chapters.length) return null;
    final pages = _pages(b);
    final sections = b.chapters[chapter].sections;
    var s = header.isEmpty ? 0 : sections.indexWhere((x) => x.$1.toLowerCase() == header.toLowerCase());
    if (s < 0) {
      // The header may be a sub-heading inside a section's text.
      s = sections.indexWhere((x) => x.$2.toLowerCase().contains(header.toLowerCase()));
    }
    return pages.indexOf((chapter, s < 0 ? 0 : s));
  }

  void _follow(BookDef current, String target) => openReference(
    context,
    target,
    onBook: (bookId, chapter, header) {
      if (bookId == current.id) {
        final page = _pageFor(current, chapter, header);
        if (page != null) setState(() => _page = page);
        return;
      }
      final exists = AppScope.of(context).data.books.any((b) => b.id == bookId);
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
    for (final b in AppScope.of(context).data.books) {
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
    }
    if (_page >= pages.length) _page = pages.length - 1;
    final (c, s) = pages[_page];
    final chapter = b.chapters[c];
    final (sectionName, text) = chapter.sections[s];
    final wide = MediaQuery.sizeOf(context).width > 900;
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
