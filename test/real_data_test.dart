import 'dart:convert';
import 'dart:io';

import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/fivetools_import.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs the importer against a real 5e.tools data folder when
/// FIVETOOLS_DATA points at one; skipped otherwise.
void main() {
  final dir = Platform.environment['FIVETOOLS_DATA'];
  test('imports a real 5e.tools data folder', () async {
    final files = await AppState.findDataFiles(dir!);
    final importer = FiveToolsImporter();
    for (final f in files) {
      importer.addFile(f, jsonDecode(File(f).readAsStringSync()));
    }
    final pack = importer.build(id: 'real', name: 'real');
    final counts = pack.sourceCounts;
    // ignore: avoid_print
    print('${files.length} files, ${pack.entryCount} entries, ${importer.warnings.length} warnings');
    // ignore: avoid_print
    print((counts.entries.toList()..sort((a, b) => b.value - a.value)).take(15).map((e) => '${e.key}:${e.value}').join(' '));
    // ignore: avoid_print
    print(importer.warnings.take(8).join('\n'));
    final xphb = pack.onlySources({'XPHB'}, info: SourceInfo(id: 'x', name: 'x'));
    final fighter = xphb.classes.firstWhere((c) => c.name == 'Fighter');
    // ignore: avoid_print
    print('Fighter: d${fighter.hitDie} ${fighter.features.length} features, subclasses ${fighter.subclasses.map((s) => s.name).join(', ')}');
    // ignore: avoid_print
    print('Table: ${fighter.table.keys.join(', ')}');
    final fb = xphb.spells.firstWhere((s) => s.name == 'Fireball');
    // ignore: avoid_print
    print('Fireball: ${fb.castingTime} | ${fb.range} | ${fb.components} | ${fb.duration} | ${fb.classes}');
    expect(fighter.features, isNotEmpty);
    expect(fb.text, isNot(contains('{@')));
    final data = Compendium([xphb]);
    expect(data.classes, isNotEmpty);
  }, skip: dir == null ? 'Set FIVETOOLS_DATA to a 5e.tools data folder' : false, timeout: const Timeout(Duration(minutes: 3)));
}
