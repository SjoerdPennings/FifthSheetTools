import 'dart:convert';
import 'dart:io';

import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/fivetools_import.dart';
import 'package:dnd_sheet/data/storage.dart';
import 'package:dnd_sheet/ui/books_screen.dart';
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
            {'type': 'section', 'name': 'Dice', 'entries': ['Roll a {@dice d20}.']},
            {'type': 'section', 'name': 'Turns', 'entries': ['Take turns.']},
          ],
        },
        {
          'type': 'section',
          'name': 'Chapter 2: Magic',
          'entries': [
            {'type': 'entries', 'name': 'Spell Slots', 'entries': ['Slots refresh after a Long Rest.']},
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
    expect(b.chapters.first.sections.map((s) => s.$1), ['', 'Dice', 'Turns']);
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
      await tester.pumpWidget(MaterialApp(
        builder: (c, child) => AppScope(state: state, child: child!),
        home: const BooksScreen(),
      ));
      await tester.tap(find.text('TB'));
      await tester.pumpAndSettle();
      expect(find.text('Page 1 of 4'), findsOneWidget);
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
      expect(find.text('Page 4 of 4'), findsOneWidget);
      expect(find.textContaining('Long Rest'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
