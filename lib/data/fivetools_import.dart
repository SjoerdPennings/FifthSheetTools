/// Converts 5e.tools data files into the app's compendium format.
///
/// The user picks one or more files from their own copy of the 5e.tools
/// data (e.g. `class/class-fighter.json`, `races.json`, `backgrounds.json`,
/// `feats.json`, `spells/spells-xphb.json`, `spells/sources.json`,
/// `items-base.json`, `items.json`). Every recognised top-level key is read;
/// anything else is ignored. The result is stored only on this device.
library;

import 'compendium.dart';
import 'fivetools_text.dart';

class ImportResult {
  final SourcePack pack;
  final List<String> warnings;
  ImportResult(this.pack, this.warnings);
}

const _abilityNames = {
  'str': 'Strength',
  'dex': 'Dexterity',
  'con': 'Constitution',
  'int': 'Intelligence',
  'wis': 'Wisdom',
  'cha': 'Charisma',
};

const _schools = {
  'A': 'Abjuration',
  'C': 'Conjuration',
  'D': 'Divination',
  'E': 'Enchantment',
  'V': 'Evocation',
  'I': 'Illusion',
  'N': 'Necromancy',
  'T': 'Transmutation',
  'P': 'Psionic',
};

const _sizes = {'T': 'Tiny', 'S': 'Small', 'M': 'Medium', 'L': 'Large', 'H': 'Huge', 'G': 'Gargantuan', 'V': 'Varies'};

const _damageTypes = {
  'A': 'Acid',
  'B': 'Bludgeoning',
  'C': 'Cold',
  'F': 'Fire',
  'O': 'Force',
  'L': 'Lightning',
  'N': 'Necrotic',
  'P': 'Piercing',
  'I': 'Poison',
  'Y': 'Psychic',
  'R': 'Radiant',
  'S': 'Slashing',
  'T': 'Thunder',
};

const _properties = {
  'A': 'Ammunition',
  'AF': 'Ammunition',
  'BF': 'Burst Fire',
  'F': 'Finesse',
  'H': 'Heavy',
  'L': 'Light',
  'LD': 'Loading',
  'R': 'Reach',
  'RLD': 'Reload',
  'S': 'Special',
  'T': 'Thrown',
  '2H': 'Two-Handed',
  'V': 'Versatile',
};

const _featCategories = {
  'O': 'Origin',
  'G': 'General',
  'FS': 'Fighting Style',
  'FS:P': 'Fighting Style (Paladin)',
  'FS:R': 'Fighting Style (Ranger)',
  'EB': 'Epic Boon',
  'D': 'Dragonmark',
};

const _equipmentTypes = {
  'toolArtisan': "Artisan's Tools of your choice",
  'instrumentMusical': 'Musical Instrument of your choice',
  'setGaming': 'Gaming Set of your choice',
  'weaponSimple': 'Simple weapon of your choice',
  'weaponSimpleMelee': 'Simple melee weapon of your choice',
  'weaponMartial': 'Martial weapon of your choice',
  'weaponMartialMelee': 'Martial melee weapon of your choice',
  'focusSpellcastingArcane': 'Arcane Focus of your choice',
  'focusSpellcastingDruidic': 'Druidic Focus of your choice',
  'focusSpellcastingHoly': 'Holy Symbol of your choice',
};

String _id(String name, String source) => '${name.toLowerCase()}|${source.toLowerCase()}';

String _str(Object? v) => v?.toString() ?? '';

/// "V|XPHB" -> "V"
String _uidName(Object? v) {
  if (v is Map) v = v['uid'] ?? v['name'] ?? '';
  return _str(v).split('|').first;
}

String _titleCase(String s) => s.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');

class FiveToolsImporter {
  final List<String> warnings = [];

  // Everything found across all files, so _copy entries and class features
  // in separate files can be resolved.
  final _classes = <Map<String, dynamic>>[];
  final _subclasses = <Map<String, dynamic>>[];
  final _classFeatures = <Map<String, dynamic>>[];
  final _subclassFeatures = <Map<String, dynamic>>[];
  final _races = <Map<String, dynamic>>[];
  final _backgrounds = <Map<String, dynamic>>[];
  final _feats = <Map<String, dynamic>>[];
  final _spells = <Map<String, dynamic>>[];
  final _items = <Map<String, dynamic>>[];

  /// Full book text: bookData entries {id, source, data}.
  final _books = <Map<String, dynamic>>[];

  /// Rules text for the lookup: (category, entry).
  final _rules = <(String, Map<String, dynamic>)>[];
  final _spellClasses = <String, Set<String>>{};

  /// Names and partnered flags from `_meta.sources` in homebrew-format files.
  final metaNames = <String, String>{};
  final metaPartnered = <String>{};

  /// Adds one parsed JSON file. Returns how many recognised entries it had.
  int addFile(String fileName, Object? json) {
    if (json is! Map) {
      warnings.add('$fileName: not a data file from an external source');
      return 0;
    }
    final meta = json['_meta'];
    if (meta is Map && meta['sources'] is List) {
      for (final s in (meta['sources'] as List).whereType<Map>()) {
        final src = _str(s['json']);
        if (src.isEmpty) continue;
        if (_str(s['full']).isNotEmpty) metaNames[src] = _str(s['full']);
        if (s['partnered'] == true) metaPartnered.add(src);
      }
    }
    var count = 0;
    List<Map<String, dynamic>> list(String key) {
      final v = json[key];
      if (v is! List) return const [];
      final out = v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      count += out.length;
      return out;
    }

    _classes.addAll(list('class'));
    _subclasses.addAll(list('subclass'));
    _classFeatures.addAll(list('classFeature'));
    _subclassFeatures.addAll(list('subclassFeature'));
    _races.addAll(list('race'));
    _backgrounds.addAll(list('background'));
    _feats.addAll(list('feat'));
    _spells.addAll(list('spell'));
    _items.addAll(list('baseitem'));
    _items.addAll(list('item'));
    _books.addAll(list('bookData'));
    _books.addAll(list('adventureData').map((a) => {...a, '_adventure': true}));
    // Some book files hold only {"data": [...]}; the code comes from the file name (book-tdcsr.json).
    final bookFile = RegExp(r'^(book|adventure)-(.+)\.json$').firstMatch(fileName.split('/').last.split('\\').last);
    if (json['bookData'] == null && json['adventureData'] == null && json['data'] is List && bookFile != null) {
      final code = bookFile[2]!.toUpperCase();
      _books.add({'id': code, 'source': code, 'data': json['data'], '_adventure': bookFile[1] == 'adventure'});
      count++;
    }
    for (final (key, category) in const [
      ('condition', 'Condition'),
      ('disease', 'Disease'),
      ('status', 'Status'),
      ('action', 'Action'),
      ('variantrule', 'Variant rule'),
    ]) {
      _rules.addAll(list(key).map((e) => (category, e)));
    }

    // spells/sources.json: {"XPHB": {"Fireball": {"class": [{"name": "Wizard", ...}]}}}
    if (count == 0 && json.values.every((v) => v is Map)) {
      json.forEach((source, spells) {
        (spells as Map).forEach((spell, info) {
          if (info is Map && info['class'] is List) {
            final names = (info['class'] as List)
                .whereType<Map>()
                .map((c) => _str(c['name']))
                .where((n) => n.isNotEmpty);
            _spellClasses.putIfAbsent(_id(spell.toString(), source.toString()), () => {}).addAll(names);
            count++;
          }
        });
      });
    }
    if (count == 0) warnings.add('$fileName: no classes, species, backgrounds, feats, spells or items found');
    return count;
  }

  /// Resolves a simple `_copy` by merging the original's fields under this entry's.
  Map<String, dynamic> _resolveCopy(
    Map<String, dynamic> e,
    List<Map<String, dynamic>> pool, {
    bool Function(Map<String, dynamic> a, Map<String, dynamic> copy)? match,
  }) {
    final copy = e['_copy'];
    if (copy is! Map) return e;
    final c = Map<String, dynamic>.from(copy);
    for (final o in pool) {
      if (identical(o, e)) continue;
      final same = match != null
          ? match(o, c)
          : _str(o['name']).toLowerCase() == _str(c['name']).toLowerCase() &&
                _str(o['source']).toLowerCase() == _str(c['source']).toLowerCase();
      if (same) {
        final base = _resolveCopy(o, pool, match: match);
        final merged = {...base, ...e}..remove('_copy');
        return merged;
      }
    }
    warnings.add('Could not find "${c['name']}" (${c['source']}) that "${e['name']}" is based on');
    return {...e}..remove('_copy');
  }

  SourcePack build({required String id, required String name}) {
    final classes = _buildClasses();
    final species = _races.map((r) => _resolveCopy(r, _races)).map(_buildSpecies).toList();
    final backgrounds = _backgrounds.map((b) => _resolveCopy(b, _backgrounds)).map(_buildBackground).toList();
    final feats = _feats.map((f) => _resolveCopy(f, _feats)).map(_buildFeat).toList();
    final spells = _spells.map((s) => _resolveCopy(s, _spells)).map(_buildSpell).toList();
    final items = _items
        .where((i) => i['_copy'] == null || i['name'] != null)
        .map((i) => _resolveCopy(i, _items))
        .map(_buildItem)
        .toList();

    // Spell class lists that belong to spells in other packs are kept as
    // stub entries carrying only the class names; Compendium merges them.
    final spellIds = {for (final s in spells) s.id};
    final stubs = <SpellDef>[];
    _spellClasses.forEach((spellId, classNames) {
      if (!spellIds.contains(spellId)) {
        final parts = spellId.split('|');
        stubs.add(
          SpellDef(
            id: spellId,
            name: parts.first,
            source: parts.length > 1 ? parts[1].toUpperCase() : '',
            level: -1, // marks a class-list-only stub
            classes: classNames.toList()..sort(),
          ),
        );
      }
    });

    // Entries that 5e.tools marks as reprinted in a newer book (usually a
    // 2014 entry replaced by its 2024 version).
    final superseded = <String>{
      for (final list in [_classes, _subclasses, _races, _backgrounds, _feats, _spells, _items])
        for (final e in list)
          if (e['reprintedAs'] is List && (e['reprintedAs'] as List).isNotEmpty && e['name'] != null)
            _id(_str(e['name']), _str(e['source'])),
    };

    return SourcePack(
      superseded: superseded,
      info: SourceInfo(id: id, name: name, license: 'Imported by the user for personal use'),
      classes: classes,
      species: species,
      backgrounds: backgrounds,
      feats: feats,
      spells: [...spells, ...stubs],
      items: items,
      books: [for (final b in _books) ?_buildBook(b)],
      rules: [
        for (final (category, r) in _rules)
          if (r['name'] != null)
            RuleDef(
              id: '${_id(_str(r['name']), _str(r['source']))}|${category.toLowerCase()}',
              name: _str(r['name']),
              source: _str(r['source']),
              category: r['ruleType'] == 'O' ? 'Optional rule' : category,
              text: entriesToMarkdown(r['entries']),
            ),
      ],
    );
  }

  // ---------------- Classes ----------------

  List<ClassDef> _buildClasses() {
    final used = <Map<String, dynamic>>{};
    final out = <ClassDef>[];
    final resolvedSubs = _subclasses
        .map(
          (s) => _resolveCopy(
            s,
            _subclasses,
            match: (o, c) =>
                _str(o['name']) == _str(c['name']) &&
                _str(o['source']) == _str(c['source']) &&
                _str(o['className']) == _str(c['className']) &&
                _str(o['classSource']) == _str(c['classSource']),
          ),
        )
        .toList();

    for (final raw in _classes) {
      final c = _resolveCopy(raw, _classes);
      final name = _str(c['name']);
      final source = _str(c['source']);
      if (name.isEmpty) continue;
      final hd = c['hd'] is Map ? (c['hd']['faces'] as num?)?.toInt() ?? 8 : 8;
      final prof = (c['startingProficiencies'] as Map?) ?? {};

      final features = <Feature>[];
      var subclassLevel = 3;
      for (final ref in (c['classFeatures'] as List?) ?? const []) {
        final uid = ref is Map ? _str(ref['classFeature']) : _str(ref);
        if (ref is Map && ref['gainSubclassFeature'] == true) {
          final lvl = int.tryParse(uid.split('|').elementAtOrNull(3) ?? '');
          if (lvl != null && features.every((f) => f.name != '__sub')) {
            subclassLevel = lvl;
            features.add(Feature(name: '__sub', level: lvl, levels: [lvl], text: ''));
          }
        }
        final f = _findClassFeature(uid, name, source);
        if (f != null) features.add(f);
      }
      features.removeWhere((f) => f.name == '__sub');
      _mergeRepeats(features);

      final subclasses = <SubclassDef>[];
      for (final s in resolvedSubs) {
        if (_str(s['className']) != name || _str(s['classSource'] ?? 'PHB') != source) continue;
        subclasses.add(_buildSubclass(s, name, source));
        used.add(s);
      }

      out.add(
        ClassDef(
          id: _id(name, source),
          name: name,
          source: source,
          hitDie: hd,
          primaryAbility: _primaryAbility(c['primaryAbility']),
          saves: ((c['proficiency'] as List?) ?? const []).map((e) => e.toString()).toList(),
          skillChoices: _skillChoices(prof['skills']),
          weapons: _profList(prof['weapons']),
          armor: _profList(prof['armor']),
          tools: _profList(prof['tools']),
          startingEquipment: _startingEquipment(c['startingEquipment']),
          casterType: switch (_str(c['casterProgression'])) {
            'full' => 'full',
            '1/2' || 'artificer' => 'half',
            '1/3' => 'third',
            'pact' => 'pact',
            _ => 'none',
          },
          spellAbility: c['spellcastingAbility']?.toString(),
          subclassLevel: subclassLevel,
          features: features,
          table: _classTable(c['classTableGroups']),
          subclasses: subclasses,
          reskinOf: _reskinOf(c['reskinOf']),
          castingData: _casting(c, name),
          sidekick: c['isSidekick'] == true,
        ),
      );
    }

    // Subclasses for classes from other files or books (common in homebrew,
    // e.g. a new Wizard subclass): keep them on a hidden carrier class so
    // they show up for the same-named class that is loaded.
    final orphans = <(String, String), List<Map<String, dynamic>>>{};
    for (final s in resolvedSubs) {
      if (used.contains(s) || _str(s['className']).isEmpty || _str(s['name']).isEmpty) continue;
      (orphans[(_str(s['className']), _str(s['classSource'] ?? 'PHB'))] ??= []).add(s);
    }
    orphans.forEach((key, subs) {
      final (name, source) = key;
      out.add(
        ClassDef(
          id: _id(name, source),
          name: name,
          source: source,
          hitDie: 8,
          saves: const [],
          skillChoices: const SkillChoices(0, []),
          features: const [],
          subclasses: [for (final s in subs) _buildSubclass(s, name, source)],
          subclassOnly: true,
        ),
      );
    });
    return out;
  }

  /// Reads 5e.tools spellcasting fields into a [SpellcastingDef].
  SpellcastingDef? _casting(Map<String, dynamic> c, String spellList) {
    final type = switch (_str(c['casterProgression'])) {
      'full' => 'full',
      '1/2' || 'artificer' => 'half',
      '1/3' => 'third',
      'pact' => 'pact',
      _ => '',
    };
    final ability = _str(c['spellcastingAbility']);
    if (type.isEmpty || ability.isEmpty) return null;
    List<int> ints(Object? v) => v is List ? v.map((e) => (e as num?)?.toInt() ?? 0).toList() : const [];
    final style = c['spellsKnownProgressionFixed'] != null
        ? 'spellbook'
        : (_str(c['preparedSpellsChange']) == 'level' || c['spellsKnownProgression'] != null)
        ? 'known'
        : 'prepared';
    return SpellcastingDef(
      type: type,
      ability: ability,
      style: style,
      cantrips: ints(c['cantripProgression']),
      prepared: ints(c['preparedSpellsProgression'] ?? c['spellsKnownProgression']),
      spellbook: ints(c['spellsKnownProgressionFixed']),
      formula: _str(c['preparedSpells']),
      spellList: spellList,
    );
  }

  String _reskinOf(Object? v) {
    if (v is List && v.isNotEmpty) v = v.first;
    if (v is Map) return '${_str(v['name'])}|${_str(v['source'])}';
    return _str(v);
  }

  Feature? _findClassFeature(String uid, String className, String classSource) {
    final p = uid.split('|');
    final fname = p.isNotEmpty ? p[0] : '';
    final cls = p.length > 1 && p[1].isNotEmpty ? p[1] : className;
    final cSrc = p.length > 2 && p[2].isNotEmpty ? p[2] : classSource;
    final level = p.length > 3 ? int.tryParse(p[3]) ?? 1 : 1;
    final fSrc = p.length > 4 && p[4].isNotEmpty ? p[4] : cSrc;
    for (final f in _classFeatures) {
      if (_str(f['name']).toLowerCase() == fname.toLowerCase() &&
          _str(f['className']).toLowerCase() == cls.toLowerCase() &&
          _str(f['classSource']).toLowerCase() == cSrc.toLowerCase() &&
          _str(f['source']).toLowerCase() == fSrc.toLowerCase() &&
          (f['level'] as num?)?.toInt() == level) {
        return Feature(name: _str(f['name']), level: level, levels: [level], text: entriesToMarkdown(f['entries']));
      }
    }
    if (fname.isNotEmpty) {
      return Feature(name: fname, level: level, levels: [level], text: '');
    }
    return null;
  }

  /// Folds repeated features (e.g. Ability Score Improvement) into one.
  void _mergeRepeats(List<Feature> features) {
    final seen = <String, int>{};
    for (var i = 0; i < features.length; i++) {
      final f = features[i];
      final prev = seen[f.name];
      if (prev != null && (f.text.isEmpty || f.text == features[prev].text)) {
        final p = features[prev];
        features[prev] = Feature(name: p.name, level: p.level, levels: [...p.levels, f.level], text: p.text);
        features.removeAt(i);
        i--;
      } else {
        seen[f.name] = i;
      }
    }
  }

  SubclassDef _buildSubclass(Map<String, dynamic> s, String className, String classSource) {
    final shortName = _str(s['shortName'] ?? s['name']);
    final source = _str(s['source']);
    var feats = _subclassFeatures
        .where(
          (f) =>
              _str(f['className']) == className &&
              _str(f['classSource']) == classSource &&
              _str(f['subclassShortName']) == shortName &&
              _str(f['subclassSource']) == source,
        )
        .toList();
    if (feats.isEmpty && s['_copy'] == null) {
      // Older subclasses listed against the PHB class.
      feats = _subclassFeatures
          .where(
            (f) =>
                _str(f['className']) == className &&
                _str(f['subclassShortName']) == shortName &&
                _str(f['subclassSource']) == source,
          )
          .toList();
    }
    final features = <Feature>[];
    final seen = <String>{};
    for (final f in feats) {
      final key = '${f['name']}|${f['level']}';
      if (!seen.add(key)) continue;
      final lvl = (f['level'] as num?)?.toInt() ?? 3;
      features.add(Feature(name: _str(f['name']), level: lvl, levels: [lvl], text: entriesToMarkdown(f['entries'])));
    }
    features.sort((a, b) => a.level.compareTo(b.level));
    // The first feature usually just repeats the subclass name as an intro.
    return SubclassDef(
      id: _id(_str(s['name']), source),
      name: _str(s['name']),
      source: source,
      features: features,
      // Subclass casters (Eldritch Knight, Arcane Trickster) use the Wizard list.
      casting: _casting(s, 'Wizard'),
    );
  }

  String _primaryAbility(Object? v) {
    if (v is! List) return '';
    final groups = v.whereType<Map>().map((m) => m.keys.map((k) => _abilityNames[k] ?? k).join(' and '));
    return groups.join(' or ');
  }

  SkillChoices _skillChoices(Object? v) {
    if (v is! List) return const SkillChoices(0, []);
    for (final s in v) {
      if (s is Map && s['choose'] is Map) {
        final c = s['choose'] as Map;
        return SkillChoices(
          (c['count'] as num?)?.toInt() ?? 1,
          ((c['from'] as List?) ?? const []).map((e) => e.toString()).toList(),
        );
      }
      if (s is Map && s['any'] != null) {
        return SkillChoices((s['any'] as num).toInt(), _allSkills);
      }
    }
    return const SkillChoices(0, []);
  }

  static const _allSkills = [
    'acrobatics', 'animal handling', 'arcana', 'athletics', 'deception', 'history', //
    'insight', 'intimidation', 'investigation', 'medicine', 'nature', 'perception',
    'performance', 'persuasion', 'religion', 'sleight of hand', 'stealth', 'survival',
  ];

  String _profList(Object? v) {
    if (v is! List) return '';
    return v
        .map((e) {
          if (e is String) return _titleCase(stripTags(e));
          if (e is Map && e['proficiency'] != null) return _titleCase(stripTags(_str(e['proficiency'])));
          if (e is Map && e['choose'] is Map) {
            final c = e['choose'] as Map;
            return 'Choose ${c['count'] ?? 1}: ${((c['from'] as List?) ?? const []).map((x) => _titleCase(stripTags(_str(x)))).join(', ')}';
          }
          if (e is Map) return e.keys.map((k) => _titleCase(k.toString())).join(', ');
          return '';
        })
        .where((s) => s.isNotEmpty)
        .join(', ');
  }

  String _startingEquipment(Object? v) {
    if (v is! Map) return '';
    final entries = v['entries'];
    if (entries != null) return entriesToMarkdown(entries).replaceAll('\n\n', ' ');
    final data = v['defaultData'];
    if (data is List) return _equipmentChoices(data);
    return '';
  }

  String _equipmentChoices(List data) {
    final parts = <String>[];
    for (final group in data.whereType<Map>()) {
      final opts = <String>[];
      group.forEach((key, items) {
        final names = <String>[];
        for (final it in (items as List? ?? const [])) {
          if (it is String) {
            names.add(_titleCase(it.split('|').first));
          } else if (it is Map) {
            if (it['value'] != null) {
              names.add('${((it['value'] as num) / 100).toStringAsFixed(0)} GP');
            } else if (it['item'] != null) {
              final q = (it['quantity'] as num?)?.toInt() ?? 1;
              final n = _str(it['displayName']).isNotEmpty
                  ? _str(it['displayName'])
                  : _titleCase(_str(it['item']).split('|').first);
              names.add(q > 1 ? '$q $n' : n);
            } else if (it['special'] != null) {
              names.add(_titleCase(_str(it['special'])));
            } else if (it['equipmentType'] != null) {
              final t = _str(it['equipmentType']);
              names.add(
                _equipmentTypes[t] ??
                    _titleCase(t.replaceAllMapped(RegExp(r'([A-Z])'), (m) => ' ${m[1]}').toLowerCase()),
              );
            }
          }
        }
        opts.add(key == '_' ? names.join(', ') : '(${key.toUpperCase()}) ${names.join(', ')}');
      });
      parts.add(opts.length > 1 ? 'Choose ${opts.join('; or ')}' : opts.join());
    }
    return parts.join('. ');
  }

  Map<String, Map<String, String>> _classTable(Object? v) {
    final out = <String, Map<String, String>>{};
    if (v is! List) return out;
    for (final g in v.whereType<Map>()) {
      final labels = (g['colLabels'] as List?) ?? const [];
      final rows = g['rows'] as List?;
      if (rows == null) continue; // spell slot groups use rowsSpellProgression
      final title = _str(g['title']);
      if (title.toLowerCase().contains('spell slots')) continue;
      for (var col = 0; col < labels.length; col++) {
        final label = stripTags(_str(labels[col]));
        final values = <String, String>{};
        for (var r = 0; r < rows.length; r++) {
          final row = rows[r] as List? ?? const [];
          if (col < row.length) values['${r + 1}'] = _tableCell(row[col]);
        }
        out[label] = values;
      }
    }
    return out;
  }

  String _tableCell(Object? v) {
    if (v is Map) {
      switch (v['type']) {
        case 'dice':
          final rolls = (v['toRoll'] as List?) ?? const [];
          return rolls.whereType<Map>().map((r) => '${r['number']}d${r['faces']}').join('+');
        case 'bonus':
          final n = (v['value'] as num?)?.toInt() ?? 0;
          return n >= 0 ? '+$n' : '$n';
        case 'bonusSpeed':
          return '+${v['value']} ft.';
        default:
          return _str(v['value']);
      }
    }
    return stripTags(_str(v));
  }

  // ---------------- Species ----------------

  SpeciesDef _buildSpecies(Map<String, dynamic> r) {
    final name = _str(r['name']);
    final source = _str(r['source']);
    final size = ((r['size'] as List?) ?? const ['M']).map((s) => _sizes[s] ?? s.toString()).join(' or ');
    final speedRaw = r['speed'];
    final speed = speedRaw is num
        ? speedRaw.toInt()
        : speedRaw is Map
        ? (speedRaw['walk'] as num?)?.toInt() ?? 30
        : 30;
    final traits = <Trait>[];
    for (final e in (r['entries'] as List?) ?? const []) {
      if (e is Map && e['name'] != null) {
        traits.add(Trait(stripTags(_str(e['name'])), entriesToMarkdown(e['entries'] ?? e['entry'])));
      } else if (e is String) {
        traits.add(Trait('Description', stripTags(e)));
      }
    }
    return SpeciesDef(
      id: _id(name, source),
      name: name,
      source: source,
      size: size,
      speed: speed,
      darkvision: (r['darkvision'] as num?)?.toInt() ?? 0,
      traits: traits,
    );
  }

  // ---------------- Backgrounds ----------------

  BackgroundDef _buildBackground(Map<String, dynamic> b) {
    final name = _str(b['name']);
    final source = _str(b['source']);
    var abilities = <String>[];
    for (final a in (b['ability'] as List?) ?? const []) {
      if (a is Map && a['choose'] is Map) {
        final c = a['choose'] as Map;
        final from = (c['weighted'] is Map ? c['weighted']['from'] : c['from']) as List?;
        if (from != null) {
          abilities = from.map((e) => e.toString()).toList();
          break;
        }
      }
    }
    final skills = <String>[];
    for (final s in (b['skillProficiencies'] as List?) ?? const []) {
      if (s is Map) {
        s.forEach((k, v) {
          if (v == true) skills.add(k.toString());
        });
      }
    }
    final tools = <String>[];
    for (final t in (b['toolProficiencies'] as List?) ?? const []) {
      if (t is Map) {
        t.forEach((k, v) {
          if (v == true) {
            tools.add(_titleCase(k.toString()));
          } else if (k == 'choose' && v is Map) {
            tools.add(
              'Choose one: ${((v['from'] as List?) ?? const []).map((e) => _titleCase(e.toString())).join(', ')}',
            );
          } else if (k == 'anyGamingSet' || k == 'anyArtisansTool' || k == 'anyMusicalInstrument') {
            tools.add(
              'Choose one ${_titleCase(k.substring(3).replaceAllMapped(RegExp(r'([A-Z])'), (m) => ' ${m[1]}').trim())}',
            );
          }
        });
      }
    }
    var feat = '';
    for (final f in (b['feats'] as List?) ?? const []) {
      if (f is Map && f.isNotEmpty) {
        final key = f.keys.first.toString().split('|').first;
        final parts = key.split(';');
        feat = _titleCase(parts.first.trim()) + (parts.length > 1 ? ' (${_titleCase(parts[1].trim())})' : '');
        break;
      }
    }
    final equipment = b['startingEquipment'] is List ? _equipmentChoices(b['startingEquipment'] as List) : '';
    // Description text, without the benefit list that repeats the fields above.
    final text = entriesToMarkdown(
      ((b['entries'] as List?) ?? const []).where((e) => !(e is Map && e['type'] == 'list')).toList(),
    );
    return BackgroundDef(
      id: _id(name, source),
      name: name,
      source: source,
      abilities: abilities,
      skills: skills,
      tools: tools.join(', '),
      feat: feat,
      equipment: equipment,
      text: text,
    );
  }

  // ---------------- Feats ----------------

  FeatDef _buildFeat(Map<String, dynamic> f) {
    final name = _str(f['name']);
    final source = _str(f['source']);
    return FeatDef(
      id: _id(name, source),
      name: name,
      source: source,
      category: _featCategories[_str(f['category'])] ?? _str(f['category']),
      prerequisite: _prerequisite(f['prerequisite']),
      text: entriesToMarkdown(f['entries']),
    );
  }

  String _prerequisite(Object? v) {
    if (v is! List) return '';
    final options = <String>[];
    for (final p in v.whereType<Map>()) {
      final parts = <String>[];
      p.forEach((k, val) {
        switch (k) {
          case 'level':
            parts.add('Level ${val is Map ? val['level'] : val}+');
          case 'ability':
            for (final a in (val as List).whereType<Map>()) {
              a.forEach((ab, score) => parts.add('${_abilityNames[ab] ?? ab} $score+'));
            }
          case 'feature':
            parts.add((val as List).join(', '));
          case 'spellcasting':
          case 'spellcasting2020':
            parts.add('Spellcasting or Pact Magic feature');
          case 'proficiency':
            for (final pr in (val as List).whereType<Map>()) {
              pr.forEach((kind, what) => parts.add('${_titleCase(what.toString())} ${kind.toString()} proficiency'));
            }
          case 'other':
            parts.add(val.toString());
          case 'race':
          case 'species':
            parts.add((val as List).whereType<Map>().map((r) => _titleCase(_str(r['name']))).join(' or '));
          case 'background':
            parts.add((val as List).whereType<Map>().map((r) => _titleCase(_str(r['name']))).join(' or '));
        }
      });
      if (parts.isNotEmpty) options.add(parts.join(', '));
    }
    return options.join('; or ');
  }

  // ---------------- Spells ----------------

  SpellDef _buildSpell(Map<String, dynamic> s) {
    final name = _str(s['name']);
    final source = _str(s['source']);
    final id = _id(name, source);
    final comps = (s['components'] as Map?) ?? {};
    final c = <String>[];
    if (comps['v'] == true) c.add('V');
    if (comps['s'] == true) c.add('S');
    final m = comps['m'];
    if (m != null && m != false) {
      final text = m is Map ? _str(m['text']) : (m is String ? m : '');
      c.add(text.isEmpty ? 'M' : 'M ($text)');
    }
    if (comps['r'] == true) c.add('R');

    var concentration = false;
    final durations = <String>[];
    for (final d in (s['duration'] as List?) ?? const []) {
      if (d is! Map) continue;
      switch (d['type']) {
        case 'instant':
          durations.add('Instantaneous');
        case 'timed':
          final dd = (d['duration'] as Map?) ?? {};
          final amount = (dd['amount'] as num?)?.toInt() ?? 1;
          final unit = _str(dd['type']);
          final t = '$amount $unit${amount == 1 ? '' : 's'}';
          if (d['concentration'] == true) {
            concentration = true;
            durations.add('Concentration, up to $t');
          } else {
            durations.add(t);
          }
        case 'permanent':
          final ends = (d['ends'] as List?)?.map((e) => e.toString()).toList() ?? [];
          durations.add(
            ends.isEmpty
                ? 'Permanent'
                : 'Until ${ends.map((e) => e == 'dispel'
                      ? 'dispelled'
                      : e == 'trigger'
                      ? 'triggered'
                      : e).join(' or ')}',
          );
        case 'special':
          durations.add('Special');
      }
    }

    final classes = <String>{..._spellClasses[id] ?? const <String>{}};
    final cl = s['classes'];
    if (cl is Map && cl['fromClassList'] is List) {
      classes.addAll((cl['fromClassList'] as List).whereType<Map>().map((e) => _str(e['name'])));
    }

    return SpellDef(
      id: id,
      name: name,
      source: source,
      level: (s['level'] as num?)?.toInt() ?? 0,
      school: _schools[_str(s['school'])] ?? _str(s['school']),
      castingTime: _castingTime(s['time']),
      range: _range(s['range']),
      components: c.join(', '),
      duration: durations.join(' or '),
      concentration: concentration,
      ritual: (s['meta'] is Map) && s['meta']['ritual'] == true,
      classes: classes.toList()..sort(),
      text: entriesToMarkdown(s['entries']),
      higherLevel: entriesToMarkdown(s['entriesHigherLevel']),
    );
  }

  String _castingTime(Object? v) {
    if (v is! List || v.isEmpty) return '';
    return v
        .whereType<Map>()
        .map((t) {
          final n = (t['number'] as num?)?.toInt() ?? 1;
          final unit = _str(t['unit']);
          final base = switch (unit) {
            'action' => n == 1 ? 'Action' : '$n actions',
            'bonus' => 'Bonus Action',
            'reaction' => 'Reaction',
            _ => '$n $unit${n == 1 ? '' : 's'}',
          };
          final cond = _str(t['condition']);
          return cond.isEmpty ? base : '$base, ${stripTags(cond)}';
        })
        .join(' or ');
  }

  String _range(Object? v) {
    if (v is! Map) return '';
    final type = _str(v['type']);
    final d = (v['distance'] as Map?) ?? {};
    final dType = _str(d['type']);
    final amount = d['amount'];
    String dist() => switch (dType) {
      'self' => 'Self',
      'touch' => 'Touch',
      'sight' => 'Sight',
      'unlimited' => 'Unlimited',
      'feet' => '$amount feet',
      'miles' => '$amount ${amount == 1 ? 'mile' : 'miles'}',
      _ => '$amount $dType',
    };
    switch (type) {
      case 'point':
        return dist();
      case 'special':
        return 'Special';
      default:
        final shape = type.replaceAll('cube', 'Cube').replaceAll('cone', 'Cone').replaceAll('line', 'Line');
        return 'Self ($amount-foot ${type == 'radius' ? 'radius' : _titleCase(shape)})';
    }
  }

  // ---------------- Items ----------------

  ItemDef _buildItem(Map<String, dynamic> i) {
    final name = _str(i['name']);
    final source = _str(i['source']);
    final type = _uidName(i['type']);
    WeaponInfo? weapon;
    ArmorInfo? armor;
    if (i['weapon'] == true || type == 'M' || type == 'R' || i['weaponCategory'] != null) {
      final props = <String>[];
      for (final p in (i['property'] as List?) ?? const []) {
        final abbr = _uidName(p);
        var label = _properties[abbr] ?? abbr;
        if (abbr == 'V' && i['dmg2'] != null) label += ' (${i['dmg2']})';
        if ((abbr == 'A' || abbr == 'T') && i['range'] != null) label += ' (${i['range']})';
        props.add(label);
      }
      weapon = WeaponInfo(
        damage: _str(i['dmg1']),
        damageType: _damageTypes[_str(i['dmgType'])] ?? _str(i['dmgType']),
        properties: props,
        mastery: ((i['mastery'] as List?) ?? const []).map(_uidName).join(', '),
        martial: _str(i['weaponCategory']) == 'martial',
        ranged: type == 'R',
        range: _str(i['range']),
      );
    }
    if (type == 'LA' || type == 'MA' || type == 'HA' || type == 'S') {
      armor = ArmorInfo(
        type: switch (type) {
          'LA' => 'light',
          'MA' => 'medium',
          'HA' => 'heavy',
          _ => 'shield',
        },
        ac: (i['ac'] as num?)?.toInt() ?? (type == 'S' ? 2 : 10),
        addDex: type == 'LA' || type == 'MA',
        dexCap: type == 'MA' ? 2 : null,
        stealthDisadvantage: i['stealth'] == true,
        strength: int.tryParse(_str(i['strength'])),
      );
    }
    final value = i['value'];
    return ItemDef(
      id: _id(name, source),
      name: name,
      source: source,
      category: armor != null
          ? (armor.type == 'shield' ? 'Shield' : 'Armor')
          : weapon != null
          ? 'Weapon'
          : (_str(i['rarity']).isNotEmpty && i['rarity'] != 'none' ? 'Magic Item' : 'Gear'),
      cost: value is num ? value / 100 : null,
      weight: (i['weight'] as num?)?.toDouble(),
      text: entriesToMarkdown(i['entries']),
      weapon: weapon,
      armor: armor,
      kinds: [
        ?const {'INS': 'instrument', 'AT': 'artisan', 'GS': 'gaming'}[type],
        if (type == 'SCF')
          ?const {'arcane': 'focus-arcane', 'druid': 'focus-druidic', 'holy': 'focus-holy'}[_str(i['scfType'])],
      ],
    );
  }

  /// A book's sections become chapters; inside each chapter the named
  /// sub-sections become pages, and anything before the first one is the
  /// chapter's opening page.
  BookDef? _buildBook(Map<String, dynamic> b) {
    final data = b['data'];
    if (data is! List) return null;
    final source = _str(b['source'] ?? b['id']);
    final chapters = <BookChapter>[];
    for (final ch in data.whereType<Map>()) {
      final name = stripTags(_str(ch['name']));
      // Unnamed entries (text, images, maps) stay with the section before
      // them, or form the chapter's opening page.
      final parts = <(String, List<Object?>)>[('', [])];
      for (final e in (ch['entries'] as List? ?? const [])) {
        if (e is Map && e['name'] != null && (e['type'] == 'section' || e['type'] == 'entries')) {
          parts.add((stripTags(_str(e['name'])), [e['entries']]));
        } else {
          parts.last.$2.add(e);
        }
      }
      final sections = <(String, String)>[];
      for (final (title, entries) in parts) {
        final text = entriesToMarkdownWithLinks(entries);
        if (title.isNotEmpty || text.isNotEmpty) sections.add((title, text));
      }
      if (sections.isNotEmpty) chapters.add(BookChapter(name, sections));
    }
    if (chapters.isEmpty) return null;
    return BookDef(
      id: '${source.toLowerCase()}|book',
      name: source,
      source: source,
      chapters: chapters,
      category: b['_adventure'] == true ? 'adventure' : 'rules',
    );
  }
}
