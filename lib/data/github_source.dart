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

  /// Where the repository's files are served from, e.g. for book images
  /// (the default branch when the link names none).
  String get rawBase =>
      ['https://raw.githubusercontent.com', owner, repo, ref ?? 'HEAD', if (path.isNotEmpty) path].join('/');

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

/// One file in the 5e.tools homebrew repository.
class HomebrewFile {
  /// Path in the repository, e.g. "class/Author; Title.json".
  final String path;
  final List<String> names;
  final List<String> sources;
  final bool partnered;

  /// What the file holds that the importer reads: class, subclass, race,
  /// background, feat, spell, item.
  final Set<String> kinds;
  HomebrewFile(this.path, this.names, this.sources, this.partnered, this.kinds);

  String get fileName => p.posix.basename(path);

  /// The repository folder: book, adventure, collection, class, spell…
  String get category => path.contains('/') ? path.split('/').first : '';

  /// Whether it holds anything a character sheet can use.
  bool get usable => kinds.isNotEmpty;
  String get author => fileName.contains(';') ? fileName.split(';').first.trim() : '';
  String get title {
    if (names.isNotEmpty) return names.join(', ');
    final base = fileName.replaceFirst(RegExp(r'\.json$'), '');
    return base.contains(';') ? base.split(';').skip(1).join(';').trim() : base;
  }
}

/// The homebrew repository's own index (`_generated/`), and where to fetch files.
class HomebrewIndex {
  final GitHubRepo repo;
  final String ref;
  final List<HomebrewFile> files;
  HomebrewIndex(this.repo, this.ref, this.files);

  /// Reads the repository's `_generated/index-meta.json` and
  /// `index-props.json`: every file (so whole books show up even when they
  /// hold no character options), with what it contains that the importer reads.
  static List<HomebrewFile> filesFrom(Map meta, Map props) {
    final kinds = <String, Set<String>>{};
    props.forEach((kind, files) {
      if (files is! Map) return;
      for (final path in files.keys) {
        final set = kinds[path.toString()] ??= {};
        final k = kind == 'baseitem' ? 'item' : kind.toString();
        if (homebrewKinds.containsKey(k)) set.add(k);
      }
    });
    List<String> strings(Object? v) => v is List ? v.map((e) => e.toString()).toList() : const [];
    final out = <HomebrewFile>[];
    kinds.forEach((path, k) {
      final m = meta[p.posix.basename(path)];
      out.add(
        HomebrewFile(
          path,
          strings(m is Map ? m['n'] : null),
          strings(m is Map ? m['a'] : null),
          m is Map && (m['p'] == 1 || m['p'] == true),
          k,
        ),
      );
    });
    out.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return out;
  }
}

/// Labels for the homebrew repository's folders.
const homebrewCategories = {
  'book': 'Books',
  'adventure': 'Adventures',
  'collection': 'Collections',
  'class': 'Classes',
  'subclass': 'Subclasses',
  'race': 'Species',
  'background': 'Backgrounds',
  'feat': 'Feats',
  'spell': 'Spells',
  'item': 'Items',
};

/// Homebrew file properties the importer understands, and their labels.
const homebrewKinds = {
  'class': 'Classes',
  'subclass': 'Subclasses',
  'race': 'Species',
  'background': 'Backgrounds',
  'feat': 'Feats',
  'spell': 'Spells',
  'item': 'Items',
  'condition': 'Conditions',
  'action': 'Actions',
  'variantrule': 'Rules',
  'bookData': 'Book text',
};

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

  Uri _raw(GitHubRepo r, String ref, String path) =>
      Uri(scheme: 'https', host: 'raw.githubusercontent.com', pathSegments: [r.owner, r.repo, ref, ...path.split('/')]);

  /// The branch to use: the one in the link, or the repository's default.
  Future<String> resolveRef(GitHubRepo r) => _ref(r);

  /// The newest commit on [ref], to tell whether a repository changed.
  Future<String?> latestSha(GitHubRepo r, String ref) async {
    final req = await _http.getUrl(Uri.https('api.github.com', '/repos/${r.owner}/${r.repo}/commits/$ref'));
    req.headers.set('Accept', 'application/vnd.github.sha');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode == 403 || res.statusCode == 429) {
      throw GitHubImportException('GitHub is limiting requests right now. Try again later.');
    }
    return res.statusCode == 200 ? body.trim() : null;
  }

  Future<String> _ref(GitHubRepo r) async {
    if (r.ref != null) return r.ref!;
    final info = await _getJson(Uri.https('api.github.com', '/repos/${r.owner}/${r.repo}'));
    if (info is! Map) throw GitHubImportException('Could not find the repository ${r.owner}/${r.repo} on GitHub.');
    return info['default_branch']?.toString() ?? 'main';
  }

  Future<Object?> _getRawJson(Uri url) async {
    final req = await _http.getUrl(url);
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) return null;
    return jsonDecode(body);
  }

  /// If the repository is laid out like the 5e.tools homebrew repository
  /// (with a `_generated` index), returns its index of usable files.
  Future<HomebrewIndex?> homebrewIndex(GitHubRepo r, {void Function(String)? onStatus}) async {
    try {
      onStatus?.call('Looking up ${r.owner}/${r.repo} on GitHub…');
      final ref = await _ref(r);
      final meta = await _getRawJson(_raw(r, ref, '_generated/index-meta.json'));
      if (meta is! Map) return null;
      onStatus?.call('Reading the homebrew index…');
      final props = await _getRawJson(_raw(r, ref, '_generated/index-props.json'));
      if (props is! Map) return null;
      return HomebrewIndex(r, ref, HomebrewIndex.filesFrom(meta, props));
    } on SocketException catch (e) {
      throw GitHubImportException('Could not reach GitHub: ${e.message}');
    }
  }

  /// Downloads chosen homebrew files into [dest] and returns their paths.
  Future<List<String>> downloadHomebrew(
    HomebrewIndex index,
    List<HomebrewFile> files,
    Directory dest, {
    void Function(String status)? onStatus,
  }) async {
    final out = <String>[];
    var done = 0;
    try {
      Future<void> fetch(HomebrewFile f) async {
        final file = File(p.joinAll([dest.path, ...f.path.split('/')]));
        await file.parent.create(recursive: true);
        final req = await _http.getUrl(_raw(index.repo, index.ref, f.path));
        final res = await req.close();
        if (res.statusCode != 200) throw GitHubImportException('Download of ${f.fileName} failed (${res.statusCode}).');
        await res.pipe(file.openWrite());
        out.add(file.path);
        done++;
        onStatus?.call('Downloading homebrew… $done of ${files.length} files');
      }

      for (var i = 0; i < files.length; i += 6) {
        await Future.wait(files.skip(i).take(6).map(fetch));
      }
    } on SocketException catch (e) {
      throw GitHubImportException('Could not reach GitHub: ${e.message}');
    } finally {
      _http.close();
    }
    out.sort();
    return out;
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
      // A data folder has the class/ and spells/ folders, or the top-level
      // files (races.json, feats.json…). A site's root can have a spells/
      // folder of its own, so one of them alone isn't enough.
      bool isData(Map<String, (String, String?)>? l) =>
          l != null &&
          ((l['class']?.$1 == 'dir' && l['spells']?.$1 == 'dir') ||
              const ['races.json', 'backgrounds.json', 'feats.json'].any((f) => l[f]?.$1 == 'file'));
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
        throw GitHubImportException('No data folder found in ${r.label}. Link to the repository or its "data" folder.');
      }

      final wanted = <String, String>{}; // relative path -> download url
      top.forEach((name, e) {
        if (e.$1 == 'file' &&
            e.$2 != null &&
            (AppState.wantedDataFile(name) || name == 'books.json' || name == 'adventures.json')) {
          wanted[name] = e.$2!;
        }
      });
      for (final sub in const ['class', 'spells', 'book', 'adventure']) {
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
        onStatus?.call('Downloading data from external sources… $done of ${entries.length} files');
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
