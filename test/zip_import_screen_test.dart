import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/storage.dart';
import 'package:dnd_sheet/ui/sources_screen.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _Picker extends FileSelectorPlatform {
  _Picker(this.path);
  final String path;
  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => XFile(path);
}

class _Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.createTempSync('tp').path;
}

/// Runs "Import a zip file…" through the real screen, background isolates
/// included (this once failed on sending an unsendable closure).
void main() {
  testWidgets('importing a zip from the Game data screen reaches the book picker', (tester) async {
    final dir = Directory.systemTemp.createTempSync('zi');
    final zip = '${dir.path}/data.zip';
    await tester.runAsync(() async {
      final encoder = ZipFileEncoder()..create(zip);
      for (final (name, json) in [
        ('src-main/data/class/class-test.json', '{"class":[{"name":"Tester","source":"XPHB","hd":{"faces":8}}]}'),
        ('src-main/data/spells/spells-test.json', '{"spell":[{"name":"Zap","source":"XPHB","level":1}]}'),
      ]) {
        final f = File('${dir.path}/$name')..createSync(recursive: true);
        f.writeAsStringSync(json);
        await encoder.addFile(f, name);
      }
      await encoder.close();
    });
    FileSelectorPlatform.instance = _Picker(zip);
    PathProviderPlatform.instance = _Paths();
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final srd = SourcePack.fromJson(jsonDecode(File('assets/data/srd52.json').readAsStringSync()), builtIn: true);
    final state = AppState(Storage(Directory.systemTemp.createTempSync('st')), srd, [], []);
    await tester.pumpWidget(
      MaterialApp(
        builder: (c, child) => AppScope(state: state, child: child!),
        home: const SourcesScreen(),
      ),
    );
    await tester.tap(find.text('Import a zip file…'));
    for (var i = 0; i < 40 && find.text('Choose books to import').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump();
    }
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Choose books to import'), findsOneWidget);
  });
}
