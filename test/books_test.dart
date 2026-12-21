import 'dart:convert';
import 'dart:io';

import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/fivetools_import.dart';
import 'package:dnd_sheet/data/storage.dart';
import 'package:dnd_sheet/ui/book_images.dart';
import 'package:dnd_sheet/ui/books_screen.dart';
import 'package:dnd_sheet/ui/srd_book.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _book = {
  'bookData': [
    {
      'id': 'TB',
      'source': 'TB',
      'data': [
        {
          'type': 'section',
          'name': 'Chapter 1: Basics',
          'entries': [
            'Welcome to the book.',
            {
              'type': 'section',
              'name': 'Dice',
              'entries': ['Roll a {@dice d20}.'],
            },
            {
              'type': 'section',
              'name': 'Turns',
              'entries': ['Take turns.'],
            },
            {
              'type': 'section',
              'name': 'Links',
              'entries': ['Cast {@spell Fireball|XPHB} or read {@book about slots|TB|1|Spell Slots}.'],
            },
          ],
        },
        {
          'type': 'section',
          'name': 'Chapter 2: Magic',
          'entries': [
            {
              'type': 'entries',
              'name': 'Spell Slots',
              'entries': ['Slots refresh after a Long Rest.'],
            },
            {
              'type': 'image',
              'imageType': 'map',
              'href': {'type': 'internal', 'path': 'book/TB/tower.png'},
              'title': 'The {@b Wizard} Tower',
              'credit': 'Someone',
            },
          ],
        },
      ],
    },
  ],
};

void main() {
  test('book text becomes chapters and pages', () {
    final pack = (FiveToolsImporter()..addFile('book-tb.json', _book)).build(id: 'x', name: 'x');
    final b = pack.books.single;
    expect(b.chapters.map((c) => c.name), ['Chapter 1: Basics', 'Chapter 2: Magic']);
    expect(b.chapters.first.sections.map((s) => s.$1), ['', 'Dice', 'Turns', 'Links']);
    expect(b.chapters.first.sections[1].$2, contains('d20'));
    expect(AppState.wantedDataFile('book/book-xphb.json'), isTrue);
  });

  for (final size in const [Size(1400, 900), Size(420, 860)]) {
    testWidgets('reader flips pages and jumps from the contents (${size.width.toInt()} wide)', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);
      final pack = (FiveToolsImporter()..addFile('book-tb.json', _book)).build(id: 'x', name: 'x');
      final state = AppState(Storage(Directory.systemTemp.createTempSync('bk')), srd, [pack], []);
      await tester.pumpWidget(
        MaterialApp(
          builder: (c, child) => AppScope(state: state, child: child!),
          home: const BooksScreen(),
        ),
      );
      await tester.tap(find.text('TB'));
      await tester.pumpAndSettle();
      expect(find.text('Page 1 of 5'), findsOneWidget);
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Roll a d20'), findsOneWidget);
      if (size.width < 900) {
        await tester.tap(find.byTooltip('Contents'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Chapter 2: Magic'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spell Slots'));
      await tester.pumpAndSettle();
      expect(find.text('Page 5 of 5'), findsOneWidget);
      expect(find.textContaining('Long Rest'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('links in book text open entries and jump to sections', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);
    final pack = (FiveToolsImporter()..addFile('book-tb.json', _book)).build(id: 'x', name: 'x');
    expect(pack.books.single.chapters.first.sections[3].$2, contains('[Fireball](fst:spell/Fireball/XPHB)'));
    final state = AppState(Storage(Directory.systemTemp.createTempSync('bk')), srd, [pack], []);
    await tester.pumpWidget(
      MaterialApp(
        builder: (c, child) => AppScope(state: state, child: child!),
        home: const BookReaderScreen(bookId: 'tb|book', chapter: 0, header: 'Links'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Page 4 of 5'), findsOneWidget);
    await tester.tapOnText(find.textRange.ofSubstring('Fireball'));
    await tester.pumpAndSettle();
    expect(find.textContaining('8d6'), findsWidgets);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tapOnText(find.textRange.ofSubstring('about slots'));
    await tester.pumpAndSettle();
    expect(find.text('Page 5 of 5'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('book images and maps show from the image source', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);
    final pack = (FiveToolsImporter()..addFile('book-tb.json', _book)).build(id: 'x', name: 'x');
    expect(
      pack.books.single.chapters[1].sections.last.$2,
      contains('![Map: The Wizard Tower || Someone](img:book%2FTB%2Ftower.png/0)'),
    );
    final images = Directory.systemTemp.createTempSync('img');
    // A 1x1 PNG at <source>/img/book/TB/tower.png.
    File('${images.path}/img/book/TB/tower.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
        ),
      );
    final state = AppState(Storage(Directory.systemTemp.createTempSync('bk')), srd, [pack], []);
    await tester.pumpWidget(
      MaterialApp(
        builder: (c, child) => AppScope(state: state, child: child!),
        home: const BookReaderScreen(bookId: 'tb|book', chapter: 1),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('set an image source'), findsOneWidget);
    expect(find.textContaining('Map: The Wizard Tower'), findsOneWidget);
    expect(find.textContaining('Art: Someone'), findsOneWidget);
    state.setImageSource(images.path);
    await tester.pumpAndSettle();
    expect(find.textContaining('set an image source'), findsNothing);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('a GitHub images repository becomes the image source', () {
    final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);
    final state = AppState(Storage(Directory.systemTemp.createTempSync('bk')), srd, [], []);
    state.setImageSource('https://github.com/5etools-mirror-2/5etools-img');
    expect(state.imageSource, 'https://raw.githubusercontent.com/5etools-mirror-2/5etools-img/HEAD');
    expect(
      resolveBookImage('book/XPHB/a b.webp', state.imageSource).toString(),
      'https://raw.githubusercontent.com/5etools-mirror-2/5etools-img/HEAD/book/XPHB/a%20b.webp',
    );
    state.setImageSource('/home/me/img');
    expect(state.imageSource, '/home/me/img');
  });

  testWidgets('links open other books and adventures at the linked heading', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);
    final pack =
        (FiveToolsImporter()
              ..addFile('book-tb.json', _book)
              ..addFile('adventure-ta.json', {
                'adventureData': [
                  {
                    'id': 'TA',
                    'source': 'TA',
                    'data': [
                      {
                        'type': 'section',
                        'name': 'Part 1',
                        'entries': [
                          'Start here.',
                          {
                            'type': 'entries',
                            'name': 'The Cave',
                            'entries': [
                              for (var i = 0; i < 60; i++) 'Filler paragraph $i.',
                              {
                                'type': 'entries',
                                'name': 'Deep Pool',
                                'entries': ['The water is cold.'],
                              },
                            ],
                          },
                        ],
                      },
                    ],
                  },
                ],
              })
              ..addFile('book-tc.json', {
                'data': [
                  {
                    'type': 'section',
                    'name': 'Intro',
                    'entries': ['See {@adventure the pool|TA|0|Deep Pool} or {@book dice|TB|0|Dice}.'],
                  },
                ],
              }))
            .build(id: 'x', name: 'x');
    expect(pack.books.where((b) => b.adventure).map((b) => b.id), ['ta|book']);
    final state = AppState(Storage(Directory.systemTemp.createTempSync('bk')), srd, [pack], []);
    await tester.pumpWidget(
      MaterialApp(
        builder: (c, child) => AppScope(state: state, child: child!),
        home: const BooksScreen(),
      ),
    );
    expect(find.text('Rulebooks (2)'), findsOneWidget);
    expect(find.text('Adventures (1)'), findsOneWidget);
    expect(find.text('Accessories (0)'), findsOneWidget);
    await tester.tap(find.text('TC'));
    await tester.pumpAndSettle();
    await tester.tapOnText(find.textRange.ofSubstring('the pool'));
    await tester.pumpAndSettle();
    // The adventure opened on The Cave, scrolled down to Deep Pool.
    expect(find.text('The Cave'), findsOneWidget);
    expect(find.textContaining('The water is cold.'), findsOneWidget);
    expect(tester.getTopLeft(find.textContaining('Deep Pool')).dy, lessThan(900));
    expect(tester.takeException(), isNull);
  });

  test('books are sorted into rulebooks, adventures and accessories', () async {
    final dir = Directory.systemTemp.createTempSync('cat');
    File('${dir.path}/books.json').writeAsStringSync(
      jsonEncode({
        'book': [
          {'id': 'TB', 'source': 'TB', 'name': 'Test Book', 'group': 'core'},
          {'id': 'SCR', 'source': 'SCR', 'name': 'Test Screen', 'group': 'screen'},
        ],
      }),
    );
    File('${dir.path}/adventures.json').writeAsStringSync(
      jsonEncode({
        'adventure': [
          {'id': 'TA', 'source': 'TA', 'name': 'Test Adventure', 'group': 'supplement'},
        ],
      }),
    );
    Map<String, dynamic> book(String name) => {
      'data': [
        {
          'type': 'section',
          'name': name,
          'entries': ['Text.'],
        },
      ],
    };
    final files = {
      'book/book-tb.json': book('One'),
      'book/book-scr.json': book('Screen'),
      'adventure/adventure-ta.json': book('Start'),
    };
    files.forEach(
      (path, json) => (File('${dir.path}/$path')..createSync(recursive: true)).writeAsStringSync(jsonEncode(json)),
    );
    final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);
    final state = AppState(Storage(Directory.systemTemp.createTempSync('bk')), srd, [], []);
    final pending = await state.readFiveTools(await AppState.findDataFiles(dir.path));
    expect(
      {for (final b in pending.pack.books) b.source: b.category},
      {'TB': 'rules', 'SCR': 'accessory', 'TA': 'adventure'},
    );
    expect(pending.pack.bookNames['SCR'], 'Test Screen');
  });

  testWidgets('the SRD is a book while no books are imported', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);
    final book = srdBook(srd);
    expect(book.chapters.map((c) => c.name), containsAll(['Playing the Game', 'Classes', 'Spells', 'Conditions']));
    final state = AppState(Storage(Directory.systemTemp.createTempSync('bk')), srd, [], []);
    await tester.pumpWidget(
      MaterialApp(
        builder: (c, child) => AppScope(state: state, child: child!),
        home: const BooksScreen(),
      ),
    );
    expect(find.text('Rulebooks (1)'), findsOneWidget);
    await tester.tap(find.text('System Reference Document 5.2.1'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Spells'));
    await tester.tap(find.text('Spells'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('F'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('F'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Fireball'), findsWidgets);
    expect(tester.takeException(), isNull);

    // Once a book is imported, it replaces the SRD in the list.
    final pack = (FiveToolsImporter()..addFile('book-tb.json', _book)).build(id: 'x', name: 'x');
    final withBook = AppState(Storage(Directory.systemTemp.createTempSync('bk')), srd, [pack], []);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        builder: (c, child) => AppScope(state: withBook, child: child!),
        home: const BooksScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('System Reference Document 5.2.1'), findsNothing);
  });
}
