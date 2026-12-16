import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'data/compendium.dart';
import 'data/fivetools_import.dart';
import 'data/source_names.dart';
import 'data/storage.dart';
import 'models/character.dart';

String newId() {
  final r = Random.secure();
  return List.generate(16, (_) => r.nextInt(16).toRadixString(16)).join();
}

/// Result of reading 5e.tools files, before the user picks which books to keep.
class PendingImport {
  final SourcePack pack;
  final List<String> warnings;
  final int fileCount;
  PendingImport(this.pack, this.warnings, this.fileCount);
}

class AppState extends ChangeNotifier {
  final Storage storage;
  SourcePack srd;
  List<SourcePack> imported;
  List<Character> characters;
  late Compendium data;

  AppState(this.storage, this.srd, this.imported, this.characters, {Map<String, dynamic>? settings})
    : settings = settings ?? {} {
    _rebuild();
  }

  static Future<AppState> load() async {
    final storage = await Storage.open();
    final raw = await rootBundle.loadString('assets/data/srd52.json');
    final srd = SourcePack.fromJson(jsonDecode(raw), builtIn: true);
    final packs = await storage.loadPacks();
    final chars = await storage.loadCharacters();
    return AppState(storage, srd, packs, chars, settings: await storage.loadSettings());
  }

  List<SourcePack> get packs => [srd, ...imported];

  /// Device settings: which content types and sourcebooks are turned off.
  final Map<String, dynamic> settings;

  Set<String> _setting(String key) => {...((settings[key] as List?) ?? const []).map((e) => e.toString())};

  /// Content types turned off on the Game data screen.
  Set<SourceKind> get disabledKinds => {
    for (final n in _setting('disabledKinds')) ...SourceKind.values.where((k) => k.name == n),
  };

  /// Sourcebooks (by source id) turned off on the Game data screen.
  Set<String> get disabledSources => _setting('disabledSources');

  bool isKindEnabled(SourceKind k) => !disabledKinds.contains(k);

  bool isSourceEnabled(SourcePack pack, String source) =>
      !disabledSources.contains(source) && isKindEnabled(pack.kindOf(source));

  void setKindEnabled(SourceKind k, bool on) {
    final set = disabledKinds;
    on ? set.remove(k) : set.add(k);
    settings['disabledKinds'] = [for (final x in set) x.name];
    _saveSettingsAndRebuild();
  }

  void setSourceEnabled(String source, bool on) {
    final set = disabledSources;
    on ? set.remove(source) : set.add(source);
    settings['disabledSources'] = set.toList()..sort();
    _saveSettingsAndRebuild();
  }

  void _saveSettingsAndRebuild() {
    storage.saveSettings(settings);
    _rebuild();
    notifyListeners();
  }

  void _rebuild() {
    imported.sort((a, b) => a.info.name.compareTo(b.info.name));
    characters.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    // Only books that are switched on feed the choices and the sheets.
    data = Compendium([
      for (final pack in packs)
        if (pack.bookSources.every((s) => isSourceEnabled(pack, s)))
          pack
        else
          pack.onlySources({
            for (final s in pack.bookSources)
              if (isSourceEnabled(pack, s)) s,
          }, info: pack.info),
    ]);
  }

  Character? character(String id) {
    for (final c in characters) {
      if (c.id == id) return c;
    }
    return null;
  }

  // ---------------- Characters ----------------

  Character createCharacter() {
    final c = Character(id: newId(), name: 'New character');
    characters.insert(0, c);
    storage.saveCharacter(c);
    notifyListeners();
    return c;
  }

  /// Adds a finished character, e.g. from the creation wizard.
  void addCharacter(Character c) {
    c.updatedAt = DateTime.now();
    characters.insert(0, c);
    storage.saveCharacter(c);
    notifyListeners();
  }

  /// Swaps in an edited copy of a character (same id), e.g. after levelling up.
  void replaceCharacter(Character c) {
    final i = characters.indexWhere((x) => x.id == c.id);
    if (i < 0) return;
    c.updatedAt = DateTime.now();
    characters[i] = c;
    storage.saveCharacter(c);
    notifyListeners();
  }

  /// Call after changing a character in place.
  void save(Character c) {
    c.updatedAt = DateTime.now();
    storage.saveCharacter(c);
    notifyListeners();
  }

  Future<void> deleteCharacter(Character c) async {
    characters.removeWhere((x) => x.id == c.id);
    await storage.deleteCharacter(c.id);
    notifyListeners();
  }

  Character duplicate(Character c) {
    final copy = c.copy()
      ..id = newId()
      ..name = '${c.name} (copy)'
      ..createdAt = DateTime.now()
      ..updatedAt = DateTime.now();
    characters.insert(0, copy);
    storage.saveCharacter(copy);
    notifyListeners();
    return copy;
  }

  /// The export only holds the player's choices and references (id, name,
  /// source) to game content, never the text of imported books.
  String exportCharacter(Character c) => const JsonEncoder.withIndent('  ').convert(c.toJson());

  /// Reads a shared character file. Returns the new character.
  Character importCharacter(String content) {
    final j = jsonDecode(content);
    if (j is! Map || j['format'] != characterFormat) {
      throw const FormatException('This is not a character file from this app.');
    }
    final c = Character.fromJson(Map<String, dynamic>.from(j));
    if (c.id.isEmpty || character(c.id) != null) c.id = newId();
    c.updatedAt = DateTime.now();
    characters.insert(0, c);
    storage.saveCharacter(c);
    notifyListeners();
    return c;
  }

  // ---------------- 5e.tools data ----------------

  /// File names worth reading when the user points at a 5e.tools data folder.
  static bool wantedDataFile(String rel) {
    // Only the standard layout: top-level files plus the class/ and spells/
    // folders. Other folders (homebrew, other tools' data) are skipped.
    final r = rel.replaceAll('\\', '/').toLowerCase();
    final name = p.basename(r);
    if (r == 'class/$name') return name.startsWith('class-');
    if (r == 'spells/$name') return name.startsWith('spells-') || name == 'sources.json';
    if (r != name) return false;
    return const {'races.json', 'backgrounds.json', 'feats.json', 'items.json', 'items-base.json'}.contains(name);
  }

  /// Finds the relevant JSON files inside a 5e.tools checkout or data folder.
  static Future<List<String>> findDataFiles(String folder) async {
    var dir = Directory(folder);
    final nested = Directory(p.join(folder, 'data'));
    if (await nested.exists()) dir = nested;
    final out = <String>[];
    await for (final f in dir.list(recursive: true, followLinks: false)) {
      if (f is File && f.path.endsWith('.json') && wantedDataFile(p.relative(f.path, from: dir.path))) {
        out.add(f.path);
      }
    }
    out.sort();
    return out;
  }

  /// Reads and converts 5e.tools files in a background isolate.
  Future<PendingImport> readFiveTools(List<String> paths) {
    return Isolate.run(() {
      final importer = FiveToolsImporter();
      for (final path in paths) {
        try {
          importer.addFile(p.basename(path), jsonDecode(File(path).readAsStringSync()));
        } catch (e) {
          importer.warnings.add('${p.basename(path)}: could not read ($e)');
        }
      }
      final built = importer.build(id: 'tmp', name: 'tmp');
      final fromFiles = {...importer.metaNames, ..._readBookNames(paths)};
      final names = {for (final s in built.sourceCounts.keys) s: sourceName(s, fromFiles)};
      final pack = SourcePack.fromJson(
        built.toJson()
          ..['bookNames'] = names
          ..['partnered'] = importer.metaPartnered.toList()
          // Files that describe their own sources in _meta are homebrew; the
          // official 5e.tools data does not.
          ..['homebrew'] = importer.metaNames.keys.where((s) => !importer.metaPartnered.contains(s)).toList(),
      );
      return PendingImport(pack, importer.warnings, paths.length);
    });
  }

  /// Book names from books.json and adventures.json next to the picked
  /// files (or in the data folder above them).
  static Map<String, String> _readBookNames(List<String> paths) {
    final dirs = <String>{};
    for (final path in paths) {
      var d = p.dirname(path);
      for (var i = 0; i < 3; i++) {
        dirs.add(d);
        d = p.dirname(d);
      }
    }
    final out = <String, String>{};
    for (final d in dirs) {
      for (final (file, key) in const [('books.json', 'book'), ('adventures.json', 'adventure')]) {
        final f = File(p.join(d, file));
        if (!f.existsSync()) continue;
        try {
          final list = (jsonDecode(f.readAsStringSync()) as Map)[key] as List;
          for (final b in list.whereType<Map>()) {
            final src = b['source']?.toString() ?? b['id']?.toString();
            if (src != null && b['name'] != null) out[src] = b['name'].toString();
          }
        } catch (_) {}
      }
    }
    return out;
  }

  /// Stores the chosen books from a pending import on this device. Official
  /// books, partnered (third-party) content and Unearthed Arcana playtest
  /// material are kept as separate packs so each can be removed on its own.
  Future<List<SourcePack>> commitImport(PendingImport pending, Set<String> books, String name) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    Set<String> of(SourceKind k) => books.where((b) => pending.pack.kindOf(b) == k).toSet();
    final groups = [
      (of(SourceKind.official), 'import-$stamp', name, 'Imported from your own 5e.tools data.'),
      (
        of(SourceKind.partnered),
        'import-$stamp-partnered',
        'Partnered content',
        'Third-party content imported from your own 5e.tools data.',
      ),
      (
        of(SourceKind.playtest),
        'import-$stamp-ua',
        'Unearthed Arcana (playtest)',
        'Playtest material imported from your own 5e.tools data.',
      ),
      (
        of(SourceKind.homebrew),
        'import-$stamp-homebrew',
        'Homebrew',
        'Homebrew imported from 5e.tools homebrew files.',
      ),
    ];
    final saved = <SourcePack>[];
    for (final (set, id, packName, license) in groups) {
      if (set.isEmpty) continue;
      saved.add(
        await storage.savePack(
          pending.pack.onlySources(
            set,
            info: SourceInfo(id: id, name: packName, license: '$license Stored on this device only.'),
          ),
        ),
      );
    }
    imported.addAll(saved);
    _rebuild();
    notifyListeners();
    return saved;
  }

  Future<void> removePack(SourcePack pack) async {
    await storage.deletePack(pack);
    imported.remove(pack);
    _rebuild();
    notifyListeners();
  }
}

/// Makes [AppState] available to widgets below it.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
