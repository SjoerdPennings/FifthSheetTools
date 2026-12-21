/// Turns 5e.tools "entries" (nested JSON text) into the light markdown the
/// app renders: paragraphs, "**bold**", "- " bullets and "|" tables.
library;

final _tag = RegExp(r'\{@(\w+)\s*([^{}]*?)\}');

/// Replaces 5e.tools inline tags like `{@spell fireball|XPHB}` with plain text.
String stripTags(String input) {
  var s = input;
  // Tags can nest, so repeat until nothing changes.
  for (var i = 0; i < 10; i++) {
    final next = s.replaceAllMapped(_tag, (m) => _renderTag(m.group(1)!, m.group(2) ?? ''));
    if (next == s) break;
    s = next;
  }
  return s;
}

/// While true (only when converting book text), references become links
/// written as `[text](fst:kind/name/source)`, `[text](book:ID/chapter/header)`
/// or `[text](url:...)`, which MarkdownText can make tappable.
bool _links = false;

/// Tags that point at something the app can look up.
const linkKinds = {
  'spell', 'item', 'condition', 'status', 'disease', 'action', 'variantrule', //
  'feat', 'class', 'background', 'race', 'species',
};

String? _link(String tag, List<String> parts) {
  String enc(String s) => Uri.encodeComponent(s.trim());
  final first = parts.first.trim();
  if (tag == 'link') {
    final url = parts.length > 1 ? parts[1].trim() : first;
    return '[$first](url:${enc(url)})';
  }
  if (tag == 'book' || tag == 'adventure') {
    if (parts.length < 2) return null;
    final chapter = parts.length > 2 ? parts[2].trim() : '';
    final header = parts.length > 3 ? parts[3].trim() : '';
    return '[$first](book:${enc(parts[1])}/${enc(chapter)}/${enc(header)})';
  }
  if (!linkKinds.contains(tag)) return null;
  final source = parts.length > 1 ? parts[1].trim() : '';
  final display = parts.length > 2 && parts[2].trim().isNotEmpty ? parts[2].trim() : first;
  return '[$display](fst:$tag/${enc(first)}/${enc(source)})';
}

String _renderTag(String tag, String body) {
  final parts = body.split('|');
  final first = parts.first.trim();
  if (_links) {
    final link = _link(tag, parts);
    if (link != null) return link;
  }
  switch (tag) {
    case 'b':
    case 'bold':
      return '**$first**';
    case 'i':
    case 'italic':
    case 'u':
    case 'underline':
    case 's':
    case 'strike':
    case 'note':
      return first;
    case 'hit':
      final n = int.tryParse(first);
      return n == null ? first : (n >= 0 ? '+$n' : '$n');
    case 'dc':
      return 'DC $first';
    case 'recharge':
      return first.isEmpty ? '(Recharge 6)' : '(Recharge $first–6)';
    case 'atk':
    case 'atkr':
      return _attackType(first);
    case 'h':
      return 'Hit: ';
    case 'm':
      return 'Miss: ';
    case 'chance':
      return '$first percent';
    case 'filter':
    case 'link':
    case 'area':
      return first;
    case 'damage':
    case 'dice':
    case 'd20':
    case 'scaledice':
    case 'scaledamage':
      if (tag.startsWith('scale') && parts.length >= 3) return parts[2].trim();
      if (parts.length >= 2 && parts.last.trim().isNotEmpty && tag != 'd20') return parts.last.trim();
      return tag == 'd20' ? _d20(first) : first;
    default:
      // Most reference tags are name|source|display text.
      if (parts.length >= 3 && parts[2].trim().isNotEmpty) return parts[2].trim();
      return first;
  }
}

String _d20(String s) {
  final n = int.tryParse(s);
  if (n == null) return s;
  return n >= 0 ? '+$n' : '$n';
}

String _attackType(String s) {
  final types = s.split(',').map((t) => t.trim()).toList();
  final words = <String>[];
  for (final t in types) {
    switch (t) {
      case 'm':
      case 'mw':
        words.add('Melee');
      case 'r':
      case 'rw':
        words.add('Ranged');
      case 'ms':
        words.add('Melee Spell');
      case 'rs':
        words.add('Ranged Spell');
      default:
        words.add(t);
    }
  }
  return '${words.join(' or ')} Attack Roll: ';
}

/// Renders a 5e.tools entries value (string, list or object) to markdown.
/// Like [entriesToMarkdown], but keeps references as links (for book text).
String entriesToMarkdownWithLinks(Object? entries) {
  _links = true;
  try {
    return entriesToMarkdown(entries);
  } finally {
    _links = false;
  }
}

String entriesToMarkdown(Object? entries) {
  final buf = StringBuffer();
  _render(entries, buf, 0);
  return buf.toString().replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

void _render(Object? e, StringBuffer out, int depth) {
  if (e == null) return;
  if (e is String) {
    out.write(stripTags(e));
    out.write('\n\n');
    return;
  }
  if (e is List) {
    for (final x in e) {
      _render(x, out, depth);
    }
    return;
  }
  if (e is! Map) {
    out.write('$e\n\n');
    return;
  }
  final type = e['type']?.toString() ?? 'entries';
  final name = e['name']?.toString();
  switch (type) {
    case 'list':
      for (final item in (e['items'] as List?) ?? const []) {
        if (item is String) {
          out.write('- ${stripTags(item)}\n');
        } else if (item is Map) {
          final n = item['name']?.toString();
          final body = StringBuffer();
          _render(item['entry'] ?? item['entries'], body, depth + 1);
          final text = body.toString().trim().replaceAll('\n\n', ' ');
          out.write('- ${n != null ? '**${stripTags(n)}.** ' : ''}$text\n');
        }
      }
      out.write('\n');
    case 'table':
      final caption = e['caption']?.toString();
      if (caption != null) out.write('**${stripTags(caption)}**\n\n');
      final labels = ((e['colLabels'] as List?) ?? const []).map((l) => _cell(l)).toList();
      final rows = (e['rows'] as List?) ?? const [];
      if (labels.isNotEmpty) {
        out.write('| ${labels.join(' | ')} |\n');
        out.write('|${List.filled(labels.length, '---').join('|')}|\n');
      }
      for (final row in rows) {
        final cells = row is Map ? (row['row'] as List?) ?? const [] : (row as List? ?? const []);
        out.write('| ${cells.map(_cell).join(' | ')} |\n');
      }
      out.write('\n');
    case 'item':
    case 'itemSpell':
    case 'itemSub':
      final body = StringBuffer();
      _render(e['entry'] ?? e['entries'], body, depth + 1);
      out.write('${name != null ? '**${stripTags(name)}.** ' : ''}${body.toString().trim()}\n\n');
    case 'quote':
      _render(e['entries'], out, depth + 1);
      if (e['by'] != null) out.write('— ${stripTags(e['by'].toString())}\n\n');
    case 'abilityDc':
      out.write('**Spell save DC** = 8 + your Proficiency Bonus + your ${_abilityList(e['attributes'])} modifier\n\n');
    case 'abilityAttackMod':
      out.write(
        '**Spell attack modifier** = your Proficiency Bonus + your ${_abilityList(e['attributes'])} modifier\n\n',
      );
    case 'refClassFeature':
    case 'refSubclassFeature':
    case 'refOptionalfeature':
    case 'refFeat':
      final ref = (e['classFeature'] ?? e['subclassFeature'] ?? e['optionalfeature'] ?? e['feat'] ?? '').toString();
      out.write('- ${ref.split('|').first}\n');
    case 'image':
      if (_links) _image(e, out);
    case 'gallery':
      if (_links) {
        for (final img in (e['images'] as List?) ?? const []) {
          if (img is Map) _image(img, out);
        }
      }
    case 'hr':
      break;
    default:
      // entries, section, inset, insetReadaloud, variant, options, etc.
      if (name != null && name.isNotEmpty) {
        final inline =
            e['entries'] is List &&
            (e['entries'] as List).isNotEmpty &&
            (e['entries'] as List).first is String &&
            depth > 0;
        if (inline) {
          final list = e['entries'] as List;
          out.write('**${stripTags(name)}.** ${stripTags(list.first as String)}\n\n');
          _render(list.sublist(1), out, depth + 1);
          return;
        }
        out.write('**${stripTags(name)}**\n\n');
      }
      _render(e['entries'] ?? e['items'] ?? e['entry'], out, depth + 1);
  }
}

String _cell(Object? c) {
  if (c is String) return stripTags(c).replaceAll('|', '/');
  if (c is num) return '$c';
  if (c is Map) {
    if (c['roll'] is Map) {
      final r = c['roll'] as Map;
      if (r['exact'] != null) return '${r['exact']}';
      return '${r['min']}–${r['max']}';
    }
    return entriesToMarkdown(c['entries'] ?? c['entry'] ?? '').replaceAll('\n', ' ');
  }
  return '';
}

String _abilityList(Object? v) {
  const names = {
    'str': 'Strength',
    'dex': 'Dexterity',
    'con': 'Constitution',
    'int': 'Intelligence',
    'wis': 'Wisdom',
    'cha': 'Charisma',
  };
  final list = (v as List?)?.map((a) => names[a] ?? a.toString()).toList() ?? [];
  return list.join(' or ');
}

/// Book images and maps become their own line:
/// `![caption || credit](img:<encoded path or URL>/<max width>)`.
/// Internal paths are relative to the external source's `img` folder.
void _image(Map e, StringBuffer out) {
  final href = e['href'];
  if (href is! Map) return;
  final where = href['type'] == 'external' ? href['url']?.toString() : href['path']?.toString();
  if (where == null || where.isEmpty) return;
  String clean(Object? v) => v == null
      ? ''
      : stripTags(v.toString())
            .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m[1]!)
            .replaceAll('**', '')
            .replaceAll(RegExp(r'[\[\]\n|]'), ' ')
            .trim();
  var caption = clean(e['title']);
  if (e['imageType'] == 'map' || e['imageType'] == 'mapPlayer') caption = caption.isEmpty ? 'Map' : 'Map: $caption';
  final credit = clean(e['credit']);
  final maxWidth = (e['maxWidth'] as num?)?.toInt() ?? 0;
  out.write('![$caption${credit.isEmpty ? '' : ' || $credit'}](img:${Uri.encodeComponent(where)}/$maxWidth)\n\n');
}
