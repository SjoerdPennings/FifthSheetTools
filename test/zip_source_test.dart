import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/storage.dart';
import 'package:dnd_sheet/data/zip_source.dart';
import 'package:flutter_test/flutter_test.dart';

Future<PendingImport> _read(List<String> paths) => AppState(
  Storage(Directory.systemTemp.createTempSync('st')),
  SourcePack(
    info: SourceInfo(id: 's', name: 's'),
  ),
  [],
  [],
).readFiveTools(paths);

void main() {
  test('a zip with a nested data folder, and one with loose files', () async {
    final dir = Directory.systemTemp.createTempSync('z');
    final encoder = ZipFileEncoder()..create('${dir.path}/data.zip');
    Future<void> add(String name, String json) async {
      final f = File('${dir.path}/src/${name.replaceAll('../', 'up/')}')..createSync(recursive: true);
      f.writeAsStringSync(json);
      await encoder.addFile(f, name);
    }

    await add('repo-main/data/class/class-test.json', '{"class":[{"name":"Tester","source":"XPHB","hd":{"faces":8}}]}');
    await add('repo-main/data/spells/spells-xphb.json', '{"spell":[{"name":"Zap","source":"XPHB","level":1}]}');
    await add('repo-main/data/books.json', '{"book":[{"name":"Player Handbook 2024","source":"XPHB"}]}');
    await add('repo-main/spells/not-data.json', '{}');
    await add('../evil.json', '{}');
    await encoder.close();

    final scan = ZipSource.scan('${dir.path}/data.zip');
    expect(scan.content, ZipContent.data);
    expect(scan.prefix, 'repo-main/data/');
    final out = '${dir.path}/out';
    final paths = ZipSource.extract('${dir.path}/data.zip', scan.entries, out, prefix: scan.prefix);
    expect(paths.every((p) => p.startsWith(out)), isTrue);
    final pending = await _read(paths.where((f) => !f.endsWith('books.json')).toList());
    expect(pending.pack.classes.single.name, 'Tester');
    expect(pending.pack.bookNames['XPHB'], 'Player Handbook 2024');
  });

  // Real zips: ZIP_SRC=path/to/5etools-src.zip ZIP_BREW=path/to/homebrew.zip flutter test test/zip_source_test.dart
  final src = Platform.environment['ZIP_SRC'];
  test(
    'a real 5e.tools zip',
    () async {
      final sw = Stopwatch()..start();
      final scan = ZipSource.scan(src!);
      final out = Directory.systemTemp.createTempSync('zs').path;
      final paths = ZipSource.extract(src, scan.entries, out, prefix: scan.prefix);
      final pending = await _read(paths.where((f) => AppState.wantedDataFile(f.substring(out.length + 1))).toList());
      // ignore: avoid_print
      print(
        '${scan.content} at "${scan.prefix}": ${paths.length} files, ${pending.pack.entryCount} entries, '
        '${pending.pack.sourceCounts.length} books in ${sw.elapsedMilliseconds} ms',
      );
      expect(pending.pack.classes.any((c) => c.name == 'Wizard' && c.source == 'XPHB'), isTrue);
    },
    skip: src == null ? 'Set ZIP_SRC' : false,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  final brew = Platform.environment['ZIP_BREW'];
  test(
    'a real homebrew repository zip',
    () async {
      final sw = Stopwatch()..start();
      final scan = ZipSource.scan(brew!);
      expect(scan.content, ZipContent.homebrew);
      final tmp = Directory.systemTemp.createTempSync('zb').path;
      final files = ZipSource.homebrewFiles(brew, scan.prefix, '$tmp/_index');
      final pick = files.where((f) => f.partnered && f.usable).take(1).toList()
        ..add(files.firstWhere((f) => !f.partnered && f.kinds.contains('class')));
      final paths = ZipSource.extract(
        brew,
        [for (final f in pick) '${scan.prefix}${f.path}'],
        '$tmp/brew',
        prefix: scan.prefix,
      );
      final pending = await _read(paths);
      // ignore: avoid_print
      print(
        'homebrew at "${scan.prefix}": ${files.length} books; imported ${pick.map((f) => f.title).join(' + ')}: '
        '${pending.pack.entryCount} entries, partnered ${pending.pack.partnered}, in ${sw.elapsedMilliseconds} ms',
      );
      expect(paths.length, 2);
      expect(pending.pack.partnered, isNotEmpty);
    },
    skip: brew == null ? 'Set ZIP_BREW' : false,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
