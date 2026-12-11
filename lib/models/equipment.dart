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
  EquipmentOption(this.letter, this.text, this.items, this.coins);
}

final _option = RegExp(r'\(([A-F])\)\s*(.*?)(?=\s*;?\s*(?:or\s+)?\([A-F]\)|$)', dotAll: true);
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
  final raw = matches.isEmpty ? [('A', t)] : [for (final m in matches) (m[1]!, m[2]!.trim())];
  return [for (final (letter, body) in raw) _option1(letter, body, data)];
}

EquipmentOption _option1(String letter, String body, Compendium data) {
  final items = <InventoryItem>[];
  final coins = <String, int>{};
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
    // "Book (prayers)" -> Book, with "prayers" as a note.
    var note = '';
    final paren = RegExp(r'^(.*?)\s*\((.*)\)$').firstMatch(name);
    var def = findItem(data, name);
    if (def == null && paren != null) {
      def = findItem(data, paren[1]!);
      if (def != null) note = paren[2]!;
    }
    final equip = def != null && (def.armor != null || def.weapon != null);
    items.add(InventoryItem(name: def?.name ?? name, ref: def?.ref, quantity: qty, equipped: equip, notes: note));
  }
  return EquipmentOption(letter, body, items, coins);
}
