/// Core 2024 rules math that does not depend on any book's data.
library;

const abilities = ['str', 'dex', 'con', 'int', 'wis', 'cha'];

const abilityNames = {
  'str': 'Strength',
  'dex': 'Dexterity',
  'con': 'Constitution',
  'int': 'Intelligence',
  'wis': 'Wisdom',
  'cha': 'Charisma',
};

/// Skill name (lowercase, as stored in data files) -> governing ability.
const skills = {
  'acrobatics': 'dex',
  'animal handling': 'wis',
  'arcana': 'int',
  'athletics': 'str',
  'deception': 'cha',
  'history': 'int',
  'insight': 'wis',
  'intimidation': 'cha',
  'investigation': 'int',
  'medicine': 'wis',
  'nature': 'int',
  'perception': 'wis',
  'performance': 'cha',
  'persuasion': 'cha',
  'religion': 'int',
  'sleight of hand': 'dex',
  'stealth': 'dex',
  'survival': 'wis',
};

String titleCase(String s) => s.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');

int abilityMod(int score) => (score / 2).floor() - 5;

String signed(int n) => n >= 0 ? '+$n' : '$n';

int proficiencyBonus(int totalLevel) => 2 + ((totalLevel.clamp(1, 20) - 1) ~/ 4);

const standardArray = [15, 14, 13, 12, 10, 8];

/// Point-buy cost of a score (8..15).
const pointBuyCost = {8: 0, 9: 1, 10: 2, 11: 3, 12: 4, 13: 5, 14: 7, 15: 9};
const pointBuyBudget = 27;

/// Spell slots by caster level for the shared (multiclass) table.
const _slotTable = <List<int>>[
  [2, 0, 0, 0, 0, 0, 0, 0, 0],
  [3, 0, 0, 0, 0, 0, 0, 0, 0],
  [4, 2, 0, 0, 0, 0, 0, 0, 0],
  [4, 3, 0, 0, 0, 0, 0, 0, 0],
  [4, 3, 2, 0, 0, 0, 0, 0, 0],
  [4, 3, 3, 0, 0, 0, 0, 0, 0],
  [4, 3, 3, 1, 0, 0, 0, 0, 0],
  [4, 3, 3, 2, 0, 0, 0, 0, 0],
  [4, 3, 3, 3, 1, 0, 0, 0, 0],
  [4, 3, 3, 3, 2, 0, 0, 0, 0],
  [4, 3, 3, 3, 2, 1, 0, 0, 0],
  [4, 3, 3, 3, 2, 1, 0, 0, 0],
  [4, 3, 3, 3, 2, 1, 1, 0, 0],
  [4, 3, 3, 3, 2, 1, 1, 0, 0],
  [4, 3, 3, 3, 2, 1, 1, 1, 0],
  [4, 3, 3, 3, 2, 1, 1, 1, 0],
  [4, 3, 3, 3, 2, 1, 1, 1, 1],
  [4, 3, 3, 3, 3, 1, 1, 1, 1],
  [4, 3, 3, 3, 3, 2, 1, 1, 1],
  [4, 3, 3, 3, 3, 2, 2, 1, 1],
];

/// Effective caster level from a list of (casterType, classLevel) pairs,
/// following the 2024 multiclass rules: full casters count all levels, half
/// casters (Paladin, Ranger) half rounded up, third casters (Eldritch Knight,
/// Arcane Trickster) a third rounded down. A single class uses its own table,
/// which for third casters rounds up. Pact Magic is separate.
int casterLevel(Iterable<(String, int)> classes) {
  final list = classes.where((c) => c.$1 != 'none' && c.$1 != 'pact' && c.$2 > 0).toList();
  var total = 0;
  for (final (type, level) in list) {
    total += switch (type) {
      'full' => level,
      'half' => (level + 1) ~/ 2,
      'third' => list.length == 1 ? (level + 2) ~/ 3 : level ~/ 3,
      _ => 0,
    };
  }
  return total;
}

/// Spell slots for levels 1..9 given an effective caster level.
List<int> spellSlots(int casterLvl) {
  if (casterLvl <= 0) return List.filled(9, 0);
  return List.of(_slotTable[casterLvl.clamp(1, 20) - 1]);
}

/// Warlock Pact Magic: (number of slots, slot level).
(int, int) pactSlots(int warlockLevel) {
  if (warlockLevel <= 0) return (0, 0);
  final count = warlockLevel == 1
      ? 1
      : warlockLevel <= 10
      ? 2
      : warlockLevel <= 16
      ? 3
      : 4;
  final level = warlockLevel >= 9 ? 5 : (warlockLevel + 1) ~/ 2;
  return (count, level);
}

/// Average hit points gained per level after 1st for a hit die.
int averageHitDie(int die) => die ~/ 2 + 1;

const spellLevelNames = [
  'Cantrips',
  '1st level',
  '2nd level',
  '3rd level',
  '4th level',
  '5th level',
  '6th level',
  '7th level',
  '8th level',
  '9th level',
];
