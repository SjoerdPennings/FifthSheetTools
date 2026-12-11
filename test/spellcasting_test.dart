import 'dart:convert';
import 'dart:io';

import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/fivetools_import.dart';
import 'package:dnd_sheet/data/storage.dart';
import 'package:dnd_sheet/models/character.dart';
import 'package:dnd_sheet/models/rules.dart';
import 'package:dnd_sheet/ui/sheet_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);
  final data = Compendium([srd]);
  ClassLevel cls(String name, int level) =>
      ClassLevel(ref: data.classes.firstWhere((c) => c.name == name).ref, level: level);

  test('2024 multiclass slots: half casters round up, third casters round down', () {
    expect(casterLevel([('half', 3), ('full', 3)]), 5);
    expect(casterLevel([('half', 1)]), 1); // a level 1 Paladin has slots
    expect(spellSlots(casterLevel([('half', 1)])).first, 2);
    expect(casterLevel([('third', 4)]), 2); // Eldritch Knight 4: three 1st-level slots
    expect(spellSlots(2).first, 3);
    expect(casterLevel([('third', 4), ('full', 1)]), 2);
    expect(casterLevel([('pact', 5), ('full', 2)]), 2); // Pact Magic stays separate
  });

  test('SRD classes: prepared, known and spellbook casters', () {
    Caster of(String name, int level, {Map<String, int>? scores}) {
      final c = Character(id: 'x', classes: [cls(name, level)], baseScores: scores);
      return CharacterStats(c, data).casters.single;
    }

    final cleric = of('Cleric', 1);
    expect((cleric.def.style, cleric.cantripMax, cleric.preparedMax), ('prepared', 3, 4));
    final wizard = of('Wizard', 3);
    expect((wizard.def.style, wizard.spellbookSize, wizard.preparedMax), ('spellbook', 10, 6));
    expect(wizard.maxSpellLevel, 2);
    final sorc = of('Sorcerer', 1);
    expect(sorc.def.style, 'known');
    expect(sorc.changeRule, contains('gain a level'));
    final paladin = of('Paladin', 5);
    expect((paladin.maxSpellLevel, paladin.preparedMax), (2, 6));
    expect(paladin.changeRule, contains('replace one'));
    final warlock = of('Warlock', 5);
    expect((warlock.def.type, warlock.maxSpellLevel), ('pact', 3));
  });

  test('2014-style prepared counts come from the formula, subclass casters work', () {
    final importer = FiveToolsImporter()
      ..addFile('cleric.json', {
        'class': [
          {
            'name': 'Cleric',
            'source': 'PHB',
            'casterProgression': 'full',
            'spellcastingAbility': 'wis',
            'preparedSpells': r'<$level$> + <$wis_mod$>',
            'preparedSpellsChange': 'restLong',
            'cantripProgression': [3, 3, 3, 4],
          },
          {
            'name': 'Fighter',
            'source': 'XPHB',
            'hd': {'faces': 10},
          },
        ],
        'subclass': [
          {
            'name': 'Eldritch Knight',
            'shortName': 'Eldritch Knight',
            'source': 'XPHB',
            'className': 'Fighter',
            'classSource': 'XPHB',
            'casterProgression': '1/3',
            'spellcastingAbility': 'int',
            'preparedSpellsChange': 'level',
            'preparedSpellsProgression': [0, 0, 3, 4, 4],
            'cantripProgression': [0, 0, 2, 2, 2],
          },
        ],
      });
    final d = Compendium([SourcePack.fromJson(importer.build(id: 'x', name: 'x').toJson())]);
    final cleric = CharacterStats(
      Character(
        id: 'c',
        classes: [ClassLevel(ref: d.classById('cleric|phb')!.ref, level: 3)],
        baseScores: {'wis': 16},
      ),
      d,
    ).casters.single;
    expect(cleric.preparedMax, 6); // 3 + Wis 3
    final fighter = d.classById('fighter|xphb')!;
    final ek = d.subclassesFor(fighter.id).single;
    final stats = CharacterStats(
      Character(
        id: 'f',
        classes: [ClassLevel(ref: fighter.ref, level: 4, subclass: ek.ref)],
      ),
      d,
    );
    final caster = stats.casters.single;
    expect(
      (caster.name, caster.spellList, caster.def.style, caster.preparedMax),
      ('Eldritch Knight', 'Wizard', 'known', 4),
    );
    expect(stats.slots.first, 3);
  });

  testWidgets('spells tab shows one section per casting class', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState(Storage(Directory.systemTemp.createTempSync('sp')), srd, [], []);
    final c = Character(id: 'm', name: 'Multi', classes: [cls('Cleric', 3), cls('Warlock', 2)])
      ..spells.add(KnownSpell(ref: data.spells.firstWhere((s) => s.name == 'Bless').ref, level: 1))
      ..spells.add(KnownSpell(ref: data.spells.firstWhere((s) => s.name == 'Hex').ref, level: 1));
    state.addCharacter(c);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => AppScope(state: state, child: child!),
        home: SheetScreen(characterId: c.id, initialTab: 4),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('CLERIC SPELLS · LEVEL 3'), findsOneWidget);
    expect(find.text('WARLOCK SPELLS · LEVEL 2'), findsOneWidget);
    expect(find.text('Prepared 1 / 6'), findsOneWidget); // Bless went to the Cleric
    expect(find.text('Known 1 / 3'), findsOneWidget); // Hex went to the Warlock
    expect(find.text('Pact (1st level)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
