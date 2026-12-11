/// Exports a character as a Foundry VTT actor (dnd5e system, tested against
/// the schema of dnd5e 6.x) that can be loaded with Foundry's own
/// "Import Data" on an actor.
///
/// Items carry Plutonium flags (page, source, hash) so the Plutonium module
/// can recognise them and supply the full rules from its own 5e.tools data.
/// Like the app's own character files, the export holds no text from
/// imported books: descriptions are included only for the bundled SRD.
library;

import 'dart:convert';
import 'dart:math';

import '../models/character.dart';
import '../models/rules.dart';
import 'compendium.dart';

const _skillCodes = {
  'acrobatics': 'acr',
  'animal handling': 'ani',
  'arcana': 'arc',
  'athletics': 'ath',
  'deception': 'dec',
  'history': 'his',
  'insight': 'ins',
  'intimidation': 'itm',
  'investigation': 'inv',
  'medicine': 'med',
  'nature': 'nat',
  'perception': 'prc',
  'performance': 'prf',
  'persuasion': 'per',
  'religion': 'rel',
  'sleight of hand': 'slt',
  'stealth': 'ste',
  'survival': 'sur',
};

const _schools = {
  'abjuration': 'abj',
  'conjuration': 'con',
  'divination': 'div',
  'enchantment': 'enc',
  'evocation': 'evo',
  'illusion': 'ill',
  'necromancy': 'nec',
  'transmutation': 'trs',
};

const _weaponProperties = {
  'finesse': 'fin',
  'light': 'lgt',
  'heavy': 'hvy',
  'two-handed': 'two',
  'versatile': 'ver',
  'thrown': 'thr',
  'ammunition': 'amm',
  'reach': 'rch',
  'loading': 'lod',
};

/// JavaScript's encodeURIComponent, which 5e.tools uses for its hashes.
String _jsEncode(String s) =>
    Uri.encodeComponent(s)
        .replaceAll('%21', '!')
        .replaceAll('%27', "'")
        .replaceAll('%28', '(')
        .replaceAll('%29', ')')
        .replaceAll('%2A', '*')
        .replaceAll('%7E', '~');

String _hash(String name, String source) => '${_jsEncode(name.toLowerCase())}_${_jsEncode(source.toLowerCase())}';

String _identifier(String name) =>
    name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');

/// The app's light markdown as simple HTML for Foundry descriptions.
String _html(String md) {
  final out = StringBuffer();
  for (final block in md.trim().split(RegExp(r'\n\s*\n'))) {
    final lines = block.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) continue;
    String inline(String s) =>
        const HtmlEscape(HtmlEscapeMode.element)
            .convert(s)
            .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => '<strong>${m[1]}</strong>');
    if (lines.every((l) => l.trimLeft().startsWith('- '))) {
      out.write('<ul>${lines.map((l) => '<li>${inline(l.trimLeft().substring(2))}</li>').join()}</ul>');
    } else if (lines.every((l) => l.trim().startsWith('|'))) {
      final rows = lines.where((l) => !RegExp(r'^\|?\s*:?-{2,}').hasMatch(l.trim()));
      out.write('<table>');
      for (final r in rows) {
        var t = r.trim();
        if (t.startsWith('|')) t = t.substring(1);
        if (t.endsWith('|')) t = t.substring(0, t.length - 1);
        out.write('<tr>${t.split('|').map((c) => '<td>${inline(c.trim())}</td>').join()}</tr>');
      }
      out.write('</table>');
    } else {
      out.write('<p>${lines.map(inline).join('<br>')}</p>');
    }
  }
  return out.toString();
}

class FoundryExporter {
  final Compendium data;
  final Character c;
  final _rng = Random.secure();
  FoundryExporter(this.data, this.c);

  late final CharacterStats s = CharacterStats(c, data);

  String _id() {
    const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    return List.generate(16, (_) => chars[_rng.nextInt(chars.length)]).join();
  }

  /// Descriptions only for the bundled SRD (CC-BY-4.0); imported books' text
  /// stays on this device.
  String _description(String source, String text) => source == 'SRD5.2' && text.isNotEmpty ? _html(text) : '';

  Map<String, dynamic> _flags(String page, String name, String source, [String? prop]) => {
    'plutonium': {'page': page, 'source': source, 'hash': _hash(name, source), 'propDroppable': ?prop},
    'dnd-sheet': {'name': name, 'source': source},
  };

  Map<String, dynamic> _item(
    String type,
    String name,
    Map<String, dynamic> system, {
    required Map<String, dynamic> flags,
    String? id,
  }) => {'_id': id ?? _id(), 'name': name, 'type': type, 'system': system, 'flags': flags, '_stats': _stats};

  /// Foundry refuses imported documents (and their embedded items) without
  /// a core version, and runs its data migrations for anything older. The
  /// export follows the Foundry 14 / dnd5e 6 data model, so it claims a v14
  /// build after the last token migration (14.357); older claims made
  /// Foundry's token "depth" migration fail.
  static const _stats = {'coreVersion': '14.360', 'systemId': 'dnd5e', 'systemVersion': '6.0.0'};

  Map<String, dynamic> _sourceField(String source) => {'book': source};

  // ---------------------------------------------------------------- Items

  List<Map<String, dynamic>> _classItems() {
    final out = <Map<String, dynamic>>[];
    for (final cl in c.classes) {
      final def = data.classById(cl.ref.id);
      final casting = def?.casting;
      final ident = _identifier(cl.ref.name);
      out.add(
        _item('class', cl.ref.name, {
          'identifier': ident,
          'levels': cl.level,
          'hd': {'denomination': 'd${def?.hitDie ?? 8}', 'spent': 0},
          'description': {'value': _description(cl.ref.source, def == null ? '' : _classText(def))},
          'source': _sourceField(cl.ref.source),
          if (casting != null) 'spellcasting': {'progression': casting.type, 'ability': casting.ability},
        }, flags: _flags('classes.html', cl.ref.name, cl.ref.source)),
      );
      final sub = cl.subclass;
      if (sub != null) {
        final subDef = data.subclass(cl.ref.id, sub.id);
        out.add(
          _item('subclass', sub.name, {
            'identifier': _identifier(sub.name),
            'classIdentifier': ident,
            'source': _sourceField(sub.source),
            if (subDef?.casting != null)
              'spellcasting': {'progression': subDef!.casting!.type, 'ability': subDef.casting!.ability},
          }, flags: _flags('classes.html', sub.name, sub.source)),
        );
      }
    }
    // The first class's hit dice spent are recorded on it.
    if (out.isNotEmpty && c.hitDiceUsed > 0) {
      (out.first['system'] as Map)['hd']['spent'] = c.hitDiceUsed.clamp(0, c.classes.first.level);
    }
    return out;
  }

  String _classText(ClassDef def) =>
      def.features.map((f) => '**${f.name}** (level ${f.levels.join(', ')})\n\n${f.text}').join('\n\n');

  /// Class, subclass and species features as feat items, so the sheet lists
  /// them even before Plutonium fills in anything.
  List<Map<String, dynamic>> _featureItems() {
    final out = <Map<String, dynamic>>[];
    for (final f in s.features) {
      if (f.origin == 'Feat') continue;
      final cls = data.classes.where((x) => x.name == f.origin).firstOrNull;
      final species = data.speciesById(c.species?.id);
      final source = cls?.source ?? (species?.name == f.origin ? species!.source : '');
      out.add(
        _item(
          'feat',
          f.name,
          {
            'type': {'value': species?.name == f.origin ? 'race' : 'class'},
            'requirements': f.level == null ? f.origin : '${f.origin} ${f.level}',
            'description': {'value': _description(source, f.text)},
            'source': _sourceField(source),
          },
          flags: {
            'dnd-sheet': {'origin': f.origin},
          },
        ),
      );
    }
    return out;
  }

  List<Map<String, dynamic>> _featItems() => [
    for (final f in c.feats)
      _item('feat', f.name, {
        'type': {'value': 'feat'},
        'description': {'value': _description(f.source, data.featById(f.id)?.text ?? '')},
        'source': _sourceField(f.source),
      }, flags: _flags('feats.html', data.featById(f.id)?.name ?? f.name, f.source)),
  ];

  List<Map<String, dynamic>> _spellItems() {
    final out = <Map<String, dynamic>>[];
    for (final k in c.spells) {
      final def = data.spellById(k.ref.id);
      final caster = s.casterById(s.casterOf(k));
      final book = caster?.def.style == 'spellbook';
      final prepared = k.alwaysPrepared
          ? 2
          : (k.level == 0 || !book || k.prepared)
          ? 1
          : 0;
      out.add(
        _item('spell', k.ref.name, {
          'level': k.level,
          'school': _schools[def?.school.toLowerCase()] ?? '',
          'method': caster?.def.type == 'pact' ? 'pact' : 'spell',
          'prepared': prepared,
          if (caster != null) 'sourceItem': 'class:${_identifier(caster.name)}',
          'description': {'value': _description(k.ref.source, def?.text ?? '')},
          'source': _sourceField(k.ref.source),
        }, flags: _flags('spells.html', k.ref.name, k.ref.source, 'spell')),
      );
    }
    return out;
  }

  List<Map<String, dynamic>> _inventoryItems() {
    final out = <Map<String, dynamic>>[];
    for (final i in c.inventory) {
      final def = data.itemById(i.ref?.id);
      final source = i.ref?.source ?? '';
      final common = <String, dynamic>{
        'quantity': i.quantity,
        'description': {
          'value': [
            _description(source, def?.text ?? ''),
            if (i.notes.isNotEmpty) '<p>${const HtmlEscape().convert(i.notes)}</p>',
          ].join(),
        },
        'source': _sourceField(source),
        if (def?.weight != null) 'weight': {'value': def!.weight, 'units': 'lb'},
        if (def?.cost != null) 'price': {'value': def!.cost, 'denomination': 'gp'},
      };
      final flags = i.ref == null ? <String, dynamic>{} : _flags('items.html', def?.name ?? i.name, source);
      final w = def?.weapon;
      final a = def?.armor;
      if (w != null) {
        final dice = RegExp(r'^(\d+)d(\d+)$').firstMatch(w.damage.trim());
        final range = RegExp(r'^(\d+)/(\d+)').firstMatch(w.range);
        out.add(
          _item('weapon', i.name, {
            ...common,
            'equipped': i.equipped,
            'proficient': 1,
            'type': {
              'value': '${w.martial ? 'martial' : 'simple'}${w.ranged ? 'R' : 'M'}',
              'baseItem': _identifier(def!.name).replaceAll('-', ''),
            },
            'damage': {
              'base': {
                if (dice != null) 'number': int.parse(dice[1]!),
                if (dice != null) 'denomination': int.parse(dice[2]!),
                if (dice == null && w.damage.isNotEmpty) 'custom': {'enabled': true, 'formula': w.damage},
                'types': [if (w.damageType.isNotEmpty) w.damageType.toLowerCase()],
              },
            },
            'properties': [
              for (final p in w.properties)
                ?_weaponProperties[p.split('(').first.trim().toLowerCase()],
            ],
            if (w.mastery.isNotEmpty) 'mastery': w.mastery.split(',').first.trim().toLowerCase(),
            if (range != null) 'range': {'value': int.parse(range[1]!), 'long': int.parse(range[2]!), 'units': 'ft'},
          }, flags: flags),
        );
      } else if (a != null) {
        out.add(
          _item('equipment', i.name, {
            ...common,
            'equipped': i.equipped,
            'proficient': 1,
            'type': {'value': a.type},
            'armor': {'value': a.ac, if (a.dexCap != null) 'dex': a.dexCap},
            if (a.strength != null) 'strength': a.strength,
            'properties': [if (a.stealthDisadvantage) 'stealthDisadvantage'],
          }, flags: flags),
        );
      } else {
        out.add(_item('loot', i.name, common, flags: flags));
      }
    }
    return out;
  }

  // ---------------------------------------------------------------- Actor

  Map<String, dynamic> toActor() {
    final species = data.speciesById(c.species?.id);
    final background = data.backgroundById(c.background?.id);
    final raceId = _id(), bgId = _id();
    final items = <Map<String, dynamic>>[
      ..._classItems(),
      if (c.species != null)
        _item(
          'race',
          c.species!.name,
          {
            'identifier': _identifier(c.species!.name),
            'description': {'value': _description(c.species!.source, species?.text ?? '')},
            'source': _sourceField(c.species!.source),
            'movement': {'walk': species?.speed ?? 30, 'units': 'ft'},
            if ((species?.darkvision ?? 0) > 0) 'senses': {'darkvision': species!.darkvision, 'units': 'ft'},
          },
          id: raceId,
          flags: _flags('races.html', c.species!.name, c.species!.source, 'race'),
        ),
      if (c.background != null)
        _item(
          'background',
          c.background!.name,
          {
            'identifier': _identifier(c.background!.name),
            'description': {'value': _description(c.background!.source, background?.text ?? '')},
            'source': _sourceField(c.background!.source),
          },
          id: bgId,
          flags: _flags('backgrounds.html', c.background!.name, c.background!.source, 'background'),
        ),
      ..._featItems(),
      ..._featureItems(),
      ..._spellItems(),
      ..._inventoryItems(),
    ];

    final saves = s.saveProficiencies;
    final slots = s.slots;
    final (pactCount, _) = s.pact;
    final names = c.classes.map((x) => x.ref.name.toLowerCase()).toSet();
    final acCalc = s.armor != null
        ? 'default'
        : names.contains('barbarian')
        ? 'unarmoredBarb'
        : names.contains('monk')
        ? 'unarmoredMonk'
        : 'default';

    final size = (species?.size ?? 'Medium').toLowerCase();
    final num tokenSize = size.startsWith('large') ? 2 : (size.startsWith('huge') ? 3 : 1);
    return {
      'name': c.name.isEmpty ? 'Unnamed' : c.name,
      'type': 'character',
      'img': 'icons/svg/mystery-man.svg',
      'system': {
        'abilities': {
          for (final a in abilities) a: {'value': c.score(a), 'proficient': saves.contains(a) ? 1 : 0},
        },
        'skills': {
          for (final e in _skillCodes.entries)
            e.value: {
              'value': c.expertise.contains(e.key)
                  ? 2
                  : c.skillProficiencies.contains(e.key)
                  ? 1
                  : 0,
              'ability': skills[e.key],
            },
        },
        'attributes': {
          'hp': {'value': c.currentHp, 'max': s.maxHp, 'temp': c.tempHp},
          'ac': {'calc': acCalc, if (c.acBonus != 0) 'bonus': '${c.acBonus}'},
          'movement': {'walk': s.speed, 'units': 'ft'},
          'death': {'success': c.deathSuccesses, 'failure': c.deathFailures},
          'inspiration': c.heroicInspiration,
          if (s.spellAbility != null) 'spellcasting': s.spellAbility,
        },
        'details': {
          'alignment': c.alignment,
          'race': c.species == null ? null : raceId,
          'background': c.background == null ? null : bgId,
          'originalClass': '',
          'appearance': c.appearance,
          'trait': c.personality,
          'biography': {'value': _html(c.backstory), 'public': ''},
        },
        'traits': {
          'languages': {'value': <String>[], 'custom': c.languages},
          'size': (species?.size ?? 'Medium').toLowerCase().startsWith('small') ? 'sm' : 'med',
        },
        'tools': <String, dynamic>{},
        'currency': {
          for (final k in const ['pp', 'gp', 'ep', 'sp', 'cp']) k: c.currency[k] ?? 0,
        },
        'spells': {
          for (var l = 1; l <= 9; l++)
            if (slots[l - 1] > 0) 'spell$l': {'value': (slots[l - 1] - c.slotsUsed[l - 1]).clamp(0, slots[l - 1])},
          if (pactCount > 0) 'pact': {'value': (pactCount - c.slotsUsed[9]).clamp(0, pactCount)},
        },
      },
      'prototypeToken': {
        'name': c.name.isEmpty ? 'Unnamed' : c.name,
        'width': tokenSize,
        'height': tokenSize,
        'depth': tokenSize,
        'actorLink': true,
        'disposition': 1,
        'sight': {'enabled': true},
      },
      'items': items,
      'effects': <Object>[],
      '_stats': _stats,
      'flags': {
        'dnd-sheet': {
          'exportedAt': DateTime.now().toIso8601String(),
          'characterId': c.id,
          'notes': c.notes,
          'tools': c.toolProficiencies,
        },
      },
    };
  }

  String toJson() => const JsonEncoder.withIndent('  ').convert(toActor());
}
