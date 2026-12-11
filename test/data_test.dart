import 'dart:convert';
import 'dart:io';

import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/fivetools_import.dart';
import 'package:dnd_sheet/data/source_names.dart';
import 'package:dnd_sheet/models/character.dart';
import 'package:flutter_test/flutter_test.dart';

/// A tiny hand-written sample in the 5e.tools data shape.
final _sample = {
  'class': [
    {
      'name': 'Fighter',
      'source': 'XPHB',
      'hd': {'number': 1, 'faces': 10},
      'proficiency': ['str', 'con'],
      'startingProficiencies': {
        'skills': [
          {
            'choose': {
              'from': ['acrobatics', 'athletics'],
              'count': 2,
            },
          },
        ],
      },
      'classFeatures': [
        'Second Wind|Fighter|XPHB|1',
        {'classFeature': 'Fighter Subclass|Fighter|XPHB|3', 'gainSubclassFeature': true},
      ],
    },
  ],
  'classFeature': [
    {
      'name': 'Second Wind',
      'source': 'XPHB',
      'className': 'Fighter',
      'classSource': 'XPHB',
      'level': 1,
      'entries': ['Regain {@dice 1d10} hit points as a {@action Bonus Action|XPHB}.'],
    },
  ],
  'subclass': [
    {
      'name': 'Psi Warrior',
      'shortName': 'Psi Warrior',
      'source': 'XPHB',
      'className': 'Fighter',
      'classSource': 'XPHB',
    },
    {'name': 'Echo Knight', 'shortName': 'Echo Knight', 'source': 'EGW', 'className': 'Fighter', 'classSource': 'XPHB'},
  ],
  'subclassFeature': [
    {
      'name': 'Manifest Echo',
      'source': 'EGW',
      'className': 'Fighter',
      'classSource': 'XPHB',
      'subclassShortName': 'Echo Knight',
      'subclassSource': 'EGW',
      'level': 3,
      'entries': ['You can use a bonus action to magically manifest an echo.'],
    },
  ],
  'spell': [
    {
      'name': 'Fireball',
      'source': 'XPHB',
      'level': 3,
      'school': 'V',
      'time': [
        {'number': 1, 'unit': 'action'},
      ],
      'range': {
        'type': 'point',
        'distance': {'type': 'feet', 'amount': 150},
      },
      'components': {'v': true, 's': true, 'm': 'a ball of bat guano and sulfur'},
      'duration': [
        {'type': 'instant'},
      ],
      'entries': ['A bright streak flashes... {@damage 8d6} Fire damage.'],
    },
  ],
};

void main() {
  test('5e.tools files convert to the compendium format', () {
    final importer = FiveToolsImporter()..addFile('sample.json', _sample);
    final pack = importer.build(id: 'x', name: 'x');
    final fighter = pack.classes.single;
    expect(fighter.hitDie, 10);
    expect(fighter.saves, ['str', 'con']);
    expect(fighter.subclassLevel, 3);
    expect(fighter.features.first.text, contains('1d10'));
    expect(fighter.features.first.text, isNot(contains('{@')));
    expect(fighter.subclasses.map((s) => s.name), containsAll(['Psi Warrior', 'Echo Knight']));
    final fireball = pack.spells.single;
    expect(fireball.school, 'Evocation');
    expect(fireball.range, '150 feet');
    expect(fireball.components, contains('M (a ball'));
    expect(fireball.text, contains('8d6'));
  });

  test('keeping only some books leaves a hidden carrier for their subclasses', () {
    final importer = FiveToolsImporter()..addFile('sample.json', _sample);
    final full = importer.build(id: 'x', name: 'x');
    final egw = full.onlySources({'EGW'}, info: SourceInfo(id: 'egw', name: 'EGW'));
    expect(egw.spells, isEmpty);
    final carrier = egw.classes.single;
    expect(carrier.subclassOnly, isTrue);
    expect(carrier.subclasses.single.name, 'Echo Knight');

    // The carrier's subclass is offered for the SRD Fighter, which shares the name.
    final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);
    final data = Compendium([srd, SourcePack.fromJson(egw.toJson())]);
    expect(data.classes.where((c) => c.name == 'Fighter').length, 1);
    expect(data.subclassesFor('fighter|srd5.2').map((s) => s.name), contains('Echo Knight'));
  });

  test('exported characters hold references, not rules text', () {
    final importer = FiveToolsImporter()..addFile('sample.json', _sample);
    final pack = importer.build(id: 'x', name: 'x');
    final c = Character(id: 'abc', name: 'Test')
      ..classes.add(ClassLevel(ref: pack.classes.single.ref, level: 3))
      ..spells.add(KnownSpell(ref: pack.spells.single.ref, level: 3));
    final json = jsonEncode(c.toJson());
    expect(json, contains('Fireball'));
    expect(json, isNot(contains('bright streak')));
    expect(json, isNot(contains('Regain')));
    final back = Character.fromJson(jsonDecode(json));
    expect(back.classes.single.ref.id, 'fighter|xphb');
  });

  test('SRD sheet maths', () {
    final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);
    final data = Compendium([srd]);
    final wizard = data.classes.firstWhere((c) => c.name == 'Wizard');
    final c = Character(id: 'w', baseScores: {'str': 8, 'dex': 14, 'con': 13, 'int': 15, 'wis': 12, 'cha': 10})
      ..backgroundBonus = {'int': 2, 'con': 1}
      ..classes.add(ClassLevel(ref: wizard.ref, level: 5));
    final s = CharacterStats(c, data);
    expect(c.proficiency, 3);
    expect(s.spellSaveDc, 8 + 3 + 3);
    expect(s.slots.take(3), [4, 3, 2]);
    expect(s.maxHp, 6 + 2 + 4 * (4 + 2)); // d6, Con 14
    expect(s.missing, isEmpty);
  });

  test('source names and playtest detection', () {
    expect(sourceName('XPHB'), "Player's Handbook (2024)");
    expect(sourceName('ABC', {'ABC': 'A Book'}), 'A Book');
    expect(sourceName('UA2020SpellsAndMagicTattoos'), 'Unearthed Arcana 2020: Spells and Magic Tattoos');
    expect(sourceName('UAModernMagic'), 'Unearthed Arcana: Modern Magic');
    expect(isPlaytest('UA2021DraconicOptions'), isTrue);
    expect(isPlaytest('XUA2024PlayerHandbook'), isTrue);
    expect(isPlaytest('UA'), isTrue);
    expect(isPlaytest('XPHB'), isFalse);
  });

  test('partnered content is detected from the known list and from _meta', () {
    expect(sourceKind('TDCSR'), SourceKind.partnered);
    expect(sourceKind('XPHB'), SourceKind.official);
    expect(sourceKind('UAModernMagic'), SourceKind.playtest);
    final importer = FiveToolsImporter()
      ..addFile('brew.json', {
        '_meta': {
          'sources': [
            {'json': 'MyBrew', 'full': 'My Partnered Book', 'partnered': true},
          ],
        },
        'feat': [
          {
            'name': 'Lucky Star',
            'source': 'MyBrew',
            'entries': ['Shine.'],
          },
        ],
      });
    importer.build(id: 'x', name: 'x');
    expect(importer.metaNames['MyBrew'], 'My Partnered Book');
    expect(sourceKind('MyBrew', importer.metaPartnered), SourceKind.partnered);
  });

  test('2024 versions replace 2014 and SRD entries in choices', () {
    final importer = FiveToolsImporter()
      ..addFile('feats.json', {
        'feat': [
          {
            'name': 'Alert',
            'source': 'PHB',
            'reprintedAs': ['Alert|XPHB'],
            'entries': ['Old.'],
          },
          {
            'name': 'Alert',
            'source': 'XPHB',
            'entries': ['New.'],
          },
          {
            'name': 'Grappler',
            'source': 'XPHB',
            'entries': ['New.'],
          },
          {
            'name': 'Elven Accuracy',
            'source': 'XGE',
            'entries': ['Still fine.'],
          },
        ],
      });
    final pack = importer.build(id: 'x', name: 'x');
    expect(pack.superseded, {'alert|phb'});
    final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);
    final data = Compendium([srd, SourcePack.fromJson(pack.toJson())]);
    bool hidden(String id) => data.isSuperseded(data.featById(id)!);
    expect(hidden('alert|phb'), isTrue);
    expect(hidden('alert|xphb'), isFalse);
    expect(hidden('elven accuracy|xge'), isFalse);
    expect(hidden('grappler|srd5.2'), isTrue); // XPHB has the full version
    expect(data.featByName('Alert')!.source, 'XPHB');
  });

  test('reskins and sidekicks are flagged and hidden from class choices', () {
    final importer = FiveToolsImporter()
      ..addFile('classes.json', {
        'class': [
          {
            'name': 'Wizard',
            'source': 'XPHB',
            'hd': {'faces': 6},
          },
          {
            'name': 'Mage',
            'source': 'WoW',
            'reskinOf': ['Wizard|XPHB'],
            '_copy': {'name': 'Wizard', 'source': 'XPHB'},
          },
          {'name': 'Expert Sidekick', 'source': 'TCE', 'isSidekick': true},
        ],
      });
    final pack = SourcePack.fromJson(importer.build(id: 'x', name: 'x').toJson());
    final data = Compendium([pack]);
    final visible = data.classes.where((c) => data.classFilters.every((f) => f.$2(c))).map((c) => c.name);
    expect(visible, ['Wizard']);
    expect(data.classById('mage|wow')!.hitDie, 6);
  });
}
