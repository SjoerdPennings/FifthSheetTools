import 'dart:io';

import 'package:dnd_sheet/app_state.dart';
import 'package:dnd_sheet/data/compendium.dart';
import 'package:dnd_sheet/data/github_source.dart';
import 'package:dnd_sheet/data/storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('GitHub links are understood', () {
    final a = GitHubRepo.parse('https://github.com/5etools-mirror-3/5etools-src')!;
    expect((a.owner, a.repo, a.ref, a.path), ('5etools-mirror-3', '5etools-src', null, ''));
    final b = GitHubRepo.parse('github.com/owner/repo.git/')!;
    expect((b.owner, b.repo), ('owner', 'repo'));
    final c = GitHubRepo.parse('https://github.com/owner/repo/tree/main/data?x=1')!;
    expect((c.ref, c.path), ('main', 'data'));
    expect(GitHubRepo.parse('owner/repo')!.repo, 'repo');
    expect(GitHubRepo.parse('https://example.com/a/b'), isNull);
    expect(GitHubRepo.parse('just-text'), isNull);
  });

  // Downloads from GitHub, so only runs when GITHUB_REPO is set, e.g.
  // GITHUB_REPO=https://github.com/5etools-mirror-3/5etools-src flutter test test/github_source_test.dart
  final repo = Platform.environment['GITHUB_REPO'];
  test(
    'downloads and imports a real repository',
    () async {
      final dest = Directory.systemTemp.createTempSync('gh');
      final statuses = <String>[];
      final paths = await GitHubDownloader().download(GitHubRepo.parse(repo!)!, dest, onStatus: statuses.add);
      // ignore: avoid_print
      print('${paths.length} files; last status: ${statuses.last}');
      expect(paths.any((f) => f.endsWith('class-wizard.json')), isTrue);
      expect(File('${dest.path}/books.json').existsSync(), isTrue);
      final state = AppState(Storage(Directory.systemTemp.createTempSync('st')), SourcePack(info: SourceInfo(id: 's', name: 's')), [], []);
      final pending = await state.readFiveTools(paths);
      // ignore: avoid_print
      print('${pending.pack.entryCount} entries, ${pending.pack.sourceCounts.length} books, XPHB = ${pending.pack.bookNames['XPHB']}');
      expect(pending.pack.classes.any((c) => c.name == 'Wizard' && c.source == 'XPHB'), isTrue);
      dest.deleteSync(recursive: true);
    },
    skip: repo == null ? 'Set GITHUB_REPO to run' : false,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
