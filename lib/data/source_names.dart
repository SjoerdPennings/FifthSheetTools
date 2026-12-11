/// Full names for 5e.tools source abbreviations.
///
/// Names normally come from books.json and adventures.json in the user's
/// 5e.tools data. This list covers sources those files do not name, and
/// imports where they were not picked.
library;

const knownSourceNames = <String, String>{
  'SRD5.2': 'System Reference Document 5.2',
  'PHB': "Player's Handbook (2014)",
  'XPHB': "Player's Handbook (2024)",
  'DMG': "Dungeon Master's Guide (2014)",
  'XDMG': "Dungeon Master's Guide (2024)",
  'MM': 'Monster Manual (2014)',
  'XMM': 'Monster Manual (2025)',
  'XGE': "Xanathar's Guide to Everything",
  'TCE': "Tasha's Cauldron of Everything",
  'SCAG': "Sword Coast Adventurer's Guide",
  'VGM': "Volo's Guide to Monsters",
  'MTF': "Mordenkainen's Tome of Foes",
  'MPMM': 'Mordenkainen Presents: Monsters of the Multiverse',
  'EGW': "Explorer's Guide to Wildemount",
  'FTD': "Fizban's Treasury of Dragons",
  'BMT': 'The Book of Many Things',
  'GGR': "Guildmasters' Guide to Ravnica",
  'ERLW': 'Eberron: Rising from the Last War',
  'MOT': 'Mythic Odysseys of Theros',
  'VRGR': "Van Richten's Guide to Ravenloft",
  'AAG': "Astral Adventurer's Guide",
  'SCC': 'Strixhaven: A Curriculum of Chaos',
  'FRHoF': 'Forgotten Realms: Heroes of Faerûn',
  'EFA': 'Eberron: Forge of the Artificer',
  'DoDk': 'Dungeons of Drakkenheim',
  'EEPC': "Elemental Evil Player's Companion",
  'EET': 'Elemental Evil: Trinkets',
  'GHLoE': 'Grim Hollow: Lairs of Etharis',
  'HAT-LMI': 'Honor Among Thieves: Legendary Magic Items',
  'HWCS': 'Humblewood Campaign Setting',
  'MCV2DC': 'Monstrous Compendium Vol. 2: Dragonlance Creatures',
  'MisMV2': 'Misplaced Monsters: Volume Two',
  'RoTOS': 'The Rise of Tiamat Online Supplement',
  'Stream': 'Livestream',
  'TDCSR': "Tal'Dorei Campaign Setting Reborn",
  'TftYP': 'Tales from the Yawning Portal',
  'HWAitW': 'Humblewood: Adventure in the Wood',
  'GHPG': "Grim Hollow: Player's Guide",
  'ToB1-2023': 'Tome of Beasts 1 (2023 Edition)',
};

/// Third-party books sold through D&D Beyond as Partnered Content that ship
/// in the main 5e.tools data. Homebrew-format files mark their own sources
/// with `"partnered": true` in `_meta.sources`, which the importer reads too.
const partneredSources = {'DoDk', 'HWCS', 'HWAitW', 'TDCSR', 'GHLoE', 'GHPG', 'ToB1-2023'};

/// How an imported book is grouped when importing.
enum SourceKind { official, partnered, playtest }

SourceKind sourceKind(String source, [Set<String> markedPartnered = const {}]) {
  if (isPlaytest(source)) return SourceKind.playtest;
  if (partneredSources.contains(source) || markedPartnered.contains(source)) return SourceKind.partnered;
  return SourceKind.official;
}

/// Unearthed Arcana playtest material, e.g. "UA2020SpellsAndMagicTattoos"
/// or "XUA2024PlayerHandbook".
bool isPlaytest(String source) => RegExp(r'^X?UA($|[0-9A-Z])').hasMatch(source);

String _words(String camel) => camel
    .replaceAllMapped(RegExp(r'(?<=[a-z])(?=[A-Z0-9])|(?<=[0-9])(?=[A-Z])'), (_) => ' ')
    .replaceAllMapped(RegExp(r'\b(And|Of|The|To|For|In|On)\b'), (m) => m[0]!.toLowerCase())
    .trim();

/// Full name for a source, preferring names read from the user's data.
String sourceName(String source, [Map<String, String> known = const {}]) {
  final n = known[source] ?? knownSourceNames[source];
  if (n != null) return n;
  if (isPlaytest(source)) {
    final m = RegExp(r'^X?UA(\d{4})?(.*)$').firstMatch(source)!;
    final year = m[1];
    var rest = _words(m[2] ?? '');
    if (rest.isNotEmpty) rest = rest[0].toUpperCase() + rest.substring(1);
    final head = year == null ? 'Unearthed Arcana' : 'Unearthed Arcana $year';
    return rest.isEmpty ? head : '$head: $rest';
  }
  return source;
}
