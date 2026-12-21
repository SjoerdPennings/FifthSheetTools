import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../data/compendium.dart';
import 'describe.dart';
import 'widgets.dart';

/// Follows a link from book text (see entriesToMarkdownWithLinks):
/// - `fst:kind/name/source`: shows that spell, item, condition, rule, feat,
///   class, background or species, if it is in the game data;
/// - `book:ID/chapter/header`: calls [onBook] with the book id, chapter
///   index and section name;
/// - `url:…`: opens the web page.
Future<void> openReference(
  BuildContext context,
  String target, {
  required void Function(String bookId, int? chapter, String header) onBook,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final colon = target.indexOf(':');
  final scheme = target.substring(0, colon);
  final parts = target.substring(colon + 1).split('/').map(Uri.decodeComponent).toList();

  if (scheme == 'url') {
    final uri = Uri.tryParse(parts.join('/'));
    if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      messenger.showSnackBar(const SnackBar(content: Text('Could not open that link.')));
    }
    return;
  }
  if (scheme == 'book') {
    final chapter = parts.length > 1 ? parts[1] : '';
    var header = parts.length > 2 ? parts[2] : '';
    // Some links name the place instead of giving a chapter number.
    if (header.isEmpty && int.tryParse(chapter) == null) header = chapter;
    onBook('${parts[0].toLowerCase()}|book', int.tryParse(chapter), header);
    return;
  }

  final data = AppScope.of(context).data;
  final kind = parts[0];
  final name = parts.length > 1 ? parts[1] : '';
  final source = parts.length > 2 ? parts[2] : '';
  final id = '${name.toLowerCase()}|${source.toLowerCase()}';

  /// By id, else by name, preferring the newest printing.
  T? find<T extends Entry>(T? byId, List<T> all) {
    if (byId != null) return byId;
    T? fallback;
    for (final e in all) {
      if (e.name.toLowerCase() != name.toLowerCase()) continue;
      if (!data.isSuperseded(e)) return e;
      fallback ??= e;
    }
    return fallback;
  }

  void show(Entry e, String sub, String body) => showDetails(context, e.name, '$sub · ${e.source}', body);

  switch (kind) {
    case 'spell':
      final s = find(data.spellById(id), data.spells);
      if (s != null) return show(s, spellLine(s), describeSpell(s));
    case 'item':
      final i = find(data.itemById(id), data.items);
      if (i != null) return show(i, itemLine(i), describeItem(i));
    case 'feat':
      final f = find(data.featById(id), data.feats);
      if (f != null) return show(f, f.category, describeFeat(f));
    case 'class':
      final c = find(data.classById(id), data.classes);
      if (c != null) return show(c, 'Class', describeClass(c));
    case 'background':
      final b = find(data.backgroundById(id), data.backgrounds);
      if (b != null) return show(b, 'Background', describeBackground(b));
    case 'race' || 'species':
      final sp = find(data.speciesById(id), data.species);
      if (sp != null) return show(sp, 'Species', describeSpecies(sp));
    default: // condition, status, disease, action, variantrule
      final rules = data.rules.where((r) => r.name.toLowerCase() == name.toLowerCase()).toList()
        ..sort(
          (a, b) => (a.source.toLowerCase() == source.toLowerCase() ? 0 : 1).compareTo(
            b.source.toLowerCase() == source.toLowerCase() ? 0 : 1,
          ),
        );
      if (rules.isNotEmpty) return show(rules.first, rules.first.category, rules.first.text);
  }
  messenger.showSnackBar(SnackBar(content: Text('"$name" isn\'t in your game data.')));
}
