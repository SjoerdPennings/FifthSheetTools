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
};

/// D&D Beyond Partnered Content, as listed by 5e.tools (the homebrew
/// index marks these files as partnered). Some also ship in the main data.
/// Homebrew-format files mark their own sources with `"partnered": true` in
/// `_meta.sources`, which the importer reads too.
const partneredSourceNames = <String, String>{
  "BoET": "Book of Ebon Tides",
  "CBT": "Cthulhu by Torchlight",
  "BndD": "D&D Beyond Drops",
  "DDDD'24": "Dr Dhrolin's Dictionary of Dinosaurs (2024)",
  "DoDk": "Dungeons of Drakkenheim",
  "ISotSS": "Dungeons of Drakkenheim: In Search of the Smuggler's Secrets",
  "ExE'24": "Exploring Eberron (2024)",
  "FPW1": "Faster, Purple Worm! Everybody Dies, Vol. 1",
  "FM!": "Flee, Mortals!",
  "FoEQ": "Frontiers of Eberron: Quickstone",
  "GH:CG'24": "Grim Hollow: Campaign Guide (2024)",
  "GHLoE": "Grim Hollow: Lairs of Etharis",
  "GH:PP": "Grim Hollow: Player Pack",
  "GH:PG'24": "Grim Hollow: Player's Guide (2024)",
  "HGtMH": "Heliana's Guide to Monster Hunting",
  "HWCS": "Humblewood Campaign Setting",
  "HWT": "Humblewood Tales",
  "LoGDoG": "Legends of Greyhawk: Dreams of the Chained God",
  "LoGEER": "Legends of Greyhawk: Elemental Evil Rising",
  "LoGHOO": "Legends of Greyhawk: Heralds of the Old One",
  "LoGSoS": "Legends of Greyhawk: Saviors of Safeton",
  "LoGSFC": "Legends of Greyhawk: Secrets of the Free City",
  "LoGTTC": "Legends of Greyhawk: Tales from Turtleback Cove",
  "LoGTSI": "Legends of Greyhawk: The Tear-Stained Idol",
  "MoDk": "Monsters of Drakkenheim",
  "NS": "Northlands Sagas",
  "NWB": "Northlands Worldbook",
  "OSWCst": "One-Shot Wonders: 10 Coastal One-Shot Adventures",
  "OSWDst": "One-Shot Wonders: 10 Desert One-Shot Adventures",
  "OSWFrst": "One-Shot Wonders: 10 Forest One-Shot Adventures",
  "OSWHAP": "One-Shot Wonders: Holiday Adventure Pack",
  "RoS:SH": "Ruins of Symbaroum: Setting Handbook",
  "SGEHPP": "Steinhardt's Guide to the Eldritch Hunt Player Pack",
  "TDCSR": "Tal'Dorei Campaign Setting Reborn",
  "TftS": "Tales from the Shadows",
  "TCM'14": "The Crooked Moon (2014)",
  "TCM'24": "The Crooked Moon (2024)",
  "FGFD": "The Field Guide to Floral Dragons",
  "TGS1'24": "The Griffon's Saddlebag, Book 1 (2024)",
  "TGS2": "The Griffon's Saddlebag, Book 2",
  "GC:VSS'24": "The Gunslinger Class: Valda's Spire of Secrets",
  "IllR": "The Illrigger Revised",
  "TLotRR": "The Lord of the Rings Roleplaying",
  "TMC'24": "The Magus Class (2024)",
  "TMoM": "The Malady of Minarrh",
  "TPC'24": "The Pugilist Class (2024)",
  "ToB1'23": "Tome of Beasts 1 (2023 Edition)",
  "VSS:PP1": "Valda's Spire of Secrets: Player Pack 1",
  "VSS:PP2": "Valda's Spire of Secrets: Player Pack 2",
  "VtM:BB": "Vampire: The Masquerade - Bound by Blood",
  "WEL": "Where Evil Lives: The MCDM Book of Boss Battles",
};

/// How a book is grouped: official books, partnered (third-party books
/// sold with Wizards of the Coast), Unearthed Arcana playtests, homebrew.
enum SourceKind { official, partnered, playtest, homebrew }

const sourceKindLabels = {
  SourceKind.official: 'Official',
  SourceKind.partnered: 'Partnered',
  SourceKind.playtest: 'Unearthed Arcana',
  SourceKind.homebrew: 'Homebrew',
};

SourceKind sourceKind(String source, [Set<String> markedPartnered = const {}, Set<String> markedHomebrew = const {}]) {
  if (isPlaytest(source)) return SourceKind.playtest;
  if (partneredSourceNames.containsKey(source) || markedPartnered.contains(source)) return SourceKind.partnered;
  if (markedHomebrew.contains(source)) return SourceKind.homebrew;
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
  // A stored name equal to the code itself is no name at all.
  final stored = known[source] == source ? null : known[source];
  final n = stored ?? knownSourceNames[source] ?? partneredSourceNames[source];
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
