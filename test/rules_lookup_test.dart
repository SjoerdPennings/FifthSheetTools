import 'dart:convert';
import 'dart:io';

import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/fivetools_import.dart';
import 'package:dnd_sheet/data/storage.dart';
import 'package:dnd_sheet/ui/rules_lookup_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);

  test('conditions, actions and variant rules are imported', () {
    final pack =
        (FiveToolsImporter()
              ..addFile('conditionsdiseases.json', {
                'condition': [
                  {
                    'name': 'Dazed',
                    'source': 'XPHB',
                    'entries': ['You can\'t take reactions.'],
                  },
                ],
              })
              ..addFile('actions.json', {
                'action': [
                  {
                    'name': 'Dash',
                    'source': 'XPHB',
                    'entries': ['Extra movement.'],
                  },
                ],
              }))
            .build(id: 'x', name: 'x');
    expect(pack.rules.map((r) => '${r.category}: ${r.name}'), ['Condition: Dazed', 'Action: Dash']);
    expect(srd.rules.where((r) => r.category == 'Condition').length, greaterThanOrEqualTo(15));
  });

  testWidgets('the lookup lists rules, conditions and spells', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState(Storage(Directory.systemTemp.createTempSync('rl')), srd, [], []);
    await tester.pumpWidget(
      MaterialApp(
        builder: (c, child) => AppScope(state: state, child: child!),
        home: const RulesLookupScreen(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Conditions'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Blinded'));
    await tester.pumpAndSettle();
    expect(find.textContaining("Can’t See"), findsWidgets);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Spells'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'fireball');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Fireball'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
