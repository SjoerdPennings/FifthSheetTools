import 'dart:convert';
import 'dart:io';

import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/fivetools_import.dart';
import 'package:dnd_sheet/data/foundry_export.dart';
import 'package:dnd_sheet/models/character.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);
  final imported = FiveToolsImporter()
    ..addFile('spells.json', {
      'spell': [
        {
          'name': "Mordenkainen's Sword",
          'source': 'XPHB',
          'level': 7,
          'school': 'V',
          'entries': ['SECRET BOOK TEXT'],
        },
      ],
    });
  final data = Compendium([srd, SourcePack.fromJson(imported.build(id: 'x', name: 'x').toJson())]);
  T find<T extends Entry>(List<T> l, String name) => l.firstWhere((e) => e.name == name && e.source == 'SRD5.2');

  test('a character becomes a dnd5e actor with Plutonium-tagged items', () {
    final wizard = find(data.classes, 'Wizard');
    final c =
        Character(
            id: 'w',
            name: 'Mira',
            classes: [ClassLevel(ref: wizard.ref, level: 3)],
          )
          ..species = find(data.species, 'Elf').ref
          ..background = find(data.backgrounds, 'Sage').ref
          ..baseScores['int'] = 16
          ..skillProficiencies.addAll(['arcana', 'history'])
          ..expertise.add('arcana')
          ..currency['gp'] = 12
          ..currentHp = 14
          ..spells.add(KnownSpell(ref: find(data.spells, 'Fire Bolt').ref, level: 0))
          ..spells.add(KnownSpell(ref: data.spellById("mordenkainen's sword|xphb")!.ref, level: 7))
          ..inventory.add(
            InventoryItem(name: 'Dagger', ref: find(data.items, 'Dagger').ref, quantity: 2, equipped: true),
          );

    final json = FoundryExporter(data, c).toJson();
    final actor = jsonDecode(json) as Map<String, dynamic>;
    expect(actor['type'], 'character');
    final system = actor['system'] as Map;
    expect(system['abilities']['int']['value'], 16);
    expect(system['abilities']['int']['proficient'], 1); // Wizard save
    expect(system['skills']['arc']['value'], 2);
    expect(system['skills']['his']['value'], 1);
    expect(system['currency']['gp'], 12);
    expect(system['attributes']['hp']['value'], 14);

    final items = (actor['items'] as List).cast<Map<String, dynamic>>();
    Map<String, dynamic> item(String name) => items.firstWhere((i) => i['name'] == name);
    expect(item('Wizard')['type'], 'class');
    expect(item('Wizard')['system']['levels'], 3);
    expect(item('Wizard')['system']['spellcasting']['progression'], 'full');
    expect(item('Fire Bolt')['system']['school'], 'evo');
    expect(item('Fire Bolt')['flags']['plutonium']['hash'], 'fire%20bolt_srd5.2');
    expect(item("Mordenkainen's Sword")['flags']['plutonium']['hash'], "mordenkainen's%20sword_xphb");
    expect(item('Dagger')['type'], 'weapon');
    expect(item('Dagger')['system']['damage']['base']['denomination'], 4);
    expect(item('Dagger')['system']['properties'], containsAll(['fin', 'lgt', 'thr']));
    expect(system['details']['race'], item('Elf')['_id']);
    expect(system['details']['background'], item('Sage')['_id']);
    // SRD text is included; text from imported books is not.
    expect((item('Fire Bolt')['system']['description']['value'] as String), contains('<p>'));
    expect(json, isNot(contains('SECRET BOOK TEXT')));
    expect(items.every((i) => (i['_id'] as String).length == 16), isTrue);
    // Foundry rejects imports whose documents lack a core version.
    expect(actor['_stats']['coreVersion'], isNotEmpty);
    // Without a size, Foundry 14's token migration breaks the prototype token.
    expect(actor['prototypeToken']['depth'], 1);
    expect(items.every((i) => i['_stats']?['coreVersion'] != null), isTrue);
  });
}
