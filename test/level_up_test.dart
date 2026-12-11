import 'dart:convert';
import 'dart:io';

import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/storage.dart';
import 'package:dnd_sheet/models/character.dart';
import 'package:dnd_sheet/ui/level_up_screen.dart';
import 'package:dnd_sheet/ui/sheet_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);

  test('feat ability increases are read from the text', () {
    final data = Compendium([srd]);
    expect(featAbilityIncrease(data.featByName('Grappler')!)!.$1, ['str', 'dex']);
    expect(featAbilityIncrease(data.featByName('Boon of Fate')!)!.$2, 30);
    expect(featAbilityIncrease(data.featByName('Alert')!), isNull);
  });

  Future<AppState> pump(
    WidgetTester tester,
    Character Function(Compendium) make, {
    Size size = const Size(1400, 1000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState(Storage(Directory.systemTemp.createTempSync('lvl')), srd, [], []);
    final c = make(state.data);
    state.addCharacter(c);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => AppScope(state: state, child: child!),
        home: SheetScreen(characterId: c.id),
      ),
    );
    return state;
  }

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  ClassLevel cls(Compendium d, String name, int level) =>
      ClassLevel(ref: d.classes.firstWhere((c) => c.name == name).ref, level: level);

  testWidgets('fighter 3 -> 4 takes an Ability Score Improvement', (tester) async {
    final state = await pump(
      tester,
      (d) => Character(id: 'f', name: 'Bruna', classes: [cls(d, 'Fighter', 3)])..baseScores['str'] = 16,
    );
    await tester.tap(find.text('Level up to 4'));
    await tester.pumpAndSettle();
    await next(tester); // class: Fighter preselected
    await next(tester); // hit points: fixed value
    expect(find.text('Spend 2 points: +2 to one ability or +1 to two.'), findsOneWidget);
    await tester.tap(find.descendant(of: find.widgetWithText(Row, 'Strength 16'), matching: find.byIcon(Icons.add)));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.widgetWithText(Row, 'Strength 16'), matching: find.byIcon(Icons.add)));
    await tester.pumpAndSettle();
    await next(tester);
    expect(find.textContaining('Strength 16 → 18'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Level up'));
    await tester.pumpAndSettle();
    final c = state.characters.single;
    expect(c.totalLevel, 4);
    expect(c.score('str'), 18);
    expect(c.feats.map((f) => f.name), contains('Ability Score Improvement'));
    expect(find.text('Level up to 5'), findsOneWidget);
  });

  testWidgets('wizard 2 -> 3 picks a subclass and a spell, with a rolled HP', (tester) async {
    final state = await pump(
      tester,
      (d) => Character(id: 'w', name: 'Mira', classes: [cls(d, 'Wizard', 2)])..currentHp = 14,
      size: const Size(430, 900),
    );
    await tester.tap(find.byTooltip('Level up to 3'));
    await tester.pumpAndSettle();
    await next(tester);
    await tester.tap(find.text('Roll 1d6 +0'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Roll'));
    await tester.pumpAndSettle();
    await next(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Evoker'));
    await tester.pumpAndSettle();
    await next(tester);
    // Spells: one new prepared spell, now up to level 2.
    await tester.ensureVisible(find.widgetWithText(CheckboxListTile, 'Misty Step'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Misty Step'));
    await tester.pumpAndSettle();
    await next(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Level up'));
    await tester.pumpAndSettle();
    final c = state.characters.single;
    expect(c.classes.single.level, 3);
    expect(c.classes.single.subclass?.name, 'Evoker');
    expect(c.classes.single.hpRolls.length, 2); // level 2 average, level 3 rolled
    expect(c.spells.map((s) => s.ref.name), ['Misty Step']);
  });

  testWidgets('short rest spends a Hit Die', (tester) async {
    final state = await pump(
      tester,
      (d) => Character(id: 'r', name: 'Rest', classes: [cls(d, 'Fighter', 4)])..currentHp = 5,
    );
    await tester.tap(find.text('Short rest'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.widgetWithText(Row, 'Hit Dice to spend'), matching: find.byIcon(Icons.add)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Roll 1d10'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish short rest'));
    await tester.pumpAndSettle();
    final c = state.characters.single;
    expect(c.hitDiceUsed, 1);
    expect(c.currentHp, greaterThan(5));
  });
}
