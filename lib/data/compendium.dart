/// Game data (classes, species, spells...) that characters are built from.
///
/// Data comes from "sources": the bundled SRD 5.2 file, plus any 5e.tools
/// files the user imported on this device. All sources use the same JSON
/// format (see tool/build_srd.py and fivetools_import.dart).
library;

import 'source_names.dart';

List<String> _strings(Object? v) => (v as List?)?.map((e) => e.toString()).toList() ?? const [];

String _str(Object? v) => v?.toString() ?? '';

int _int(Object? v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(_str(v)) ?? fallback;
}

/// A reference to a compendium entry, stored inside character files.
/// Only the id, name and source are stored, never the entry's text, so a
/// character file never carries imported book content.
class Ref {
  final String id;
  final String name;
  final String source;
  const Ref({required this.id, required this.name, required this.source});

  factory Ref.fromJson(Map<String, dynamic> j) =>
      Ref(id: _str(j['id']), name: _str(j['name']), source: _str(j['source']));

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'source': source};

  @override
  bool operator ==(Object other) => other is Ref && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

abstract class Entry {
  String get id;
  String get name;
  String get source;
  Ref get ref => Ref(id: id, name: name, source: source);
}

class Feature {
  final String name;
  final int level;
  final List<int> levels;
  final String text;
  Feature({required this.name, required this.level, required this.levels, required this.text});

  factory Feature.fromJson(Map<String, dynamic> j) {
    final level = _int(j['level'], 1);
    final levels = (j['levels'] as List?)?.map((e) => _int(e)).toList() ?? [level];
    return Feature(name: _str(j['name']), level: level, levels: levels, text: _str(j['text']));
  }

  Map<String, dynamic> toJson() => {'name': name, 'level': level, 'levels': levels, 'text': text};
}

class SkillChoices {
  final int count;
  final List<String> from;
  const SkillChoices(this.count, this.from);
  factory SkillChoices.fromJson(Map<String, dynamic>? j) => SkillChoices(_int(j?['count']), _strings(j?['from']));
  Map<String, dynamic> toJson() => {'count': count, 'from': from};
}

/// How a class (or a subclass like the Eldritch Knight) casts spells.
class SpellcastingDef {
  /// full, half, third or pact.
  final String type;
  final String ability;

  /// prepared: choose from the whole class list, change after a Long Rest.
  /// known: a fixed list, swap one spell when you gain a level.
  /// spellbook: the Wizard; prepare from the spells in your spellbook.
  final String style;

  /// Cantrips, and prepared (or known) spells, by class level 1-20.
  final List<int> cantrips, prepared;

  /// Spells added to the spellbook at each level (Wizard: 6, then 2 a level).
  final List<int> spellbook;

  /// 2014-style prepared count, e.g. "<$level$> + <$wis_mod$>".
  final String formula;

  /// The class whose spell list is used (Eldritch Knights use the Wizard's).
  final String spellList;

  const SpellcastingDef({
    required this.type,
    required this.ability,
    this.style = 'prepared',
    this.cantrips = const [],
    this.prepared = const [],
    this.spellbook = const [],
    this.formula = '',
    this.spellList = '',
  });

  static int at(List<int> list, int level) =>
      level < 1 || list.isEmpty ? 0 : list[(level > list.length ? list.length : level) - 1];

  factory SpellcastingDef.fromJson(Map<String, dynamic> j) {
    List<int> ints(Object? v) => ((v as List?) ?? const []).map((e) => _int(e)).toList();
    return SpellcastingDef(
      type: _str(j['type']),
      ability: _str(j['ability']),
      style: j['style']?.toString() ?? 'prepared',
      cantrips: ints(j['cantrips']),
      prepared: ints(j['prepared']),
      spellbook: ints(j['spellbook']),
      formula: _str(j['formula']),
      spellList: _str(j['spellList']),
    );
  }

  Map<String, dynamic> toJson() => {
    'type': type,
    'ability': ability,
    'style': style,
    if (cantrips.isNotEmpty) 'cantrips': cantrips,
    if (prepared.isNotEmpty) 'prepared': prepared,
    if (spellbook.isNotEmpty) 'spellbook': spellbook,
    if (formula.isNotEmpty) 'formula': formula,
    if (spellList.isNotEmpty) 'spellList': spellList,
  };
}

class SubclassDef extends Entry {
  @override
  final String id, name, source;
  final List<Feature> features;

  /// Spellcasting granted by the subclass itself (Eldritch Knight, Arcane Trickster).
  final SpellcastingDef? casting;
  SubclassDef({required this.id, required this.name, required this.source, required this.features, this.casting});

  factory SubclassDef.fromJson(Map<String, dynamic> j) => SubclassDef(
    id: _str(j['id']),
    name: _str(j['name']),
    source: _str(j['source']),
    features: ((j['features'] as List?) ?? []).map((e) => Feature.fromJson(e)).toList(),
    casting: j['casting'] is Map ? SpellcastingDef.fromJson(Map<String, dynamic>.from(j['casting'])) : null,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'source': source,
    'features': features.map((f) => f.toJson()).toList(),
    if (casting != null) 'casting': casting!.toJson(),
  };
}

class ClassDef extends Entry {
  @override
  final String id, name, source;
  final int hitDie;
  final String primaryAbility;
  final List<String> saves;
  final SkillChoices skillChoices;
  final String weapons, armor, tools, startingEquipment;

  /// One of full, half, third, pact, none.
  final String casterType;
  final String? spellAbility;
  final int subclassLevel;
  final List<Feature> features;

  /// Extra class table columns, e.g. "Rages" -> {"1": "2", "3": "3"}.
  final Map<String, Map<String, String>> table;
  final List<SubclassDef> subclasses;

  /// True when this entry only carries subclasses for a class whose book
  /// was not imported. It is not offered as a class choice.
  final bool subclassOnly;

  /// For reskinned classes (e.g. World of Warcraft's Mage), the class it is
  /// based on, like "Wizard|XPHB". Empty otherwise.
  final String reskinOf;

  /// Tasha's sidekick classes, meant for companions rather than players.
  final bool sidekick;

  /// Spellcasting details recorded on import; see [casting].
  final SpellcastingDef? castingData;

  ClassDef({
    required this.id,
    required this.name,
    required this.source,
    required this.hitDie,
    this.primaryAbility = '',
    required this.saves,
    required this.skillChoices,
    this.weapons = '',
    this.armor = '',
    this.tools = '',
    this.startingEquipment = '',
    this.casterType = 'none',
    this.spellAbility,
    this.subclassLevel = 3,
    required this.features,
    this.table = const {},
    required this.subclasses,
    this.subclassOnly = false,
    this.reskinOf = '',
    this.sidekick = false,
    this.castingData,
  });

  factory ClassDef.fromJson(Map<String, dynamic> j) => ClassDef(
    id: _str(j['id']),
    name: _str(j['name']),
    source: _str(j['source']),
    hitDie: _int(j['hitDie'], 8),
    primaryAbility: _str(j['primaryAbility']),
    saves: _strings(j['saves']),
    skillChoices: SkillChoices.fromJson(j['skillChoices']),
    weapons: _str(j['weapons']),
    armor: _str(j['armor']),
    tools: _str(j['tools']),
    startingEquipment: _str(j['startingEquipment']),
    casterType: j['casterType']?.toString() ?? 'none',
    spellAbility: j['spellAbility']?.toString(),
    subclassLevel: _int(j['subclassLevel'], 3),
    features: ((j['features'] as List?) ?? []).map((e) => Feature.fromJson(e)).toList(),
    table: ((j['table'] as Map?) ?? {}).map(
      (k, v) => MapEntry(k.toString(), (v as Map).map((a, b) => MapEntry(a.toString(), b.toString()))),
    ),
    subclasses: ((j['subclasses'] as List?) ?? []).map((e) => SubclassDef.fromJson(e)).toList(),
    subclassOnly: j['subclassOnly'] == true,
    reskinOf: _str(j['reskinOf']),
    sidekick: j['sidekick'] == true,
    castingData: j['casting'] is Map ? SpellcastingDef.fromJson(Map<String, dynamic>.from(j['casting'])) : null,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'source': source,
    'hitDie': hitDie,
    'primaryAbility': primaryAbility,
    'saves': saves,
    'skillChoices': skillChoices.toJson(),
    'weapons': weapons,
    'armor': armor,
    'tools': tools,
    'startingEquipment': startingEquipment,
    'casterType': casterType,
    'spellAbility': spellAbility,
    'subclassLevel': subclassLevel,
    'features': features.map((f) => f.toJson()).toList(),
    'table': table,
    'subclasses': subclasses.map((s) => s.toJson()).toList(),
    if (subclassOnly) 'subclassOnly': true,
    if (reskinOf.isNotEmpty) 'reskinOf': reskinOf,
    if (sidekick) 'sidekick': true,
    if (castingData != null) 'casting': castingData!.toJson(),
  };

  /// How this class casts spells, or null. For data without recorded
  /// details (the SRD, older imports) it is worked out from the class table
  /// and the 2024 rules for the core classes.
  SpellcastingDef? get casting {
    if (castingData != null) return castingData;
    if (casterType == 'none' || spellAbility == null) return null;
    List<int> column(String part) {
      for (final col in table.keys) {
        if (col.toLowerCase().contains(part)) {
          return [for (var l = 1; l <= 20; l++) int.tryParse(tableValue(col, l) ?? '') ?? 0];
        }
      }
      return const [];
    }

    final n = name.toLowerCase();
    final style = n == 'wizard'
        ? 'spellbook'
        : const {'bard', 'sorcerer', 'warlock'}.contains(n)
        ? 'known'
        : column('known').isNotEmpty
        ? 'known'
        : 'prepared';
    return SpellcastingDef(
      type: casterType,
      ability: spellAbility!,
      style: style,
      cantrips: column('cantrip'),
      prepared: column('prepared').isNotEmpty ? column('prepared') : column('known'),
      spellbook: style == 'spellbook' ? [6, for (var i = 0; i < 19; i++) 2] : const [],
    );
  }

  /// Value of a class table column at a level, using the closest lower level.
  String? tableValue(String column, int level) {
    final col = table[column];
    if (col == null) return null;
    String? value;
    var best = 0;
    for (final e in col.entries) {
      final l = int.tryParse(e.key) ?? 0;
      if (l <= level && l >= best) {
        best = l;
        value = e.value;
      }
    }
    return value;
  }
}

class Trait {
  final String name, text;
  Trait(this.name, this.text);
  factory Trait.fromJson(Map<String, dynamic> j) => Trait(_str(j['name']), _str(j['text']));
  Map<String, dynamic> toJson() => {'name': name, 'text': text};
}

class SpeciesDef extends Entry {
  @override
  final String id, name, source;
  final String size;
  final int speed;
  final int darkvision;
  final String text;
  final List<Trait> traits;
  SpeciesDef({
    required this.id,
    required this.name,
    required this.source,
    this.size = 'Medium',
    this.speed = 30,
    this.darkvision = 0,
    this.text = '',
    required this.traits,
  });

  factory SpeciesDef.fromJson(Map<String, dynamic> j) => SpeciesDef(
    id: _str(j['id']),
    name: _str(j['name']),
    source: _str(j['source']),
    size: _str(j['size']),
    speed: _int(j['speed'], 30),
    darkvision: _int(j['darkvision']),
    text: _str(j['text']),
    traits: ((j['traits'] as List?) ?? []).map((e) => Trait.fromJson(e)).toList(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'source': source,
    'size': size,
    'speed': speed,
    'darkvision': darkvision,
    'text': text,
    'traits': traits.map((t) => t.toJson()).toList(),
  };
}

class BackgroundDef extends Entry {
  @override
  final String id, name, source;

  /// The three abilities the background can raise (2024 rules).
  final List<String> abilities;
  final List<String> skills;
  final String tools, feat, equipment, text;
  BackgroundDef({
    required this.id,
    required this.name,
    required this.source,
    required this.abilities,
    required this.skills,
    this.tools = '',
    this.feat = '',
    this.equipment = '',
    this.text = '',
  });

  factory BackgroundDef.fromJson(Map<String, dynamic> j) => BackgroundDef(
    id: _str(j['id']),
    name: _str(j['name']),
    source: _str(j['source']),
    abilities: _strings(j['abilities']),
    skills: _strings(j['skills']),
    tools: _str(j['tools']),
    feat: _str(j['feat']),
    equipment: _str(j['equipment']),
    text: _str(j['text']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'source': source,
    'abilities': abilities,
    'skills': skills,
    'tools': tools,
    'feat': feat,
    'equipment': equipment,
    'text': text,
  };
}

class FeatDef extends Entry {
  @override
  final String id, name, source;
  final String category, prerequisite, text;
  FeatDef({
    required this.id,
    required this.name,
    required this.source,
    this.category = '',
    this.prerequisite = '',
    this.text = '',
  });

  factory FeatDef.fromJson(Map<String, dynamic> j) => FeatDef(
    id: _str(j['id']),
    name: _str(j['name']),
    source: _str(j['source']),
    category: _str(j['category']),
    prerequisite: _str(j['prerequisite']),
    text: _str(j['text']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'source': source,
    'category': category,
    'prerequisite': prerequisite,
    'text': text,
  };
}

class SpellDef extends Entry {
  @override
  final String id, name, source;
  final int level;
  final String school, castingTime, range, components, duration, text, higherLevel;
  final bool concentration, ritual;
  final List<String> classes;
  SpellDef({
    required this.id,
    required this.name,
    required this.source,
    required this.level,
    this.school = '',
    this.castingTime = '',
    this.range = '',
    this.components = '',
    this.duration = '',
    this.concentration = false,
    this.ritual = false,
    this.classes = const [],
    this.text = '',
    this.higherLevel = '',
  });

  factory SpellDef.fromJson(Map<String, dynamic> j) => SpellDef(
    id: _str(j['id']),
    name: _str(j['name']),
    source: _str(j['source']),
    level: _int(j['level']),
    school: _str(j['school']),
    castingTime: _str(j['castingTime']),
    range: _str(j['range']),
    components: _str(j['components']),
    duration: _str(j['duration']),
    concentration: j['concentration'] == true,
    ritual: j['ritual'] == true,
    classes: _strings(j['classes']),
    text: _str(j['text']),
    higherLevel: _str(j['higherLevel']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'source': source,
    'level': level,
    'school': school,
    'castingTime': castingTime,
    'range': range,
    'components': components,
    'duration': duration,
    'concentration': concentration,
    'ritual': ritual,
    'classes': classes,
    'text': text,
    'higherLevel': higherLevel,
  };
}

class WeaponInfo {
  final String damage, damageType, mastery, range;
  final List<String> properties;
  final bool martial, ranged;
  WeaponInfo({
    this.damage = '',
    this.damageType = '',
    this.properties = const [],
    this.mastery = '',
    this.martial = false,
    this.ranged = false,
    this.range = '',
  });

  bool get finesse => properties.any((p) => p.toLowerCase().startsWith('finesse'));

  factory WeaponInfo.fromJson(Map<String, dynamic> j) => WeaponInfo(
    damage: _str(j['damage']),
    damageType: _str(j['damageType']),
    properties: _strings(j['properties']),
    mastery: _str(j['mastery']),
    martial: j['martial'] == true,
    ranged: j['ranged'] == true,
    range: _str(j['range']),
  );

  Map<String, dynamic> toJson() => {
    'damage': damage,
    'damageType': damageType,
    'properties': properties,
    'mastery': mastery,
    'martial': martial,
    'ranged': ranged,
    'range': range,
  };
}

class ArmorInfo {
  /// light, medium, heavy or shield.
  final String type;
  final int ac;
  final bool addDex;
  final int? dexCap;
  final bool stealthDisadvantage;
  final int? strength;
  ArmorInfo({
    required this.type,
    required this.ac,
    this.addDex = false,
    this.dexCap,
    this.stealthDisadvantage = false,
    this.strength,
  });

  factory ArmorInfo.fromJson(Map<String, dynamic> j) => ArmorInfo(
    type: _str(j['type']).toLowerCase(),
    ac: _int(j['ac']),
    addDex: j['addDex'] == true,
    dexCap: j['dexCap'] == null ? null : _int(j['dexCap']),
    stealthDisadvantage: j['stealthDisadvantage'] == true,
    strength: j['strength'] == null ? null : _int(j['strength']),
  );

  Map<String, dynamic> toJson() => {
    'type': type,
    'ac': ac,
    'addDex': addDex,
    'dexCap': dexCap,
    'stealthDisadvantage': stealthDisadvantage,
    'strength': strength,
  };
}

class ItemDef extends Entry {
  @override
  final String id, name, source;
  final String category, text;
  final double? cost, weight;
  final WeaponInfo? weapon;
  final ArmorInfo? armor;

  /// Item groups from the data, e.g. instrument, artisan, gaming,
  /// focus-arcane, focus-druidic, focus-holy. See [Compendium.itemKinds].
  final List<String> kinds;
  ItemDef({
    required this.id,
    required this.name,
    required this.source,
    this.category = '',
    this.cost,
    this.weight,
    this.text = '',
    this.weapon,
    this.armor,
    this.kinds = const [],
  });

  factory ItemDef.fromJson(Map<String, dynamic> j) => ItemDef(
    id: _str(j['id']),
    name: _str(j['name']),
    source: _str(j['source']),
    category: _str(j['category']),
    cost: (j['cost'] as num?)?.toDouble(),
    weight: (j['weight'] as num?)?.toDouble(),
    text: _str(j['text']),
    weapon: j['weapon'] is Map ? WeaponInfo.fromJson(Map<String, dynamic>.from(j['weapon'])) : null,
    armor: j['armor'] is Map ? ArmorInfo.fromJson(Map<String, dynamic>.from(j['armor'])) : null,
    kinds: _strings(j['kinds']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'source': source,
    'category': category,
    'cost': cost,
    'weight': weight,
    'text': text,
    if (weapon != null) 'weapon': weapon!.toJson(),
    if (armor != null) 'armor': armor!.toJson(),
    if (kinds.isNotEmpty) 'kinds': kinds,
  };
}

/// A piece of rules text for the rules lookup: a condition, disease,
/// action, variant rule or rules chapter section.
class RuleDef extends Entry {
  @override
  final String id, name, source;

  /// Condition, Disease, Status, Action, Variant rule, or "Rules: (chapter)".
  final String category;
  final String text;
  RuleDef({required this.id, required this.name, required this.source, required this.category, this.text = ''});

  factory RuleDef.fromJson(Map<String, dynamic> j) => RuleDef(
    id: _str(j['id']),
    name: _str(j['name']),
    source: _str(j['source']),
    category: _str(j['category']),
    text: _str(j['text']),
  );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'source': source, 'category': category, 'text': text};
}

/// The full text of a book, as chapters made of sections.
/// Book kinds, as tabs on the Books screen.
const bookCategories = {'rules': 'Rulebooks', 'adventure': 'Adventures', 'accessory': 'Accessories'};

/// The category for a book's "group" in the external source's books.json
/// (DM screens, cookbooks and crafting books are accessories).
String bookCategoryForGroup(String? group) => switch (group) {
  'screen' || 'recipe' || 'homecraft' || 'deck' || 'accessory' => 'accessory',
  _ => 'rules',
};

class BookDef extends Entry {
  @override
  final String id, name, source;
  final List<BookChapter> chapters;

  /// What kind of book: see [bookCategories].
  final String category;
  BookDef({
    required this.id,
    required this.name,
    required this.source,
    required this.chapters,
    this.category = 'rules',
  });

  bool get adventure => category == 'adventure';

  BookDef copyWith({String? name, String? category}) =>
      BookDef(id: id, name: name ?? this.name, source: source, chapters: chapters, category: category ?? this.category);

  factory BookDef.fromJson(Map<String, dynamic> j) => BookDef(
    id: _str(j['id']),
    name: _str(j['name']),
    source: _str(j['source']),
    chapters: ((j['chapters'] as List?) ?? []).map((e) => BookChapter.fromJson(Map<String, dynamic>.from(e))).toList(),
    category: j['category']?.toString() ?? (j['adventure'] == true ? 'adventure' : 'rules'),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'source': source,
    'chapters': chapters.map((c) => c.toJson()).toList(),
    if (category != 'rules') 'category': category,
  };
}

class BookChapter {
  final String name;

  /// (section name, markdown text); the first may be the chapter's untitled opening.
  final List<(String, String)> sections;
  BookChapter(this.name, this.sections);

  factory BookChapter.fromJson(Map<String, dynamic> j) => BookChapter(_str(j['name']), [
    for (final s in (j['sections'] as List? ?? const []).whereType<Map>()) (_str(s['name']), _str(s['text'])),
  ]);

  Map<String, dynamic> toJson() => {
    'name': name,
    'sections': [
      for (final (n, t) in sections) {'name': n, 'text': t},
    ],
  };
}

/// Information about one data source (one bundled or imported file).
class SourceInfo {
  final String id;
  final String name;
  final String license;
  final String attribution;
  final bool builtIn;
  SourceInfo({required this.id, required this.name, this.license = '', this.attribution = '', this.builtIn = false});
}

/// One loaded data file in the app's compendium format.
class SourcePack {
  final SourceInfo info;
  final List<ClassDef> classes;
  final List<SpeciesDef> species;
  final List<BackgroundDef> backgrounds;
  final List<FeatDef> feats;
  final List<SpellDef> spells;
  final List<ItemDef> items;
  final List<RuleDef> rules;
  final List<BookDef> books;

  /// Where this pack is stored on disk (null for the bundled SRD).
  final String? path;

  /// Full names of the book sources in this pack, e.g. "XPHB" -> "Player's Handbook (2024)".
  final Map<String, String> bookNames;

  /// Sources the data itself marks as partnered (third-party) content.
  final Set<String> partnered;

  /// Sources from homebrew files (they describe themselves in `_meta`).
  final Set<String> homebrew;

  SourceKind kindOf(String source) => sourceKind(source, partnered, homebrew);

  /// Ids of entries replaced by a newer printing (e.g. a 2014 spell that has
  /// a 2024 version). They still work for existing characters but are hidden
  /// from choices by default.
  final Set<String> superseded;

  /// Where an import came from, so it can be refreshed: for GitHub imports
  /// {type: github, kind: data|homebrew, owner, repo, ref, path, sha,
  /// files (homebrew paths), books (kept sources), importId}. Null otherwise.
  final Map<String, dynamic>? origin;

  SourcePack withOrigin(Map<String, dynamic>? o) => SourcePack.fromJson(toJson()..['origin'] = o, path: path);

  SourcePack({
    required this.info,
    this.classes = const [],
    this.species = const [],
    this.backgrounds = const [],
    this.feats = const [],
    this.spells = const [],
    this.items = const [],
    this.rules = const [],
    this.books = const [],
    this.path,
    this.bookNames = const {},
    this.partnered = const {},
    this.homebrew = const {},
    this.superseded = const {},
    this.origin,
  });

  int get entryCount =>
      classes.length +
      species.length +
      backgrounds.length +
      feats.length +
      spells.length +
      items.length +
      rules.length +
      books.length;

  /// The distinct book sources ("XPHB", "SRD5.2"...) found in this pack.
  Set<String> get bookSources => {
    for (final e in <Entry>[...classes, ...species, ...backgrounds, ...feats, ...spells, ...items, ...rules, ...books])
      e.source,
  };

  static List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) f) =>
      ((v as List?) ?? []).map((e) => f(Map<String, dynamic>.from(e as Map))).toList();

  factory SourcePack.fromJson(Map<String, dynamic> j, {bool builtIn = false, String? path}) {
    final s = (j['source'] as Map?) ?? {};
    return SourcePack(
      info: SourceInfo(
        id: _str(s['id']),
        name: _str(s['name']),
        license: _str(s['license']),
        attribution: _str(s['attribution']),
        builtIn: builtIn,
      ),
      classes: _list(j['classes'], ClassDef.fromJson),
      species: _list(j['species'], SpeciesDef.fromJson),
      backgrounds: _list(j['backgrounds'], BackgroundDef.fromJson),
      feats: _list(j['feats'], FeatDef.fromJson),
      spells: _list(j['spells'], SpellDef.fromJson),
      items: _list(j['items'], ItemDef.fromJson),
      rules: _list(j['rules'], RuleDef.fromJson),
      books: _list(j['books'], BookDef.fromJson),
      path: path,
      bookNames: ((j['bookNames'] as Map?) ?? {}).map((k, v) => MapEntry(k.toString(), v.toString())),
      partnered: {...((j['partnered'] as List?) ?? []).map((e) => e.toString())},
      homebrew: {...((j['homebrew'] as List?) ?? []).map((e) => e.toString())},
      superseded: {...((j['superseded'] as List?) ?? []).map((e) => e.toString())},
      origin: j['origin'] is Map ? Map<String, dynamic>.from(j['origin']) : null,
    );
  }

  /// A copy holding only entries from the given book sources. Subclasses
  /// from a kept book whose class is not kept stay attached to a hidden
  /// "carrier" class so they can still be used with a same-named class.
  SourcePack onlySources(Set<String> keep, {required SourceInfo info}) {
    bool k(Entry e) => keep.contains(e.source);
    final classes = <ClassDef>[];
    for (final c in this.classes) {
      final subs = c.subclasses.where(k).toList();
      if (k(c)) {
        classes.add(ClassDef.fromJson(c.toJson()..['subclasses'] = subs.map((s) => s.toJson()).toList()));
      } else if (subs.isNotEmpty) {
        classes.add(
          ClassDef.fromJson(
            c.toJson()
              ..['features'] = []
              ..['table'] = {}
              ..['subclasses'] = subs.map((s) => s.toJson()).toList()
              ..['subclassOnly'] = true,
          ),
        );
      }
    }
    return SourcePack(
      info: info,
      classes: classes,
      species: species.where(k).toList(),
      backgrounds: backgrounds.where(k).toList(),
      feats: feats.where(k).toList(),
      spells: spells.where((s) => s.level < 0 || k(s)).toList(),
      items: items.where(k).toList(),
      rules: rules.where(k).toList(),
      books: books.where(k).toList(),
      bookNames: {for (final s in keep) s: bookNames[s] ?? s},
      partnered: partnered.intersection(keep),
      homebrew: homebrew.intersection(keep),
      superseded: {
        for (final id in superseded)
          if (keep.any((s) => id.endsWith('|${s.toLowerCase()}'))) id,
      },
    );
  }

  /// Book sources counted by entries, for choosing what to keep.
  Map<String, int> get sourceCounts {
    final out = <String, int>{};
    void add(String s) => out[s] = (out[s] ?? 0) + 1;
    for (final c in classes) {
      // A hidden carrier class only holds subclasses; it isn't from that book.
      if (!c.subclassOnly) add(c.source);
      for (final s in c.subclasses) {
        add(s.source);
      }
    }
    for (final e in <Entry>[...species, ...backgrounds, ...feats, ...items, ...rules, ...books]) {
      add(e.source);
    }
    for (final s in spells) {
      if (s.level >= 0) add(s.source);
    }
    return out;
  }

  Map<String, dynamic> toJson() => {
    'format': '5e-sheet-compendium',
    'version': 1,
    'source': {'id': info.id, 'name': info.name, 'license': info.license, 'attribution': info.attribution},
    'classes': classes.map((e) => e.toJson()).toList(),
    'species': species.map((e) => e.toJson()).toList(),
    'backgrounds': backgrounds.map((e) => e.toJson()).toList(),
    'feats': feats.map((e) => e.toJson()).toList(),
    'spells': spells.map((e) => e.toJson()).toList(),
    'items': items.map((e) => e.toJson()).toList(),
    if (rules.isNotEmpty) 'rules': rules.map((e) => e.toJson()).toList(),
    if (books.isNotEmpty) 'books': books.map((e) => e.toJson()).toList(),
    if (bookNames.isNotEmpty) 'bookNames': bookNames,
    if (partnered.isNotEmpty) 'partnered': partnered.toList(),
    if (homebrew.isNotEmpty) 'homebrew': homebrew.toList(),
    if (superseded.isNotEmpty) 'superseded': superseded.toList(),
    if (origin != null) 'origin': origin,
  };
}

/// All loaded sources merged together, with lookups by id.
class Compendium {
  final List<SourcePack> packs;
  final Map<String, ClassDef> _classes = {};
  final Map<String, SpeciesDef> _species = {};
  final Map<String, BackgroundDef> _backgrounds = {};
  final Map<String, FeatDef> _feats = {};
  final Map<String, SpellDef> _spells = {};
  final Map<String, ItemDef> _items = {};
  final Map<String, RuleDef> _rules = {};
  final Map<String, BookDef> _books = {};

  Compendium(this.packs) {
    for (final p in packs) {
      _superseded.addAll(p.superseded);
      for (final e in p.classes) {
        final existing = _classes[e.id];
        if (existing != null) {
          // Subclasses for the same class can come from different files.
          final merged = {for (final s in existing.subclasses) s.id: s, for (final s in e.subclasses) s.id: s};
          final base = e.subclassOnly && !existing.subclassOnly ? existing : e;
          _classes[e.id] = ClassDef.fromJson(
            base.toJson()..['subclasses'] = merged.values.map((s) => s.toJson()).toList(),
          );
        } else {
          _classes[e.id] = e;
        }
      }
      for (final e in p.species) {
        _species[e.id] = e;
      }
      for (final e in p.backgrounds) {
        _backgrounds[e.id] = e;
      }
      for (final e in p.feats) {
        _feats[e.id] = e;
      }
      for (final e in p.spells) {
        if (e.level < 0) {
          // A class-list-only entry (from 5e.tools spells/sources.json).
          (_spellClassLists[e.id] ??= {}).addAll(e.classes);
        } else {
          _spells[e.id] = e;
        }
      }
      for (final e in p.items) {
        _items[e.id] = e;
      }
      for (final e in p.rules) {
        _rules[e.id] = e;
      }
      for (final e in p.books) {
        // Show the book's full name rather than its code.
        _books[e.id] = e.name == e.source && p.bookNames[e.source] != null
            ? e.copyWith(name: p.bookNames[e.source])
            : e;
      }
    }
    _spellClassLists.forEach((id, names) {
      final s = _spells[id];
      if (s == null) return;
      final merged = {...s.classes, ...names}.toList()..sort();
      _spells[id] = SpellDef.fromJson(s.toJson()..['classes'] = merged);
    });
    // The SRD 5.2 is a subset of the 2024 core books, so when those are
    // imported their fuller entries replace the SRD's in choices. Same-named
    // entries from the 2014 core books are replaced too, which also covers
    // imports made before reprint links were recorded.
    for (final list in <Iterable<Entry>>[
      _classes.values,
      [for (final c in _classes.values) ...c.subclasses],
      _species.values,
      _backgrounds.values,
      _feats.values,
      _spells.values,
      _items.values,
    ]) {
      final core = {
        for (final e in list)
          if (_core2024.contains(e.source)) e.name.toLowerCase(),
      };
      for (final e in list) {
        if ((e.source == 'SRD5.2' || _core2014.contains(e.source)) && core.contains(e.name.toLowerCase())) {
          _superseded.add(e.id);
        }
      }
    }
  }

  static const _core2024 = {'XPHB', 'XDMG', 'XMM'};
  static const _core2014 = {'PHB', 'DMG', 'MM'};

  final Map<String, Set<String>> _spellClassLists = {};
  final Set<String> _superseded = {};

  /// True when a newer printing of this entry exists (a 2014 entry with a
  /// 2024 version, or an SRD entry also in the imported 2024 core books).
  /// Following the 2024 rules, the newer version is the one offered.
  bool isSuperseded(Entry e) => _superseded.contains(e.id);

  static List<T> _sorted<T extends Entry>(Iterable<T> v) =>
      v.toList()
        ..sort((a, b) => a.name.compareTo(b.name) != 0 ? a.name.compareTo(b.name) : a.source.compareTo(b.source));

  List<ClassDef> get classes => _sorted(_classes.values.where((c) => !c.subclassOnly));
  List<SpeciesDef> get species => _sorted(_species.values);
  List<BackgroundDef> get backgrounds => _sorted(_backgrounds.values);
  List<FeatDef> get feats => _sorted(_feats.values);
  List<SpellDef> get spells => _sorted(_spells.values);
  List<ItemDef> get items => _sorted(_items.values);
  List<RuleDef> get rules => _sorted(_rules.values);
  List<BookDef> get books => _sorted(_books.values);

  ClassDef? classById(String? id) => _classes[id];
  SpeciesDef? speciesById(String? id) => _species[id];
  BackgroundDef? backgroundById(String? id) => _backgrounds[id];
  FeatDef? featById(String? id) => _feats[id];
  SpellDef? spellById(String? id) => _spells[id];
  ItemDef? itemById(String? id) => _items[id];

  /// Subclasses for a class, including those listed under a same-named
  /// class from another book (e.g. an imported XPHB subclass for the SRD
  /// Fighter).
  List<SubclassDef> subclassesFor(String? classId) {
    final c = classById(classId);
    if (c == null) return const [];
    final name = c.name.toLowerCase();
    final out = <String, SubclassDef>{};
    for (final other in _classes.values) {
      if (other.name.toLowerCase() != name) continue;
      for (final s in other.subclasses) {
        out[s.id] = s;
      }
    }
    return _sorted(out.values);
  }

  SubclassDef? subclass(String? classId, String? subclassId) {
    if (subclassId == null) return null;
    for (final s in subclassesFor(classId)) {
      if (s.id == subclassId) return s;
    }
    return null;
  }

  /// A variant of another class, such as World of Warcraft's Mage (built on
  /// the Wizard): marked as a reskin in the data, or having exactly the same
  /// features as a class from another book.
  bool isVariant(ClassDef c) => c.reskinOf.isNotEmpty || _variants.contains(c.id);

  late final Set<String> _variants = () {
    final groups = <String, List<ClassDef>>{};
    for (final c in _classes.values) {
      if (c.subclassOnly || c.features.isEmpty) continue;
      final key = c.features.map((f) => '${f.name}@${f.levels.join(',')}').join('|');
      (groups[key] ??= []).add(c);
    }
    final out = <String>{};
    int rank(ClassDef c) => c.reskinOf.isNotEmpty
        ? 3
        : _core2024.contains(c.source)
        ? 0
        : (c.source == 'SRD5.2' || _core2014.contains(c.source))
        ? 1
        : 2;
    for (final g in groups.values) {
      if (g.length < 2) continue;
      g.sort((a, b) => rank(a) != rank(b) ? rank(a).compareTo(rank(b)) : a.source.compareTo(b.source));
      out.addAll(g.skip(1).map((c) => c.id));
    }
    // Variants that add a few features of their own (e.g. WoW's Death
    // Knight on the Paladin) still share most features with a core class.
    final core = _classes.values.where((c) => rank(c) <= 1 && c.features.isNotEmpty).toList();
    for (final c in _classes.values) {
      if (rank(c) != 2 || c.features.isEmpty || out.contains(c.id)) continue;
      final mine = {for (final f in c.features) f.name.toLowerCase()};
      for (final base in core) {
        final theirs = {for (final f in base.features) f.name.toLowerCase()};
        final shared = mine.intersection(theirs).length;
        if (shared / (mine.length < theirs.length ? mine.length : theirs.length) >= 0.65) {
          out.add(c.id);
          break;
        }
      }
    }
    return out;
  }();

  /// A sidekick class (also recognised by name in imports made before the
  /// flag was recorded).
  bool isSidekick(ClassDef c) => c.sidekick || c.name.toLowerCase().endsWith(' sidekick');

  /// Filters for class lists: replaced versions, reskins and sidekicks are
  /// hidden by default.
  List<(String, bool Function(ClassDef))> get classFilters => [
    ('Hide versions replaced by 2024 rules', (c) => !isSuperseded(c)),
    ('Hide variants', (c) => !isVariant(c)),
    ('Hide sidekicks', (c) => !isSidekick(c)),
  ];

  /// The groups an item belongs to, used for "of your choice" equipment.
  /// Uses the kinds recorded on import, plus the standard 2024 item names
  /// for data that has none (such as the SRD).
  Set<String> itemKinds(ItemDef i) {
    final out = {...i.kinds};
    final w = i.weapon;
    if (w != null) {
      final cat = w.martial ? 'martial' : 'simple';
      out.add('weapon-$cat');
      if (!w.ranged) out.add('weapon-$cat-melee');
    }
    if (out.isEmpty) {
      var n = i.name.toLowerCase().replaceAll(RegExp(r'\(.*?\)?$'), '').replaceAll(')', '').trim();
      n = n.replaceFirst(RegExp(r'^(musical instrument|gaming set|holy symbol|arcane focus|druidic focus),\s*'), '');
      for (final e in _kindNames.entries) {
        if (e.value.contains(n)) out.add(e.key);
      }
    }
    return out;
  }

  static const _kindNames = {
    'instrument': {'bagpipes', 'drum', 'dulcimer', 'flute', 'horn', 'lute', 'lyre', 'pan flute', 'shawm', 'viol'},
    'gaming': {
      'dice',
      'dice set',
      'dragonchess',
      'dragonchess set',
      'playing cards',
      'playing card set',
      'three-dragon ante',
      'three-dragon ante set',
    },
    'artisan': {
      "alchemist's supplies",
      "brewer's supplies",
      "calligrapher's supplies",
      "carpenter's tools",
      "cartographer's tools",
      "cobbler's tools",
      "cook's utensils",
      "glassblower's tools",
      "jeweler's tools",
      "leatherworker's tools",
      "mason's tools",
      "painter's supplies",
      "potter's tools",
      "smith's tools",
      "tinker's tools",
      "weaver's tools",
      "woodcarver's tools",
    },
    'focus-arcane': {'crystal', 'orb', 'rod', 'staff', 'wand'},
    'focus-druidic': {'sprig of mistletoe', 'wooden staff', 'yew wand'},
    'focus-holy': {'amulet', 'emblem', 'reliquary'},
  };

  /// Finds a feat by its display name, e.g. "Magic Initiate (Cleric)" -> Magic Initiate.
  FeatDef? featByName(String name) {
    final base = name.split('(').first.trim().toLowerCase();
    FeatDef? fallback;
    for (final f in feats) {
      if (f.name.toLowerCase() != base) continue;
      if (!isSuperseded(f)) return f;
      fallback ??= f;
    }
    return fallback;
  }
}
