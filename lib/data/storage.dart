/// Reads and writes characters and imported data on this device.
///
/// Layout under the app's support directory:
///   `characters/{id}.json`   one file per character
///   `sources/{id}.json`      one file per imported data pack
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/character.dart';
import 'compendium.dart';

class Storage {
  final Directory root;
  Storage(this.root);

  static Future<Storage> open() async {
    final dir = await getApplicationSupportDirectory();
    await _migrateFrom(Directory(p.join(dir.parent.path, 'com.circlewise.dnd_sheet')), dir);
    final s = Storage(dir);
    await s._characters.create(recursive: true);
    await s._sources.create(recursive: true);
    return s;
  }

  /// Copies data saved under the app's old ID (com.circlewise.dnd_sheet)
  /// into the new folder the first time the renamed app starts.
  static Future<void> _migrateFrom(Directory old, Directory dir) async {
    if (!await old.exists() || await Directory(p.join(dir.path, 'characters')).exists()) return;
    await for (final e in old.list(recursive: true)) {
      if (e is! File) continue;
      final target = File(p.join(dir.path, p.relative(e.path, from: old.path)));
      await target.parent.create(recursive: true);
      await e.copy(target.path);
    }
  }

  Directory get _characters => Directory(p.join(root.path, 'characters'));
  Directory get _sources => Directory(p.join(root.path, 'sources'));

  static String _safe(String id) => id.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');

  /// Writes through a temporary file so a crash never leaves half a file.
  /// Writes waiting per file, so quick successive saves (a character being
  /// edited, switches being flipped) land in order and never share a
  /// temporary file.
  static final Map<String, Future<void>> _queue = {};

  static Future<void> _writeAtomic(File f, String content) {
    final previous = _queue[f.path] ?? Future<void>.value();
    final next = previous.catchError((_) {}).then((_) async {
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(content, flush: true);
      await tmp.rename(f.path);
    });
    _queue[f.path] = next;
    next.whenComplete(() {
      if (identical(_queue[f.path], next)) _queue.remove(f.path);
    }).ignore();
    return next;
  }

  Future<List<Character>> loadCharacters() async {
    final out = <Character>[];
    await for (final f in _characters.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        final j = jsonDecode(await f.readAsString());
        out.add(Character.fromJson(Map<String, dynamic>.from(j)));
      } catch (_) {
        // Skip unreadable files rather than refusing to start.
      }
    }
    return out;
  }

  Future<void> saveCharacter(Character c) => _writeAtomic(
    File(p.join(_characters.path, '${_safe(c.id)}.json')),
    const JsonEncoder.withIndent('  ').convert(c.toJson()),
  );

  Future<void> deleteCharacter(String id) async {
    final f = File(p.join(_characters.path, '${_safe(id)}.json'));
    if (await f.exists()) await f.delete();
  }

  File get _settings => File(p.join(root.path, 'settings.json'));

  Future<Map<String, dynamic>> loadSettings() async {
    try {
      if (await _settings.exists()) return Map<String, dynamic>.from(jsonDecode(await _settings.readAsString()));
    } catch (_) {}
    return {};
  }

  Future<void> saveSettings(Map<String, dynamic> s) => _writeAtomic(_settings, jsonEncode(s));

  Future<List<SourcePack>> loadPacks() async {
    final out = <SourcePack>[];
    await for (final f in _sources.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        final j = jsonDecode(await f.readAsString());
        out.add(SourcePack.fromJson(Map<String, dynamic>.from(j), path: f.path));
      } catch (_) {}
    }
    return out;
  }

  Future<SourcePack> savePack(SourcePack pack) async {
    final f = File(p.join(_sources.path, '${_safe(pack.info.id)}.json'));
    await _writeAtomic(f, jsonEncode(pack.toJson()));
    return SourcePack.fromJson(pack.toJson(), path: f.path);
  }

  Future<void> deletePack(SourcePack pack) async {
    if (pack.path == null) return;
    final f = File(pack.path!);
    if (await f.exists()) await f.delete();
  }
}
