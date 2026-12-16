@Tags(['preview'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/storage.dart';
import 'package:dnd_sheet/models/character.dart';
import 'package:dnd_sheet/ui/home_screen.dart';
import 'package:dnd_sheet/ui/sheet_screen.dart';
import 'package:dnd_sheet/ui/sources_screen.dart';
import 'package:dnd_sheet/ui/wizard_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Renders the main screens at phone size with real fonts, as a preview of
/// the Android layout. Run with:
///   flutter test --update-goldens --tags preview test/preview
/// Images land in test/preview/goldens/.
const _fonts = '/home/sjoerd/snap/flutter/common/flutter/bin/cache/artifacts/material_fonts';

Future<void> _loadFonts() async {
  Future<ByteData> bytes(String f) async => ByteData.sublistView(File('$_fonts/$f').readAsBytesSync());
  final roboto = FontLoader('Roboto');
  for (final f in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Light.ttf']) {
    roboto.addFont(bytes(f));
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')..addFont(bytes('MaterialIcons-Regular.otf'))).load();
}

void main() {
  final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);

  AppState makeState() {
    final state = AppState(Storage(Directory.systemTemp.createTempSync('pv')), srd, [], []);
    final d = state.data;
    T pick<T extends Entry>(List<T> l, String n) => l.firstWhere((e) => e.name == n);
    final c = Character(id: 'mira', name: 'Mira Thistledown', playerName: 'Sjoerd', alignment: 'Neutral Good')
      ..species = pick(d.species, 'Elf').ref
      ..background = pick(d.backgrounds, 'Sage').ref
      ..classes.add(ClassLevel(ref: pick(d.classes, 'Wizard').ref, level: 5, subclass: d.subclassesFor(pick(d.classes, 'Wizard').id).first.ref))
      ..baseScores.addAll({'str': 8, 'dex': 14, 'con': 13, 'int': 15, 'wis': 12, 'cha': 10})
      ..backgroundBonus.addAll({'int': 2, 'con': 1})
      ..skillProficiencies.addAll(['arcana', 'history', 'investigation', 'insight'])
      ..currency['gp'] = 42
      ..slotsUsed[0] = 1;
    for (final (n, prepared) in [('Fire Bolt', true), ('Mage Hand', true), ('Magic Missile', true), ('Shield', true), ('Misty Step', true), ('Fireball', true), ('Detect Magic', false)]) {
      final s = pick(d.spells, n);
      c.spells.add(KnownSpell(ref: s.ref, level: s.level, prepared: prepared));
    }
    for (final (n, eq) in [('Quarterstaff', true), ('Dagger', true), ('Spellbook', false), ("Scholar's Pack", false)]) {
      c.inventory.add(InventoryItem(name: n, ref: pick(d.items, n).ref, equipped: eq));
    }
    c.currentHp = CharacterStats(c, d).maxHp - 6;
    state.addCharacter(c);
    final f = Character(id: 'brok', name: 'Brok Ironfist', classes: [ClassLevel(ref: pick(d.classes, 'Fighter').ref, level: 3)])
      ..species = pick(d.species, 'Dwarf').ref;
    state.addCharacter(f);
    return state;
  }

  Future<void> shoot(WidgetTester tester, Widget home, String name, {Future<void> Function()? then}) async {
    tester.view.physicalSize = const Size(412 * 2.625, 915 * 2.625);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.runAsync(_loadFonts);
    final state = makeState();
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF8E1B1B))),
      darkTheme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF8E1B1B), brightness: Brightness.dark)),
      builder: (c, child) => AppScope(state: state, child: child!),
      home: home,
    ));
    await tester.pumpAndSettle();
    if (then != null) await then();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
  }

  testWidgets('1 characters', (t) => shoot(t, const HomeScreen(), '1-characters'));
  testWidgets('2 sheet', (t) => shoot(t, const SheetScreen(characterId: 'mira'), '2-sheet'));
  testWidgets('3 sheet scrolled', (t) => shoot(t, const SheetScreen(characterId: 'mira'), '3-sheet-skills', then: () async {
        await t.drag(find.byType(Scrollable).last, const Offset(0, -1400));
        await t.pumpAndSettle();
      }));
  testWidgets('4 spells', (t) => shoot(t, const SheetScreen(characterId: 'mira', initialTab: 4), '4-spells'));
  testWidgets('5 inventory', (t) => shoot(t, const SheetScreen(characterId: 'mira', initialTab: 3), '5-inventory'));
  testWidgets('6 build', (t) => shoot(t, const SheetScreen(characterId: 'mira', initialTab: 1), '6-build'));
  testWidgets('7 new character', (t) => shoot(t, const WizardScreen(), '7-new-character'));
  testWidgets('8 game data', (t) => shoot(t, const SourcesScreen(), '8-game-data'));
}
