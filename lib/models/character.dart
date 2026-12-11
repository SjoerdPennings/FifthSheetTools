import '../data/compendium.dart';
import 'rules.dart';

/// File format marker for exported characters.
const characterFormat = '5e-sheet-character';
const characterFormatVersion = 1;
const characterFileExtension = 'dndchar';

Map<String, int> _intMap(Object? v) =>
    ((v as Map?) ?? {}).map((k, val) => MapEntry(k.toString(), (val as num?)?.toInt() ?? 0));

List<String> _strings(Object? v) => (v as List?)?.map((e) => e.toString()).toList() ?? [];

Ref? _ref(Object? v) => v is Map ? Ref.fromJson(Map<String, dynamic>.from(v)) : null;

class ClassLevel {
  Ref ref;
  Ref? subclass;
  int level;

  /// Hit points rolled or taken per level after 1st (for this class).
  /// Empty means "use the average".
  List<int> hpRolls;

  ClassLevel({required this.ref, this.subclass, this.level = 1, List<int>? hpRolls}) : hpRolls = hpRolls ?? [];

  factory ClassLevel.fromJson(Map<String, dynamic> j) => ClassLevel(
    ref: _ref(j['class'])!,
    subclass: _ref(j['subclass']),
    level: (j['level'] as num?)?.toInt() ?? 1,
    hpRolls: ((j['hpRolls'] as List?) ?? []).map((e) => (e as num).toInt()).toList(),
  );

  Map<String, dynamic> toJson() => {
    'class': ref.toJson(),
    if (subclass != null) 'subclass': subclass!.toJson(),
    'level': level,
    if (hpRolls.isNotEmpty) 'hpRolls': hpRolls,
  };
}

class InventoryItem {
  String name;
  Ref? ref;
  int quantity;
  bool equipped;
  String notes;
  InventoryItem({required this.name, this.ref, this.quantity = 1, this.equipped = false, this.notes = ''});

  factory InventoryItem.fromJson(Map<String, dynamic> j) => InventoryItem(
    name: j['name']?.toString() ?? '',
    ref: _ref(j['ref']),
    quantity: (j['quantity'] as num?)?.toInt() ?? 1,
    equipped: j['equipped'] == true,
    notes: j['notes']?.toString() ?? '',
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    if (ref != null) 'ref': ref!.toJson(),
    'quantity': quantity,
    'equipped': equipped,
    if (notes.isNotEmpty) 'notes': notes,
  };
}

class KnownSpell {
  Ref ref;
  int level;

  /// For spellbook casters: prepared today. Other casters' spells are
  /// always ready to cast.
  bool prepared;

  /// The class (or subclass) this spell belongs to, or null for spells from
  /// feats, species, items and so on.
  String? casterId;

  /// Always prepared (from a subclass or feature): doesn't count against
  /// the class's limit.
  bool alwaysPrepared;

  KnownSpell({
    required this.ref,
    required this.level,
    this.prepared = false,
    this.casterId,
    this.alwaysPrepared = false,
  });

  factory KnownSpell.fromJson(Map<String, dynamic> j) => KnownSpell(
    ref: _ref(j['spell'])!,
    level: (j['level'] as num?)?.toInt() ?? 0,
    prepared: j['prepared'] == true,
    casterId: j['caster']?.toString(),
    alwaysPrepared: j['always'] == true,
  );

  Map<String, dynamic> toJson() => {
    'spell': ref.toJson(),
    'level': level,
    'prepared': prepared,
    if (casterId != null) 'caster': casterId,
    if (alwaysPrepared) 'always': true,
  };
}

/// One spellcasting class (or subclass) of a character, with its numbers
/// at the character's current level.
class Caster {
  /// The class id, or the subclass id for subclass casters.
  final String id;
  final String name;
  final int level;
  final SpellcastingDef def;
  final Character c;
  Caster(this.id, this.name, this.level, this.def, this.c);

  String get ability => def.ability;
  int get saveDc => 8 + c.proficiency + c.mod(ability);
  int get attack => c.proficiency + c.mod(ability);

  /// The class whose spell list this caster picks from.
  String get spellList => def.spellList.isNotEmpty ? def.spellList : name;

  int get cantripMax => SpellcastingDef.at(def.cantrips, level);

  /// Prepared (or known) spells of level 1+, or null when there is no limit
  /// in the data.
  int? get preparedMax {
    final fromList = SpellcastingDef.at(def.prepared, level);
    if (fromList > 0 || def.prepared.isNotEmpty) return fromList;
    if (def.formula.isNotEmpty) return _formula(def.formula);
    return null;
  }

  /// Spells that should be in a Wizard's spellbook by now.
  int get spellbookSize {
    var n = 0;
    for (var l = 0; l < level && l < def.spellbook.length; l++) {
      n += def.spellbook[l];
    }
    return n;
  }

  int _formula(String f) {
    var total = 0;
    for (final term in f.split('+')) {
      var t = term.trim().replaceAll('<\$level\$>', '$level');
      final mod = RegExp(r'<\$(\w{3})_mod\$>').firstMatch(t);
      if (mod != null) t = t.replaceFirst(mod[0]!, '${c.mod(mod[1]!)}');
      final parts = t.split('/');
      var v = int.tryParse(parts.first.trim()) ?? 0;
      if (parts.length > 1) v = v ~/ (int.tryParse(parts[1].trim()) ?? 1);
      total += v;
    }
    return total < 1 ? 1 : total;
  }

  /// Highest spell level this class can prepare, counted as if it were the
  /// character's only class (2024 multiclass rule).
  int get maxSpellLevel {
    if (def.type == 'pact') return pactSlots(level).$2;
    final slots = spellSlots(casterLevel([(def.type, level)]));
    var m = 0;
    for (var i = 0; i < 9; i++) {
      if (slots[i] > 0) m = i + 1;
    }
    return m;
  }

  /// When the player may change this class's spells.
  String get changeRule {
    final n = name.toLowerCase();
    return switch (def.style) {
      'spellbook' =>
        'Prepare spells from your spellbook; change them after a Long Rest. '
            'Each level adds ${def.spellbook.length > 1 ? def.spellbook[1] : 2} spells to your spellbook.',
      'known' => 'When you gain a level you can replace one of these spells with another from the $spellList list.',
      _ when (n == 'paladin' || n == 'ranger') && def.formula.isEmpty =>
        'After a Long Rest you can replace one prepared spell with another from the $spellList list.',
      _ => 'After a Long Rest you can change any of your prepared spells.',
    };
  }

  /// Spells of this caster ([effective] maps spells without a caster).
  List<KnownSpell> spells(String? Function(KnownSpell) effective) => [
    for (final k in c.spells)
      if (effective(k) == id) k,
  ];
}

/// A player character. Everything here is the player's own choices and
/// numbers. Game content is referenced by [Ref] (id, name, source) and
/// looked up in the local compendium when shown, so exported files never
/// contain text from imported books.
class Character {
  String id;
  String name;
  String playerName;
  String alignment;
  DateTime createdAt;
  DateTime updatedAt;

  Ref? species;
  Ref? background;
  List<ClassLevel> classes;
  List<Ref> feats;

  /// Base ability scores before background bonuses.
  Map<String, int> baseScores;

  /// Background ability score increases, e.g. {"str": 2, "con": 1}.
  Map<String, int> backgroundBonus;

  /// Other increases (Ability Score Improvement feats, items...).
  Map<String, int> otherBonus;

  List<String> skillProficiencies;
  List<String> expertise;
  List<String> extraSaveProficiencies;
  String toolProficiencies;
  String languages;

  int? maxHpOverride;
  int currentHp;
  int tempHp;
  int hitDiceUsed;
  int deathSuccesses;
  int deathFailures;
  bool heroicInspiration;

  /// Bonus to AC on top of what is calculated (magic items, Defense style...).
  int acBonus;

  List<InventoryItem> inventory;
  Map<String, int> currency;

  List<KnownSpell> spells;

  /// Expended slots for levels 1..9, plus index 9 for pact slots.
  List<int> slotsUsed;

  String appearance;
  String personality;
  String backstory;
  String notes;

  Character({
    required this.id,
    this.name = '',
    this.playerName = '',
    this.alignment = '',
    DateTime? createdAt,
    DateTime? updatedAt,
    this.species,
    this.background,
    List<ClassLevel>? classes,
    List<Ref>? feats,
    Map<String, int>? baseScores,
    Map<String, int>? backgroundBonus,
    Map<String, int>? otherBonus,
    List<String>? skillProficiencies,
    List<String>? expertise,
    List<String>? extraSaveProficiencies,
    this.toolProficiencies = '',
    this.languages = 'Common',
    this.maxHpOverride,
    this.currentHp = 0,
    this.tempHp = 0,
    this.hitDiceUsed = 0,
    this.deathSuccesses = 0,
    this.deathFailures = 0,
    this.heroicInspiration = false,
    this.acBonus = 0,
    List<InventoryItem>? inventory,
    Map<String, int>? currency,
    List<KnownSpell>? spells,
    List<int>? slotsUsed,
    this.appearance = '',
    this.personality = '',
    this.backstory = '',
    this.notes = '',
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now(),
       classes = classes ?? [],
       feats = feats ?? [],
       baseScores = baseScores ?? {for (final a in abilities) a: 10},
       backgroundBonus = backgroundBonus ?? {},
       otherBonus = otherBonus ?? {},
       skillProficiencies = skillProficiencies ?? [],
       expertise = expertise ?? [],
       extraSaveProficiencies = extraSaveProficiencies ?? [],
       inventory = inventory ?? [],
       currency = currency ?? {'cp': 0, 'sp': 0, 'ep': 0, 'gp': 0, 'pp': 0},
       spells = spells ?? [],
       slotsUsed = slotsUsed ?? List.filled(10, 0);

  int get totalLevel => classes.fold(0, (s, c) => s + c.level);

  int score(String ability) =>
      (baseScores[ability] ?? 10) + (backgroundBonus[ability] ?? 0) + (otherBonus[ability] ?? 0);

  int mod(String ability) => abilityMod(score(ability));

  int get proficiency => proficiencyBonus(totalLevel);

  /// All game content this character points at, for "missing data" checks.
  Iterable<Ref> get references sync* {
    if (species != null) yield species!;
    if (background != null) yield background!;
    for (final c in classes) {
      yield c.ref;
      if (c.subclass != null) yield c.subclass!;
    }
    yield* feats;
    for (final s in spells) {
      yield s.ref;
    }
    for (final i in inventory) {
      if (i.ref != null) yield i.ref!;
    }
  }

  String get summary {
    final cls = classes
        .map((c) => '${c.ref.name}${c.subclass != null ? ' (${c.subclass!.name})' : ''} ${c.level}')
        .join(' / ');
    return [species?.name, cls].where((s) => s != null && s.isNotEmpty).join(' · ');
  }

  factory Character.fromJson(Map<String, dynamic> j) {
    final slots = ((j['slotsUsed'] as List?) ?? []).map((e) => (e as num).toInt()).toList();
    while (slots.length < 10) {
      slots.add(0);
    }
    return Character(
      id: j['id']?.toString() ?? '',
      name: j['name']?.toString() ?? '',
      playerName: j['playerName']?.toString() ?? '',
      alignment: j['alignment']?.toString() ?? '',
      createdAt: DateTime.tryParse(j['createdAt']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(j['updatedAt']?.toString() ?? ''),
      species: _ref(j['species']),
      background: _ref(j['background']),
      classes: ((j['classes'] as List?) ?? []).map((e) => ClassLevel.fromJson(Map<String, dynamic>.from(e))).toList(),
      feats: ((j['feats'] as List?) ?? []).map((e) => _ref(e)!).toList(),
      baseScores: _intMap(j['baseScores']),
      backgroundBonus: _intMap(j['backgroundBonus']),
      otherBonus: _intMap(j['otherBonus']),
      skillProficiencies: _strings(j['skillProficiencies']),
      expertise: _strings(j['expertise']),
      extraSaveProficiencies: _strings(j['extraSaveProficiencies']),
      toolProficiencies: j['toolProficiencies']?.toString() ?? '',
      languages: j['languages']?.toString() ?? '',
      maxHpOverride: (j['maxHpOverride'] as num?)?.toInt(),
      currentHp: (j['currentHp'] as num?)?.toInt() ?? 0,
      tempHp: (j['tempHp'] as num?)?.toInt() ?? 0,
      hitDiceUsed: (j['hitDiceUsed'] as num?)?.toInt() ?? 0,
      deathSuccesses: (j['deathSuccesses'] as num?)?.toInt() ?? 0,
      deathFailures: (j['deathFailures'] as num?)?.toInt() ?? 0,
      heroicInspiration: j['heroicInspiration'] == true,
      acBonus: (j['acBonus'] as num?)?.toInt() ?? 0,
      inventory: ((j['inventory'] as List?) ?? [])
          .map((e) => InventoryItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      currency: {'cp': 0, 'sp': 0, 'ep': 0, 'gp': 0, 'pp': 0, ..._intMap(j['currency'])},
      spells: ((j['spells'] as List?) ?? []).map((e) => KnownSpell.fromJson(Map<String, dynamic>.from(e))).toList(),
      slotsUsed: slots,
      appearance: j['appearance']?.toString() ?? '',
      personality: j['personality']?.toString() ?? '',
      backstory: j['backstory']?.toString() ?? '',
      notes: j['notes']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'format': characterFormat,
    'version': characterFormatVersion,
    'id': id,
    'name': name,
    'playerName': playerName,
    'alignment': alignment,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    if (species != null) 'species': species!.toJson(),
    if (background != null) 'background': background!.toJson(),
    'classes': classes.map((c) => c.toJson()).toList(),
    'feats': feats.map((f) => f.toJson()).toList(),
    'baseScores': baseScores,
    'backgroundBonus': backgroundBonus,
    'otherBonus': otherBonus,
    'skillProficiencies': skillProficiencies,
    'expertise': expertise,
    'extraSaveProficiencies': extraSaveProficiencies,
    'toolProficiencies': toolProficiencies,
    'languages': languages,
    if (maxHpOverride != null) 'maxHpOverride': maxHpOverride,
    'currentHp': currentHp,
    'tempHp': tempHp,
    'hitDiceUsed': hitDiceUsed,
    'deathSuccesses': deathSuccesses,
    'deathFailures': deathFailures,
    'heroicInspiration': heroicInspiration,
    'acBonus': acBonus,
    'inventory': inventory.map((i) => i.toJson()).toList(),
    'currency': currency,
    'spells': spells.map((s) => s.toJson()).toList(),
    'slotsUsed': slotsUsed,
    'appearance': appearance,
    'personality': personality,
    'backstory': backstory,
    'notes': notes,
  };

  Character copy() => Character.fromJson(toJson());
}

/// A feature shown on the sheet, with where it came from.
class SheetFeature {
  final String name;
  final String origin;
  final int? level;
  final String text;
  SheetFeature(this.name, this.origin, this.level, this.text);
}

class Attack {
  final String name;
  final String toHit;
  final String damage;
  final String notes;
  Attack(this.name, this.toHit, this.damage, this.notes);
}

/// Numbers derived from a character plus the compendium.
class CharacterStats {
  final Character c;
  final Compendium data;
  CharacterStats(this.c, this.data);

  ClassDef? get primaryClass => c.classes.isEmpty ? null : data.classById(c.classes.first.ref.id);

  Set<String> get saveProficiencies => {...?primaryClass?.saves, ...c.extraSaveProficiencies};

  int save(String ability) => c.mod(ability) + (saveProficiencies.contains(ability) ? c.proficiency : 0);

  int skill(String skill) {
    final ability = skills[skill] ?? 'str';
    var bonus = c.mod(ability);
    if (c.expertise.contains(skill)) {
      bonus += c.proficiency * 2;
    } else if (c.skillProficiencies.contains(skill)) {
      bonus += c.proficiency;
    }
    return bonus;
  }

  int get passivePerception => 10 + skill('perception');
  int get initiative => c.mod('dex');

  int get speed => data.speciesById(c.species?.id)?.speed ?? 30;

  int get maxHp {
    if (c.maxHpOverride != null) return c.maxHpOverride!;
    if (c.classes.isEmpty) return 0;
    final con = c.mod('con');
    var hp = 0;
    var first = true;
    for (final cl in c.classes) {
      final die = data.classById(cl.ref.id)?.hitDie ?? 8;
      for (var lvl = 1; lvl <= cl.level; lvl++) {
        if (first) {
          hp += die + con;
          first = false;
        } else {
          final idx = lvl - (identical(cl, c.classes.first) ? 2 : 1);
          final roll = idx >= 0 && idx < cl.hpRolls.length ? cl.hpRolls[idx] : averageHitDie(die);
          hp += roll + con;
        }
      }
    }
    // Dwarven Toughness and similar "+1 per level" traits.
    final sp = data.speciesById(c.species?.id);
    if (sp != null && sp.traits.any((t) => t.text.contains('Hit Point maximum increases by 1'))) {
      hp += c.totalLevel;
    }
    if (c.feats.any((f) => f.name.toLowerCase() == 'tough')) hp += 2 * c.totalLevel;
    return hp < 1 ? 1 : hp;
  }

  /// Hit dice as e.g. {10: 3, 8: 2}.
  Map<int, int> get hitDice {
    final out = <int, int>{};
    for (final cl in c.classes) {
      final die = data.classById(cl.ref.id)?.hitDie ?? 8;
      out[die] = (out[die] ?? 0) + cl.level;
    }
    return out;
  }

  ItemDef? _equipped(bool Function(ArmorInfo a) test) {
    for (final i in c.inventory) {
      if (!i.equipped || i.ref == null) continue;
      final def = data.itemById(i.ref!.id);
      if (def?.armor != null && test(def!.armor!)) return def;
    }
    return null;
  }

  ItemDef? get armor => _equipped((a) => a.type != 'shield');
  ItemDef? get shield => _equipped((a) => a.type == 'shield');

  int get armorClass {
    final dex = c.mod('dex');
    int ac;
    final a = armor?.armor;
    if (a != null) {
      ac = a.ac;
      if (a.addDex) ac += a.dexCap == null ? dex : (dex < a.dexCap! ? dex : a.dexCap!);
    } else {
      ac = 10 + dex;
      // Unarmored Defense.
      final names = c.classes.map((e) => e.ref.name.toLowerCase()).toSet();
      if (names.contains('barbarian')) {
        ac = 10 + dex + c.mod('con');
      } else if (names.contains('monk') && shield == null) {
        ac = 10 + dex + c.mod('wis');
      }
    }
    if (shield != null) ac += shield!.armor!.ac;
    return ac + c.acBonus;
  }

  // ---- Spellcasting ----

  /// Each spellcasting class, plus subclasses that grant spellcasting
  /// (Eldritch Knight, Arcane Trickster).
  List<Caster> get casters {
    final out = <Caster>[];
    for (final cl in c.classes) {
      final def = data.classById(cl.ref.id);
      final casting = def?.casting;
      if (def != null && casting != null) {
        out.add(Caster(def.id, def.name, cl.level, casting, c));
        continue;
      }
      final sub = data.subclass(cl.ref.id, cl.subclass?.id);
      if (sub?.casting != null) out.add(Caster(sub!.id, sub.name, cl.level, sub.casting!, c));
    }
    return out;
  }

  Caster? casterById(String? id) {
    for (final k in casters) {
      if (k.id == id) return k;
    }
    return null;
  }

  /// The caster a spell belongs to. Spells saved before this was recorded are
  /// matched to the first casting class whose list has them.
  String? casterOf(KnownSpell k) {
    final list = casters;
    if (k.casterId != null) return list.any((x) => x.id == k.casterId) ? k.casterId : null;
    if (list.length == 1) return list.first.id;
    final def = data.spellById(k.ref.id);
    for (final x in list) {
      if (def?.classes.any((n) => n.toLowerCase() == x.spellList.toLowerCase()) ?? false) return x.id;
    }
    return null;
  }

  bool get isCaster => casters.isNotEmpty || c.spells.isNotEmpty;

  /// The first casting class's ability, DC and attack (for compact views).
  String? get spellAbility => casters.isEmpty ? null : casters.first.ability;
  int? get spellSaveDc => casters.isEmpty ? null : casters.first.saveDc;
  int? get spellAttack => casters.isEmpty ? null : casters.first.attack;

  List<int> get slots => spellSlots(casterLevel([for (final k in casters) (k.def.type, k.level)]));

  (int, int) get pact {
    var lvl = 0;
    for (final k in casters) {
      if (k.def.type == 'pact') lvl += k.level;
    }
    return pactSlots(lvl);
  }

  // ---- Features ----

  List<SheetFeature> get features {
    final out = <SheetFeature>[];
    final sp = data.speciesById(c.species?.id);
    if (sp != null) {
      for (final t in sp.traits) {
        out.add(SheetFeature(t.name, sp.name, null, t.text));
      }
    }
    for (final cl in c.classes) {
      final def = data.classById(cl.ref.id);
      if (def != null) {
        for (final f in def.features) {
          if (f.level <= cl.level) {
            out.add(SheetFeature(f.name, def.name, f.level, f.text));
          }
        }
      }
      final sub = data.subclass(cl.ref.id, cl.subclass?.id);
      if (sub != null) {
        for (final f in sub.features) {
          if (f.level <= cl.level) {
            out.add(SheetFeature(f.name, sub.name, f.level, f.text));
          }
        }
      }
    }
    for (final f in c.feats) {
      final def = data.featById(f.id);
      out.add(SheetFeature(f.name, 'Feat', null, def?.text ?? ''));
    }
    return out;
  }

  /// Class table columns at the character's level, e.g. "Rages: 3".
  List<(String, String)> get classCounters {
    final out = <(String, String)>[];
    for (final cl in c.classes) {
      final def = data.classById(cl.ref.id);
      if (def == null) continue;
      for (final col in def.table.keys) {
        final v = def.tableValue(col, cl.level);
        if (v != null && v != '-' && v != '—') out.add(('${def.name}: $col', v));
      }
    }
    return out;
  }

  // ---- Attacks ----

  List<Attack> get attacks {
    final out = <Attack>[];
    for (final i in c.inventory) {
      if (i.ref == null) continue;
      final w = data.itemById(i.ref!.id)?.weapon;
      if (w == null) continue;
      final str = c.mod('str'), dex = c.mod('dex');
      final ability = w.ranged ? dex : (w.finesse ? (dex > str ? dex : str) : str);
      final toHit = ability + c.proficiency; // assumes proficiency
      final dmg = w.damage.isEmpty ? '' : '${w.damage}${ability == 0 ? '' : signed(ability)} ${w.damageType}';
      final notes = [
        if (w.range.isNotEmpty) w.range,
        ...w.properties,
        if (w.mastery.isNotEmpty) 'Mastery: ${w.mastery}',
      ].join(', ');
      out.add(Attack(i.name, signed(toHit), dmg.trim(), notes));
    }
    return out;
  }

  /// References this character uses that are not in the local data.
  List<Ref> get missing {
    final out = <Ref>[];
    for (final r in c.references) {
      final found =
          data.classById(r.id) ??
          data.speciesById(r.id) ??
          data.backgroundById(r.id) ??
          data.featById(r.id) ??
          data.spellById(r.id) ??
          data.itemById(r.id);
      final isSub = c.classes.any((cl) => cl.subclass == r && data.subclass(cl.ref.id, r.id) != null);
      if (found == null && !isSub) out.add(r);
    }
    return out;
  }
}
