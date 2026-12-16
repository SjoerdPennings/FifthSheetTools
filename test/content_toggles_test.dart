import 'dart:convert';
import 'dart:io';

import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/fivetools_import.dart';
import 'package:dnd_sheet/data/source_names.dart';
import 'package:dnd_sheet/data/storage.dart';
import 'package:dnd_sheet/ui/sources_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> _feat(String name, String source) => {
  'name': name,
  'source': source,
  'entries': ['Text.'],
};

Future<AppState> _state() async {
  final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);
  final dir = Directory.systemTemp.createTempSync('tg');
  final state = AppState(Storage(dir), srd, [], []);
  final importer = FiveToolsImporter()
    ..addFile('feats.json', {
      'feat': [_feat('Alert', 'XPHB'), _feat('Odd', 'UAModernMagic')],
    })
    ..addFile('brew.json', {
      '_meta': {
        'sources': [
          {'json': 'MyBrew', 'full': 'My Brew'},
        ],
      },
      'feat': [_feat('Brewed', 'MyBrew')],
    });
  final built = importer.build(id: 'x', name: 'x');
  final pending = PendingImport(
    SourcePack.fromJson(
      built.toJson()
        ..['homebrew'] = ['MyBrew']
        ..['bookNames'] = {'MyBrew': 'My Brew'},
    ),
    const [],
    2,
  );
  await state.commitImport(pending, {'XPHB', 'UAModernMagic', 'MyBrew'}, 'Books');
  return state;
}

void main() {
  test('homebrew is its own kind and pack; switches leave content out and are remembered', () async {
    final state = await _state();
    expect(state.imported.map((p) => p.info.name), containsAll(['Books', 'Homebrew', 'Unearthed Arcana (playtest)']));
    bool has(String id) => state.data.featById(id) != null;
    expect([has('alert|xphb'), has('brewed|mybrew'), has('odd|uamodernmagic')], [true, true, true]);

    state.setKindEnabled(SourceKind.homebrew, false);
    expect(has('brewed|mybrew'), isFalse);
    state.setSourceEnabled('XPHB', false);
    expect(has('alert|xphb'), isFalse);
    expect(has('odd|uamodernmagic'), isTrue);
    state.setSourceEnabled('SRD5.2', false);
    expect(state.data.classes, isEmpty);

    // Saved, and applied again on the next start.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final settings = await state.storage.loadSettings();
    final again = AppState(state.storage, state.srd, await state.storage.loadPacks(), [], settings: settings);
    expect(again.data.featById('alert|xphb'), isNull);
    expect(again.data.featById('brewed|mybrew'), isNull);
    expect(again.data.featById('odd|uamodernmagic'), isNotNull);
  });

  testWidgets('game data screen lists every book with a switch', (tester) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await tester.runAsync(_state);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => AppScope(state: state!, child: child!),
        home: const SourcesScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('My Brew'), findsOneWidget);
    expect(find.text("Player's Handbook (2024)"), findsOneWidget);
    expect(find.textContaining('SOURCEBOOKS · 4 OF 4 ON'), findsOneWidget);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Homebrew (1 book)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('SOURCEBOOKS · 3 OF 4 ON'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
