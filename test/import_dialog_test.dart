import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/fivetools_import.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/github_source.dart';
import 'package:dnd_sheet/ui/sources_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> _feat(String name, String source) => {
  'name': name,
  'source': source,
  'entries': ['Text.'],
};

void main() {
  testWidgets('partnered and playtest books sit behind switches that start off', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final importer = FiveToolsImporter()
      ..addFile('feats.json', {
        'feat': [_feat('Alert', 'XPHB'), _feat('Hearty', 'TDCSR'), _feat('Odd', 'UAModernMagic')],
      });
    final built = importer.build(id: 'x', name: 'x');
    final pack = SourcePack.fromJson(
      built.toJson()
        ..['bookNames'] = {'XPHB': "Player's Handbook (2024)", 'TDCSR': "Tal'Dorei Campaign Setting Reborn"},
    );
    final pending = PendingImport(pack, const [], 1);
    (Set<String>, String)? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog(
              context: context,
              builder: (_) => ChooseBooksDialog(pending: pending),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(CheckboxListTile, "Player's Handbook (2024)"), findsOneWidget);
    expect(find.text("Tal'Dorei Campaign Setting Reborn"), findsNothing);
    expect(find.textContaining('Also import partnered content'), findsOneWidget);
    expect(find.textContaining('Also import Unearthed Arcana'), findsOneWidget);

    await tester.tap(find.textContaining('Also import partnered content'));
    await tester.pumpAndSettle();
    expect(find.text("Tal'Dorei Campaign Setting Reborn"), findsOneWidget);

    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(result!.$1, {'XPHB', 'TDCSR'});
  });

  testWidgets('homebrew picker hides partnered files until switched on', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final index = HomebrewIndex(const GitHubRepo('o', 'r'), 'main', [
      HomebrewFile('class/Kim; The Gunslinger.json', ['The Gunslinger'], ['GS'], false, {'class'}),
      HomebrewFile("book/Darrington; Tal'Dorei Reborn.json", ["Tal'Dorei Reborn"], ['TDCSR'], true, {
        'race',
        'subclass',
      }),
      HomebrewFile('creature/Someone; Monster Manual of Mayhem.json', ['Monster Manual of Mayhem'], ['MMM'], false, {}),
    ]);
    List<HomebrewFile>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog(
              context: context,
              builder: (_) => HomebrewPickerDialog(index: index),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('The Gunslinger'), findsOneWidget);
    expect(find.text('Classes (1)'), findsOneWidget); // grouped by category
    expect(find.text('Monster Manual of Mayhem'), findsNothing); // nothing a character can use
    expect(find.widgetWithText(CheckboxListTile, "Tal'Dorei Reborn  · Partnered"), findsNothing);
    await tester.tap(find.textContaining('Show partnered content'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, "Tal'Dorei Reborn  · Partnered"));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download 1'));
    await tester.pumpAndSettle();
    expect(result!.single.partnered, isTrue);
  });
}
