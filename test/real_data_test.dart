import 'dart:convert';
import 'dart:io';

import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/fivetools_import.dart';
import 'package:dnd_sheet/data/source_names.dart';
import 'package:dnd_sheet/data/storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs the importer against a real 5e.tools data folder when
/// FIVETOOLS_DATA points at one; skipped otherwise.
void main() {
  final dir = Platform.environment['FIVETOOLS_DATA'];
  test(
    'imports a real 5e.tools data folder',
    () async {
      final files = await AppState.findDataFiles(dir!);
      final importer = FiveToolsImporter();
      for (final f in files) {
        importer.addFile(f, jsonDecode(File(f).readAsStringSync()));
      }
      final state = AppState(
        Storage(Directory.systemTemp.createTempSync('rd')),
        SourcePack(
          info: SourceInfo(id: 's', name: 's'),
        ),
        [],
        [],
      );
      final pending = await state.readFiveTools(files);
      final pack = pending.pack;
      // ignore: avoid_print
      print(
        (pack.sourceCounts.keys.toList()..sort())
            .map((s) => '$s=${pack.bookNames[s]}${isPlaytest(s) ? ' [UA]' : ''}')
            .join('\n'),
      );
      final saved = await state.commitImport(pending, pack.sourceCounts.keys.toSet(), 'All');
      // ignore: avoid_print
      print(saved.map((p) => '${p.info.name}: ${p.bookSources.length} books').join(' | '));
      expect(saved.length, 3);
      final all = Compendium([
        SourcePack(
          info: SourceInfo(id: 's', name: 's'),
        ),
        ...saved,
      ]);
      final fighters = all.classes
          .where((c) => c.name == 'Fighter' && !all.isSuperseded(c))
          .map((c) => c.source)
          .toList();
      // ignore: avoid_print
      print(
        'Visible Fighters: $fighters; hidden spells: ${all.spells.where(all.isSuperseded).length} of ${all.spells.length}',
      );
      expect(fighters, ['XPHB']);
      final visible = all.classes
          .where((c) => all.classFilters.every((f) => f.$2(c)))
          .map((c) => '${c.name} (${c.source})');
      // ignore: avoid_print
      print('Visible classes: ${visible.join(', ')}');
      final counts = pack.sourceCounts;
      // ignore: avoid_print
      print('${files.length} files, ${pack.entryCount} entries, ${importer.warnings.length} warnings');
      // ignore: avoid_print
      print(
        (counts.entries.toList()..sort((a, b) => b.value - a.value))
            .take(15)
            .map((e) => '${e.key}:${e.value}')
            .join(' '),
      );
      // ignore: avoid_print
      print(importer.warnings.take(8).join('\n'));
      final xphb = pack.onlySources({'XPHB'}, info: SourceInfo(id: 'x', name: 'x'));
      final fighter = xphb.classes.firstWhere((c) => c.name == 'Fighter');
      // ignore: avoid_print
      print(
        'Fighter: d${fighter.hitDie} ${fighter.features.length} features, subclasses ${fighter.subclasses.map((s) => s.name).join(', ')}',
      );
      // ignore: avoid_print
      print('Table: ${fighter.table.keys.join(', ')}');
      final fb = xphb.spells.firstWhere((s) => s.name == 'Fireball');
      // ignore: avoid_print
      print('Fireball: ${fb.castingTime} | ${fb.range} | ${fb.components} | ${fb.duration} | ${fb.classes}');
      expect(fighter.features, isNotEmpty);
      expect(fb.text, isNot(contains('{@')));
      final data = Compendium([xphb]);
      expect(data.classes, isNotEmpty);
    },
    skip: dir == null ? 'Set FIVETOOLS_DATA to a 5e.tools data folder' : false,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test('links between real books and adventures lead somewhere', () async {
    final files = (await AppState.findDataFiles(dir!))
        .where((f) => f.contains('/book/') || f.contains('/adventure/'))
        .toList();
    expect(files.any((f) => f.contains('/adventure/')), isTrue);
    final importer = FiveToolsImporter();
    for (final f in files) {
      importer.addFile(f, jsonDecode(File(f).readAsStringSync()));
    }
    final books = {for (final b in importer.build(id: 'x', name: 'x').books) b.id: b};
    var ok = 0, missingBook = 0, sectionOnly = 0, badChapter = 0, notFound = 0;
    final link = RegExp(r'\]\(book:([^)]*)\)');
    for (final b in books.values) {
      for (final c in b.chapters) {
        for (final (_, text) in c.sections) {
          for (final m in link.allMatches(text)) {
            final parts = m[1]!.split('/').map(Uri.decodeComponent).toList();
            final target = books['${parts[0].toLowerCase()}|book'];
            if (target == null) {
              missingBook++;
              continue;
            }
            final ch = int.tryParse(parts[1]);
            if (ch == null && parts[1].isNotEmpty) {
              // A place name instead of a chapter number: searched for in the whole book.
              final name = '**${parts[1].toLowerCase()}';
              target.chapters.any((c) => c.sections.any((s) => s.$2.toLowerCase().contains(name)))
                  ? sectionOnly++
                  : notFound++;
              continue;
            }
            if (ch != null && ch >= target.chapters.length) {
              badChapter++;
              // ignore: avoid_print
              print('bad chapter: ${b.id} -> ${m[1]} (${target.chapters.length} chapters)');
              continue;
            }
            final header = parts[2].toLowerCase();
            if (ch == null || header.isEmpty || target.chapters[ch].sections.any((s) => s.$1.toLowerCase() == header)) {
              ok++;
            } else if (target.chapters[ch].sections.any((s) => s.$2.toLowerCase().contains('**$header'))) {
              sectionOnly++;
            } else {
              notFound++;
              // ignore: avoid_print
              if (notFound < 15) print('heading not found: ${b.id} -> ${m[1]}');
            }
          }
        }
      }
    }
    // ignore: avoid_print
    print(
      '${books.length} books/adventures (${books.values.where((b) => b.adventure).length} adventures); '
      'links: $ok exact, $sectionOnly to a heading inside a page, $badChapter bad chapter, '
      '$notFound heading not found, $missingBook to books not in this data',
    );
    expect(badChapter, 0);
  }, skip: dir == null ? 'Set FIVETOOLS_DATA to a 5e.tools data folder' : false);
}
