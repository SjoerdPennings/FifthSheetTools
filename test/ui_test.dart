import 'dart:convert';
import 'dart:io';

import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/storage.dart';
import 'package:dnd_sheet/models/character.dart';
import 'package:dnd_sheet/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);

  AppState makeState() {
    final dir = Directory.systemTemp.createTempSync('sheet_test');
    final state = AppState(Storage(dir), srd, [], []);
    final data = state.data;
    final c = state.createCharacter()
      ..name = 'Elara'
      ..species = data.species.first.ref
      ..background = data.backgrounds.first.ref
      ..classes.add(ClassLevel(ref: data.classes.firstWhere((e) => e.name == 'Wizard').ref, level: 3))
      ..spells.add(KnownSpell(ref: data.spells.firstWhere((e) => e.level == 1).ref, level: 1))
      ..inventory.add(
        InventoryItem(name: 'Dagger', ref: data.items.firstWhere((e) => e.name == 'Dagger').ref, equipped: true),
      );
    c.currentHp = CharacterStats(c, data).maxHp;
    return state;
  }

  for (final size in const [Size(1400, 900), Size(420, 860)]) {
    testWidgets('every screen renders at ${size.width.toInt()} wide', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final state = makeState();
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => AppScope(state: state, child: child!),
          home: const HomeScreen(),
        ),
      );
      expect(find.text('Elara'), findsOneWidget);
      await tester.tap(find.text('Elara'));
      await tester.pumpAndSettle();
      for (final tab in ['Build', 'Features', 'Inventory', 'Spells', 'Notes', 'Sheet']) {
        await tester.ensureVisible(find.widgetWithText(Tab, tab));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(Tab, tab));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: tab);
      }
      expect(find.text('Armor Class'), findsOneWidget);
      // Back to the list, then the game data screen.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Game data'));
      await tester.pumpAndSettle();
      expect(find.textContaining('System Reference Document'), findsWidgets);
    });
  }
}
