/// Reads 5e.tools data or homebrew from a zip file (for example a GitHub
/// "Download ZIP" of either repository) without unpacking all of it: only
/// the JSON files the importer needs are extracted.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import '../app_state.dart';
import 'github_source.dart';

enum ZipContent {
  /// A 5e.tools data folder (with class/ and spells/), at any depth.
  data,

  /// The 5e.tools homebrew repository, recognised by its `_generated` index.
  homebrew,

  /// Some other set of JSON files: all of them are offered to the importer.
  loose,

  /// No JSON files at all.
  none,
}

class ZipScan {
  final ZipContent content;

  /// Path inside the zip of the data folder or homebrew repository root,
  /// ending in "/" (or empty).
  final String prefix;

  /// The JSON entries that would be imported (for data and loose zips).
  final List<String> entries;
  ZipScan(this.content, this.prefix, this.entries);
}

/// Zip reading is synchronous; the *InBackground versions run it on a
/// background isolate. They are static so the closure sent to the isolate
/// holds only plain values (a closure made inside a widget's async method
/// can drag along unsendable state).
class ZipSource {
  static Future<ZipScan> scanInBackground(String zipPath) => Isolate.run(() => scan(zipPath));

  static Future<List<String>> extractInBackground(
    String zipPath,
    List<String> entries,
    String dest, {
    String prefix = '',
  }) => Isolate.run(() => extract(zipPath, entries, dest, prefix: prefix));

  static Future<List<HomebrewFile>> homebrewFilesInBackground(String zipPath, String prefix, String tmp) =>
      Isolate.run(() => homebrewFiles(zipPath, prefix, tmp));

  static List<String> _jsonNames(String zipPath) {
    final input = InputFileStream(zipPath);
    try {
      final archive = ZipDecoder().decodeStream(input);
      return [
        for (final f in archive.files)
          if (f.isFile && f.name.toLowerCase().endsWith('.json')) f.name.replaceAll('\\', '/'),
      ];
    } finally {
      input.closeSync();
    }
  }

  /// Works out what the zip holds.
  static ZipScan scan(String zipPath) {
    final names = _jsonNames(zipPath);
    if (names.isEmpty) return ZipScan(ZipContent.none, '', const []);

    // The homebrew repository: <root>/_generated/index-meta.json.
    final index = names.where((n) => n.endsWith('_generated/index-meta.json')).toList()
      ..sort((a, b) => a.length.compareTo(b.length));
    if (index.isNotEmpty) {
      return ZipScan(
        ZipContent.homebrew,
        index.first.substring(0, index.first.length - '_generated/index-meta.json'.length),
        const [],
      );
    }

    // A 5e.tools data folder: the shallowest folder with class/ and spells/.
    final dirs = <String>{};
    for (final n in names) {
      final parts = n.split('/');
      for (var i = 1; i < parts.length; i++) {
        dirs.add('${parts.take(i).join('/')}/');
      }
    }
    final candidates = [
      for (final d in dirs)
        if (d.endsWith('class/') && dirs.contains('${d.substring(0, d.length - 'class/'.length)}spells/'))
          d.substring(0, d.length - 'class/'.length),
    ]..sort((a, b) => '/'.allMatches(a).length.compareTo('/'.allMatches(b).length));
    if (candidates.isNotEmpty) {
      final prefix = candidates.first;
      final wanted = [
        for (final n in names)
          if (n.startsWith(prefix) && _wantedData(n.substring(prefix.length))) n,
      ];
      return ZipScan(ZipContent.data, prefix, wanted);
    }

    // Loose files (some 5e.tools files, or homebrew files zipped together).
    return ZipScan(ZipContent.loose, '', names);
  }

  static bool _wantedData(String rel) =>
      AppState.wantedDataFile(rel) || rel == 'books.json' || rel == 'adventures.json';

  /// Extracts the given entries into [dest], keeping their folders below
  /// [prefix]. Returns the written paths. Entries that would land outside
  /// [dest] are skipped.
  static List<String> extract(String zipPath, List<String> entries, String dest, {String prefix = ''}) {
    final wanted = entries.toSet();
    final out = <String>[];
    final root = p.normalize(p.absolute(dest));
    final input = InputFileStream(zipPath);
    try {
      final archive = ZipDecoder().decodeStream(input);
      for (final f in archive.files) {
        final name = f.name.replaceAll('\\', '/');
        if (!f.isFile || !wanted.contains(name)) continue;
        final rel = name.startsWith(prefix) ? name.substring(prefix.length) : name;
        final target = p.normalize(p.join(root, rel));
        if (!p.isWithin(root, target)) continue;
        Directory(p.dirname(target)).createSync(recursive: true);
        final output = OutputFileStream(target);
        f.writeContent(output);
        output.closeSync();
        out.add(target);
      }
    } finally {
      input.closeSync();
    }
    out.sort();
    return out;
  }

  /// Reads the homebrew index inside the zip.
  static List<HomebrewFile> homebrewFiles(String zipPath, String prefix, String tmp) {
    final paths = extract(
      zipPath,
      ['${prefix}_generated/index-meta.json', '${prefix}_generated/index-props.json'],
      tmp,
      prefix: prefix,
    );
    Map read(String name) {
      final f = paths.firstWhere((x) => x.endsWith(name), orElse: () => '');
      if (f.isEmpty) return const {};
      return jsonDecode(File(f).readAsStringSync()) as Map;
    }

    return HomebrewIndex.filesFrom(read('index-meta.json'), read('index-props.json'));
  }
}
