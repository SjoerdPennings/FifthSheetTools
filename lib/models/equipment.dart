/// Reads starting-equipment text such as
/// "Choose A or B: (A) Greataxe, 4 Handaxes, Explorer's Pack, and 15 GP; or (B) 75 GP"
/// into options of items and coins.
library;

import '../data/compendium.dart';
import 'character.dart';

class EquipmentOption {
  final String letter;
  final String text;
  final List<InventoryItem> items;
  final Map<String, int> coins;

  /// Items the player picks from a group, e.g. "Musical Instrument of your choice".
  final List<ItemChoice> choices;
  EquipmentOption(this.letter, this.text, this.items, this.coins, [this.choices = const []]);
}

/// "Choose one item from these groups", e.g. any musical instrument.
class ItemChoice {
  final String label;
  final int quantity;

  /// Item kinds that qualify (see Compendium.itemKinds).
  final Set<String> kinds;
  ItemChoice(this.label, this.quantity, this.kinds);

  /// The items that can be chosen, one per name, preferring 2024 versions.
  List<ItemDef> options(Compendium data) {
    final byName = <String, ItemDef>{};
    for (final i in data.items) {
      if (!data.itemKinds(i).any(kinds.contains)) continue;
      final key = _plainName(i.name);
      final have = byName[key];
      if (have == null ||
          (data.isSuperseded(have) && !data.isSuperseded(i)) ||
          (data.isSuperseded(have) == data.isSuperseded(i) && i.name.length < have.name.length)) {
        byName[key] = i;
      }
    }
    return byName.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }
}

/// "Musical Instrument, Lute" and "Lute" are the same thing.
String _plainName(String n) => n
    .toLowerCase()
    .replaceAll(RegExp(r'\(.*?\)?$'), '')
    .replaceAll(')', '')
    .replaceFirst(RegExp(r'^(musical instrument|gaming set|holy symbol|arcane focus|druidic focus),\s*'), '')
    .trim();

/// Group names used in equipment text, and the item kinds they allow.
const _groups = <String, Set<String>>{
  'musical instrument': {'instrument'},
  "artisan's tools": {'artisan'},
  'gaming set': {'gaming'},
  'arcane focus': {'focus-arcane'},
  'druidic focus': {'focus-druidic'},
  'holy symbol': {'focus-holy'},
  'simple melee weapon': {'weapon-simple-melee'},
  'martial melee weapon': {'weapon-martial-melee'},
  'simple weapon': {'weapon-simple'},
  'martial weapon': {'weapon-martial'},
};

/// The item kinds a phrase like "Artisan's Tools or Musical Instrument
/// chosen for the tool proficiency above" offers, or null if none.
Set<String>? _groupKinds(String phrase) {
  final p = phrase.toLowerCase().replaceAll('’', "'");
  final out = <String>{};
  var rest = p;
  for (final e in _groups.entries) {
    if (rest.contains(e.key)) {
      out.addAll(e.value);
      rest = rest.replaceAll(e.key, '');
    }
  }
  return out.isEmpty ? null : out;
}

final _option = RegExp(r'\(([A-Fa-f])\)\s*(.*?)(?=\s*;?\s*(?:or\s+)?\([A-Fa-f]\)|$)', dotAll: true);
final _coin = RegExp(r'^(\d[\d,]*)\s*(CP|SP|EP|GP|PP)$', caseSensitive: false);
final _qty = RegExp(r'^(\d+)\s+(.+)$');

/// Splits "a, b, and c" into parts, keeping commas inside parentheses.
List<String> _parts(String text) {
  final out = <String>[];
  var depth = 0;
  final buf = StringBuffer();
  for (final ch in text.split('')) {
    if (ch == '(') depth++;
    if (ch == ')') depth--;
    if (ch == ',' && depth == 0) {
      out.add(buf.toString());
      buf.clear();
    } else {
      buf.write(ch);
    }
  }
  out.add(buf.toString());
  return out
      .map((p) => p.trim().replaceFirst(RegExp(r'^and\s+'), '').replaceFirst(RegExp(r'[.;]$'), '').trim())
      .where((p) => p.isNotEmpty)
      .toList();
}

/// Finds an item by name, preferring entries not replaced by 2024 rules.
ItemDef? findItem(Compendium data, String name) {
  final wanted = name.toLowerCase().trim();
  final candidates = <String>{
    wanted,
    if (wanted.endsWith('es')) wanted.substring(0, wanted.length - 2),
    if (wanted.endsWith('s')) wanted.substring(0, wanted.length - 1),
  };
  ItemDef? fallback;
  for (final i in data.items) {
    if (!candidates.contains(i.name.toLowerCase())) continue;
    if (!data.isSuperseded(i)) return i;
    fallback ??= i;
  }
  return fallback;
}

List<EquipmentOption> parseEquipment(String text, Compendium data) {
  final t = text.trim();
  if (t.isEmpty) return const [];
  final matches = _option.allMatches(t).toList();
  if (matches.isEmpty) return [_option1('A', t, data)];
  // Items listed before "Choose (A) ...; or (B) ..." come with every option.
  final common = t
      .substring(0, matches.first.start)
      .replaceFirst(RegExp(r'choose\b[^().]*$', caseSensitive: false), '')
      .replaceFirst(RegExp(r'[\s.:;,]+$'), '')
      .trim();
  return [
    for (final m in matches)
      _option1(m[1]!.toUpperCase(), [if (common.isNotEmpty) common, m[2]!.trim()].join(', '), data),
  ];
}

EquipmentOption _option1(String letter, String body, Compendium data) {
  final items = <InventoryItem>[];
  final coins = <String, int>{};
  final choices = <ItemChoice>[];
  for (final part in _parts(body)) {
    final coin = _coin.firstMatch(part);
    if (coin != null) {
      final k = coin[2]!.toLowerCase();
      coins[k] = (coins[k] ?? 0) + int.parse(coin[1]!.replaceAll(',', ''));
      continue;
    }
    var qty = 1;
    var name = part;
    final q = _qty.firstMatch(part);
    if (q != null) {
      qty = int.parse(q[1]!);
      name = q[2]!;
    }
    var note = '';
    final paren = RegExp(r'^(.*?)\s*\((.*)\)$').firstMatch(name);
    final group = _groupKinds(paren?[1] ?? name);
    ItemDef? def;
    if (paren != null && group != null) {
      // "Arcane Focus (crystal)" names the exact item.
      def = findItem(data, paren[2]!);
    }
    def ??= findItem(data, name);
    if (def == null && group != null) {
      // "Musical Instrument of your choice", "Holy Symbol", "Simple weapon"...
      choices.add(ItemChoice(name, qty, group));
      continue;
    }
    if (def == null && paren != null) {
      // "Book (prayers)" -> Book, with "prayers" as a note.
      def = findItem(data, paren[1]!);
      if (def != null) note = paren[2]!;
    }
    final equip = def != null && (def.armor != null || def.weapon != null);
    items.add(InventoryItem(name: def?.name ?? name, ref: def?.ref, quantity: qty, equipped: equip, notes: note));
  }
  return EquipmentOption(letter, body, items, coins, choices);
}
