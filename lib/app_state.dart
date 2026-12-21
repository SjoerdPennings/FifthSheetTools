import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'data/compendium.dart';
import 'data/fivetools_import.dart';
import 'data/github_source.dart';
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

  /// Set for GitHub imports, so the import can be refreshed later.
  Map<String, dynamic>? origin;
  PendingImport(this.pack, this.warnings, this.fileCount, {this.origin});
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

  /// Where book images come from: a folder or web address holding the
  /// external source's `img` folder (or that folder itself). Empty: not set.
  String get imageSource => settings['imageSource']?.toString() ?? '';

  /// A github.com link (such as an images repository) becomes the address
  /// its files are served from.
  void setImageSource(String value) {
    var v = value.trim();
    final repo = v.toLowerCase().contains('github.com/') ? GitHubRepo.parse(v) : null;
    if (repo != null) v = repo.rawBase;
    settings['imageSource'] = v;
    storage.saveSettings(settings);
    notifyListeners();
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
    if (r == 'book/$name') return name.startsWith('book-'); // full book text
    if (r == 'adventure/$name') return name.startsWith('adventure-'); // full adventure text
    if (r != name) return false;
    return const {
      'races.json',
      'backgrounds.json',
      'feats.json',
      'items.json',
      'items-base.json',
      // Rules text for the rules lookup.
      'conditionsdiseases.json',
      'actions.json',
      'variantrules.json',
    }.contains(name);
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
      final (fileNames, groups) = _readBookNames(paths);
      final fromFiles = {...importer.metaNames, ...fileNames};
      // Sort books into rulebooks, adventures and accessories.
      final json = built.toJson();
      for (final b in (json['books'] as List? ?? const []).whereType<Map>()) {
        final group = groups[b['source']];
        if (b['category'] != 'adventure' && group != null) {
          final category = group == 'adventure' ? 'adventure' : bookCategoryForGroup(group);
          if (category == 'rules') {
            b.remove('category');
          } else {
            b['category'] = category;
          }
        }
      }
      final names = {for (final s in built.sourceCounts.keys) s: sourceName(s, fromFiles)};
      final pack = SourcePack.fromJson(
        json
          ..['bookNames'] = names
          ..['partnered'] = importer.metaPartnered.toList()
          // Files that describe their own sources in _meta are homebrew; the
          // official 5e.tools data does not.
          ..['homebrew'] = importer.metaNames.keys.where((s) => !importer.metaPartnered.contains(s)).toList(),
      );
      return PendingImport(pack, importer.warnings, paths.length);
    });
  }

  /// Book names and groups (core, screen, recipe…; "adventure" for
  /// adventures) from books.json and adventures.json next to the picked
  /// files (or in the data folder above them).
  static (Map<String, String>, Map<String, String>) _readBookNames(List<String> paths) {
    final dirs = <String>{};
    for (final path in paths) {
      var d = p.dirname(path);
      for (var i = 0; i < 3; i++) {
        dirs.add(d);
        d = p.dirname(d);
      }
    }
    final out = <String, String>{};
    final groups = <String, String>{};
    for (final d in dirs) {
      for (final (file, key) in const [('books.json', 'book'), ('adventures.json', 'adventure')]) {
        final f = File(p.join(d, file));
        if (!f.existsSync()) continue;
        try {
          final list = (jsonDecode(f.readAsStringSync()) as Map)[key] as List;
          for (final b in list.whereType<Map>()) {
            final src = b['source']?.toString() ?? b['id']?.toString();
            if (src != null && b['name'] != null) out[src] = b['name'].toString();
            if (src != null) groups[src] = key == 'adventure' ? 'adventure' : b['group']?.toString() ?? '';
          }
        } catch (_) {}
      }
    }
    return (out, groups);
  }

  /// Stores the chosen books from a pending import on this device. Official
  /// books, partnered (third-party) content and Unearthed Arcana playtest
  /// material are kept as separate packs so each can be removed on its own.
  Future<List<SourcePack>> commitImport(PendingImport pending, Set<String> books, String name) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    Set<String> of(SourceKind k) => books.where((b) => pending.pack.kindOf(b) == k).toSet();
    final groups = [
      (of(SourceKind.official), 'import-$stamp', name, 'Imported from external sources.'),
      (
        of(SourceKind.partnered),
        'import-$stamp-partnered',
        'Partnered content',
        'Third-party content imported from external sources.',
      ),
      (
        of(SourceKind.playtest),
        'import-$stamp-ua',
        'Unearthed Arcana (playtest)',
        'Playtest material imported from external sources.',
      ),
      (of(SourceKind.homebrew), 'import-$stamp-homebrew', 'Homebrew', 'Homebrew imported from external sources.'),
    ];
    final saved = <SourcePack>[];
    for (final (set, id, packName, license) in groups) {
      if (set.isEmpty) continue;
      final pack = pending.pack.onlySources(
        set,
        info: SourceInfo(id: id, name: packName, license: '$license Stored on this device only.'),
      );
      final origin = pending.origin == null
          ? null
          : {...pending.origin!, 'importId': 'import-$stamp', 'books': set.toList()..sort()};
      saved.add(await storage.savePack(pack.withOrigin(origin)));
    }
    imported.addAll(saved);
    _rebuild();
    notifyListeners();
    return saved;
  }

  /// Imports linked to a GitHub repository, grouped per import.
  Map<String, List<SourcePack>> get linkedImports {
    final out = <String, List<SourcePack>>{};
    for (final p in imported) {
      final id = p.origin?['importId']?.toString();
      if (p.origin?['type'] == 'github' && id != null) (out[id] ??= []).add(p);
    }
    return out;
  }

  /// Checks every linked GitHub repository for new commits and re-imports
  /// the same books (or homebrew files) from the ones that changed.
  /// Returns the repositories that were updated and any problems.
  Future<(List<String>, List<String>)> refreshLinked({void Function(String status)? onStatus}) async {
    final updated = <String>[];
    final problems = <String>[];
    for (final group in linkedImports.values) {
      final o = group.first.origin!;
      final repo = GitHubRepo(
        o['owner'].toString(),
        o['repo'].toString(),
        ref: o['ref']?.toString(),
        path: o['path']?.toString() ?? '',
      );
      final label = '${repo.owner}/${repo.repo}';
      final tmp = await Directory.systemTemp.createTemp('fst-refresh');
      try {
        onStatus?.call('Checking $label for updates…');
        final downloader = GitHubDownloader();
        final ref = repo.ref ?? await downloader.resolveRef(repo);
        final sha = await downloader.latestSha(repo, ref);
        if (sha == null || sha == o['sha']) continue;
        final List<String> paths;
        if (o['kind'] == 'homebrew') {
          final files = [
            for (final f in (o['files'] as List? ?? const []))
              HomebrewFile(f.toString(), const [], const [], false, const {}),
          ];
          paths = await downloader.downloadHomebrew(HomebrewIndex(repo, ref, const []), files, tmp, onStatus: onStatus);
        } else {
          paths = await downloader.download(
            GitHubRepo(repo.owner, repo.repo, ref: ref, path: repo.path),
            tmp,
            onStatus: onStatus,
          );
        }
        onStatus?.call('Reading the update from $label…');
        final pending = await readFiveTools(paths);
        for (final old in group) {
          final books = {...((old.origin!['books'] as List?) ?? const []).map((e) => e.toString())};
          final fresh = pending.pack.onlySources(books, info: old.info).withOrigin({...old.origin!, 'sha': sha});
          final saved = await storage.savePack(fresh);
          imported[imported.indexOf(old)] = saved;
        }
        updated.add(label);
      } on GitHubImportException catch (e) {
        problems.add('$label: ${e.message}');
      } catch (e) {
        problems.add('$label: $e');
      } finally {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      }
    }
    if (updated.isNotEmpty) {
      _rebuild();
      notifyListeners();
    }
    return (updated, problems);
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
