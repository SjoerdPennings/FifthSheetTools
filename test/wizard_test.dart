import 'dart:convert';
import 'dart:io';

import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/storage.dart';
import 'package:dnd_sheet/models/character.dart';
import 'package:dnd_sheet/models/equipment.dart';
import 'package:dnd_sheet/ui/wizard_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);

  test('starting equipment text becomes items and coins', () {
    final data = Compendium([srd]);
    final opts = parseEquipment(
      "Choose A or B: (A) Greataxe, 4 Handaxes, Explorer's Pack, and 15 GP; or (B) 75 GP",
      data,
    );
    expect(opts.map((o) => o.letter), ['A', 'B']);
    final a = opts.first;
    expect(a.items.map((i) => '${i.quantity} ${i.name} ${i.ref != null}'), [
      '1 Greataxe true',
      '4 Handaxe true',
      "1 Explorer's Pack true",
    ]);
    expect(a.coins, {'gp': 15});
    expect(opts.last.coins, {'gp': 75});
    final book = parseEquipment('(A) Book (prayers), 8 GP; or (B) 50 GP', data).first.items.first;
    expect(book.name, 'Book');
    expect(book.notes, 'prayers');
  });

  test('"of your choice" items become choices', () {
    final data = Compendium([srd]);
    final a = parseEquipment(
      "Choose A or B: (A) Leather Armor, 2 Daggers, Musical Instrument of your choice, Entertainer's Pack, and 19 GP; or (B) 90 GP",
      data,
    ).first;
    expect(a.choices.single.label, 'Musical Instrument of your choice');
    final names = a.choices.single.options(data).map((i) => i.name).toList();
    expect(names, containsAll(['Lute', 'Flute', 'Viol']));
    expect(names.where((n) => n.toLowerCase().contains('lute') && !n.toLowerCase().contains('flute')).length, 1);
    final focus = parseEquipment('(A) Arcane Focus (crystal), Holy Symbol; or (B) 5 GP', data).first;
    expect(focus.items.single.name, 'Crystal');
    expect(focus.choices.single.options(data), isNotEmpty);
    final shared = parseEquipment('Pouch, Robe. Choose (a) prayer book; or (b) 10 GP', data);
    expect(shared.map((o) => o.letter), ['A', 'B']);
    expect(shared.last.items.map((i) => i.name), ['Pouch', 'Robe']);
    expect(shared.last.coins, {'gp': 10});
  });

  testWidgets('a bard picks a musical instrument', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState(Storage(Directory.systemTemp.createTempSync('wiz')), srd, [], []);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => AppScope(state: state, child: child!),
        home: const WizardScreen(),
      ),
    );
    Future<void> choose(String name) async {
      await tester.enterText(find.byType(TextField).first, name);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, name).first);
      await tester.pumpAndSettle();
    }

    Future<void> next() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Next'));
      await tester.pumpAndSettle();
    }

    await choose('Bard');
    await next();
    await choose('Criminal');
    await next();
    await choose('Human');
    await next();
    await tester.tap(find.textContaining('Suggest for'));
    await tester.pumpAndSettle();
    await next();
    for (final s in ['Acrobatics', 'Athletics', 'History']) {
      await tester.tap(find.text(s));
      await tester.pumpAndSettle();
    }
    await next();
    await tester.tap(find.text('Option A').first);
    await tester.pumpAndSettle();
    expect(find.text('Choose: Musical Instrument of your choice.'), findsOneWidget);
    await tester.tap(find.text('Choose…'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Lute'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Choose Lute'));
    await tester.pumpAndSettle();
    expect(find.text('Lute'), findsOneWidget);
    await next(); // spells
    await next(); // details
    await tester.tap(find.text('Create character'));
    await tester.pumpAndSettle();
    expect(state.characters.single.inventory.map((i) => i.name), contains('Lute'));
  });

  for (final size in const [Size(1400, 1000), Size(430, 900)]) {
    testWidgets('wizard creates a wizard at ${size.width.toInt()} wide', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final state = AppState(Storage(Directory.systemTemp.createTempSync('wiz')), srd, [], []);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => AppScope(state: state, child: child!),
          home: const WizardScreen(),
        ),
      );
      Future<void> tapText(String t) async {
        await tester.ensureVisible(find.text(t).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text(t).first);
        await tester.pumpAndSettle();
      }

      Future<void> choose(String name) async {
        await tester.enterText(find.byType(TextField).first, name);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, name).first);
        await tester.pumpAndSettle();
      }

      Future<void> next() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Next'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await choose('Wizard');
      await next();
      await choose('Sage');
      await next();
      await choose('Elf');
      await next();
      await tapText('Suggest for a Wizard');
      await next();
      await tapText('Insight');
      await tapText('Investigation');
      await next();
      // Equipment: take option A of the class package.
      await tapText('Option A');
      await next();
      // Spells: pick a cantrip.
      await tapText('Fire Bolt');
      await next();
      await tester.enterText(find.widgetWithText(TextField, 'Character name'), 'Mira');
      await tester.pump();
      await tapText('Create character');

      final c = state.characters.single;
      expect(c.name, 'Mira');
      expect(c.classes.single.ref.name, 'Wizard');
      expect(c.score('int'), 15 + 2); // Sage: +2 Intelligence by default
      expect(c.skillProficiencies, containsAll(['arcana', 'history', 'insight', 'investigation']));
      expect(c.inventory.map((i) => i.name), contains('Spellbook'));
      expect(c.spells.map((s) => s.ref.name), contains('Fire Bolt'));
      expect(c.currentHp, CharacterStats(c, state.data).maxHp);
      expect(find.text('Armor Class'), findsOneWidget); // landed on the sheet
    });
  }
}
