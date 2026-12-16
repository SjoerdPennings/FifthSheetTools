/// Downloads the 5e.tools data files the importer needs from a GitHub
/// repository, given a link like
///   https://github.com/owner/repo
///   https://github.com/owner/repo/tree/branch
///   https://github.com/owner/repo/tree/branch/some/data/folder
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../app_state.dart';

class GitHubRepo {
  final String owner, repo;
  final String? ref;
  final String path;
  const GitHubRepo(this.owner, this.repo, {this.ref, this.path = ''});

  String get label => '$owner/$repo${ref != null ? '@$ref' : ''}${path.isNotEmpty ? '/$path' : ''}';

  /// Reads a github.com link (also "owner/repo"). Returns null if it isn't one.
  static GitHubRepo? parse(String input) {
    var s = input.trim();
    if (s.isEmpty) return null;
    s = s.replaceFirst(RegExp(r'^(https?://)?(www\.)?github\.com/', caseSensitive: false), '');
    s = s.replaceFirst(RegExp(r'[?#].*$'), '').replaceFirst(RegExp(r'/+$'), '');
    final parts = s.split('/').where((x) => x.isNotEmpty).toList();
    if (parts.length < 2 || s.contains('://')) return null;
    final repo = parts[1].replaceFirst(RegExp(r'\.git$'), '');
    if ((parts.length >= 4) && (parts[2] == 'tree' || parts[2] == 'blob')) {
      return GitHubRepo(parts[0], repo, ref: parts[3], path: parts.skip(4).join('/'));
    }
    return GitHubRepo(parts[0], repo);
  }
}

class GitHubImportException implements Exception {
  final String message;
  GitHubImportException(this.message);
  @override
  String toString() => message;
}

/// Fetches 5e.tools data from GitHub into a local folder.
class GitHubDownloader {
  final HttpClient _http = HttpClient()..userAgent = 'dnd-sheet-importer';

  Future<Object?> _getJson(Uri url) async {
    final req = await _http.getUrl(url);
    req.headers.set('Accept', 'application/vnd.github+json');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode == 404) return null;
    if (res.statusCode == 403 || res.statusCode == 429) {
      throw GitHubImportException(
        'GitHub is limiting requests right now (about 60 an hour without signing in). Try again later.',
      );
    }
    if (res.statusCode != 200) throw GitHubImportException('GitHub answered ${res.statusCode} for $url');
    return jsonDecode(body);
  }

  /// Files and folders in one repository folder: name -> (type, download url).
  Future<Map<String, (String, String?)>?> _list(GitHubRepo r, String ref, String path) async {
    final url = Uri.https('api.github.com', '/repos/${r.owner}/${r.repo}/contents/$path', {'ref': ref});
    final j = await _getJson(url);
    if (j is! List) return null;
    return {
      for (final e in j.whereType<Map>()) e['name'].toString(): (e['type'].toString(), e['download_url']?.toString()),
    };
  }

  /// Looks through the whole repository (one request) for the shallowest
  /// folder that contains both class/ and spells/ folders.
  Future<String?> _findDataFolder(GitHubRepo r, String ref) async {
    final j = await _getJson(
      Uri.https('api.github.com', '/repos/${r.owner}/${r.repo}/git/trees/$ref', {'recursive': '1'}),
    );
    if (j is! Map || j['tree'] is! List) return null;
    final dirs = {
      for (final e in (j['tree'] as List).whereType<Map>())
        if (e['type'] == 'tree') e['path'].toString(),
    };
    final candidates = <String>[];
    for (final d in dirs) {
      if (p.posix.basename(d) != 'class') continue;
      final parent = p.posix.dirname(d) == '.' ? '' : p.posix.dirname(d);
      final spells = parent.isEmpty ? 'spells' : '$parent/spells';
      if (!dirs.contains(spells)) continue;
      if (r.path.isNotEmpty && !(parent == r.path || parent.startsWith('${r.path}/'))) continue;
      candidates.add(parent);
    }
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) => '/'.allMatches(a).length.compareTo('/'.allMatches(b).length));
    return candidates.first;
  }

  /// Downloads the wanted files into [dest] (keeping class/ and spells/
  /// subfolders) and returns their local paths.
  Future<List<String>> download(GitHubRepo r, Directory dest, {void Function(String status)? onStatus}) async {
    try {
      onStatus?.call('Looking up ${r.owner}/${r.repo} on GitHub…');
      var ref = r.ref;
      if (ref == null) {
        final info = await _getJson(Uri.https('api.github.com', '/repos/${r.owner}/${r.repo}'));
        if (info is! Map) throw GitHubImportException('Could not find the repository ${r.owner}/${r.repo} on GitHub.');
        ref = info['default_branch']?.toString() ?? 'main';
      }

      // Find the data folder: the linked folder, its "data" subfolder, or
      // else any folder in the repository that holds class/ and spells/.
      bool isData(Map<String, (String, String?)>? l) =>
          l != null && (l.containsKey('class') || l.containsKey('spells') || l.containsKey('races.json'));
      String? base;
      Map<String, (String, String?)>? top;
      for (final candidate in [r.path, r.path.isEmpty ? 'data' : '${r.path}/data']) {
        final listing = await _list(r, ref, candidate);
        if (isData(listing)) {
          base = candidate;
          top = listing;
          break;
        }
      }
      if (base == null) {
        onStatus?.call('Searching ${r.owner}/${r.repo} for its data folder…');
        final found = await _findDataFolder(r, ref);
        if (found != null) {
          final listing = await _list(r, ref, found);
          if (isData(listing)) {
            base = found;
            top = listing;
          }
        }
      }
      if (base == null || top == null) {
        throw GitHubImportException(
          'No 5e.tools data folder found in ${r.label}. Link to the repository or its "data" folder.',
        );
      }

      final wanted = <String, String>{}; // relative path -> download url
      top.forEach((name, e) {
        if (e.$1 == 'file' &&
            e.$2 != null &&
            (AppState.wantedDataFile(name) || name == 'books.json' || name == 'adventures.json')) {
          wanted[name] = e.$2!;
        }
      });
      for (final sub in const ['class', 'spells']) {
        if (top[sub]?.$1 != 'dir') continue;
        final listing = await _list(r, ref, '$base/$sub') ?? const {};
        listing.forEach((name, e) {
          if (e.$1 == 'file' && e.$2 != null && AppState.wantedDataFile('$sub/$name')) wanted['$sub/$name'] = e.$2!;
        });
      }
      if (wanted.isEmpty) {
        throw GitHubImportException('The data folder in ${r.label} has none of the files the importer reads.');
      }

      // Download a few at a time.
      final entries = wanted.entries.toList();
      var done = 0;
      final out = <String>[];
      Future<void> fetch(MapEntry<String, String> e) async {
        final file = File(p.join(dest.path, e.key));
        await file.parent.create(recursive: true);
        final req = await _http.getUrl(Uri.parse(e.value));
        final res = await req.close();
        if (res.statusCode != 200) throw GitHubImportException('Download of ${e.key} failed (${res.statusCode}).');
        await res.pipe(file.openWrite());
        if (AppState.wantedDataFile(e.key)) out.add(file.path);
        done++;
        onStatus?.call('Downloading 5e.tools data… $done of ${entries.length} files');
      }

      for (var i = 0; i < entries.length; i += 6) {
        await Future.wait(entries.skip(i).take(6).map(fetch));
      }
      out.sort();
      return out;
    } on SocketException catch (e) {
      throw GitHubImportException('Could not reach GitHub: ${e.message}');
    } finally {
      _http.close();
    }
  }
}
