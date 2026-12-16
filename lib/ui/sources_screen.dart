import 'dart:io';
import 'dart:isolate';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../app_state.dart';
import '../data/compendium.dart';
import '../data/github_source.dart';
import '../data/zip_source.dart';
import '../data/source_names.dart';
import 'widgets.dart';

/// Lists the bundled SRD and any 5e.tools data imported on this device.
class SourcesScreen extends StatefulWidget {
  const SourcesScreen({super.key});

  @override
  State<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends State<SourcesScreen> {
  bool _busy = false;
  String _status = 'Reading 5e.tools data…';

  /// Asks for a GitHub link, downloads the data files (or, for the homebrew
  /// repository, the files the user picks), and returns their paths, the
  /// temporary folder, and whether partnered files were picked.
  Future<(List<String>, Directory, bool, bool)?> _downloadFromGitHub() async {
    final messenger = ScaffoldMessenger.of(context);
    final ctrl = TextEditingController();
    final repo = await showDialog<GitHubRepo>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final parsed = GitHubRepo.parse(ctrl.text);
          return AlertDialog(
            title: const Text('Import from GitHub'),
            content: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Paste the link to a GitHub repository with 5e.tools data, or to the 5e.tools homebrew '
                    'repository to choose homebrew from it. You can also link to a branch or a folder.',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Repository link',
                      hintText: 'https://github.com/owner/repository',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setLocal(() {}),
                    onSubmitted: (_) {
                      if (parsed != null) Navigator.pop(ctx, parsed);
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    ctrl.text.trim().isEmpty
                        ? 'Only the files the importer uses are downloaded (classes, species, backgrounds, feats, '
                              'spells and items), and only to this device.'
                        : parsed == null
                        ? 'That doesn\'t look like a GitHub repository link.'
                        : 'Will import from ${parsed.label}',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: parsed == null ? null : () => Navigator.pop(ctx, parsed),
                child: const Text('Download'),
              ),
            ],
          );
        },
      ),
    );
    if (repo == null) return null;
    setState(() {
      _busy = true;
      _status = 'Connecting to GitHub…';
    });
    final dest = Directory(
      p.join((await getTemporaryDirectory()).path, 'dnd-sheet-github-${DateTime.now().millisecondsSinceEpoch}'),
    );
    void status(String s) {
      if (mounted) setState(() => _status = s);
    }

    try {
      final downloader = GitHubDownloader();
      // The 5e.tools homebrew repository: let the user pick files from its index.
      final index = await downloader.homebrewIndex(repo, onStatus: status);
      if (index != null) {
        if (!mounted) return null;
        setState(() => _busy = false);
        final chosen = await showDialog<List<HomebrewFile>>(
          context: context,
          builder: (_) => HomebrewPickerDialog(index: index),
        );
        if (chosen == null || chosen.isEmpty) return null;
        setState(() => _busy = true);
        final paths = await downloader.downloadHomebrew(index, chosen, dest, onStatus: status);
        return (paths, dest, chosen.any((f) => f.partnered), chosen.any((f) => !f.partnered));
      }
      return (await downloader.download(repo, dest, onStatus: status), dest, false, false);
    } on GitHubImportException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message), duration: const Duration(seconds: 8)));
      if (mounted) setState(() => _busy = false);
      if (await dest.exists()) await dest.delete(recursive: true);
      return null;
    }
  }

  /// Asks for a zip file and extracts what the importer needs: a 5e.tools
  /// data folder, homebrew picked from the homebrew repository's index, or
  /// all JSON files in it.
  Future<(List<String>, Directory, bool, bool)?> _extractZip() async {
    final messenger = ScaffoldMessenger.of(context);
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Zip file', extensions: ['zip']),
      ],
    );
    if (file == null) return null;
    final zip = file.path;
    setState(() {
      _busy = true;
      _status = 'Reading the zip file…';
    });
    final dest = Directory(
      p.join((await getTemporaryDirectory()).path, 'dnd-sheet-zip-${DateTime.now().millisecondsSinceEpoch}'),
    );
    try {
      final scan = await Isolate.run(() => ZipSource.scan(zip));
      switch (scan.content) {
        case ZipContent.none:
          messenger.showSnackBar(const SnackBar(content: Text('That zip file has no JSON files in it.')));
          setState(() => _busy = false);
          return null;
        case ZipContent.homebrew:
          final prefix = scan.prefix;
          final tmp = p.join(dest.path, '_index');
          final files = await Isolate.run(() => ZipSource.homebrewFiles(zip, prefix, tmp));
          if (!mounted) return null;
          setState(() => _busy = false);
          final chosen = await showDialog<List<HomebrewFile>>(
            context: context,
            builder: (_) => HomebrewPickerDialog(index: HomebrewIndex(const GitHubRepo('', ''), '', files)),
          );
          if (chosen == null || chosen.isEmpty) {
            if (await dest.exists()) await dest.delete(recursive: true);
            return null;
          }
          setState(() {
            _busy = true;
            _status = 'Unpacking ${chosen.length} homebrew files…';
          });
          final entries = [for (final f in chosen) '$prefix${f.path}'];
          final target = p.join(dest.path, 'brew');
          final paths = await Isolate.run(() => ZipSource.extract(zip, entries, target, prefix: prefix));
          return (paths, dest, chosen.any((f) => f.partnered), chosen.any((f) => !f.partnered));
        case ZipContent.data || ZipContent.loose:
          setState(() => _status = 'Unpacking ${scan.entries.length} files…');
          final entries = scan.entries;
          final prefix = scan.prefix;
          final target = dest.path;
          final paths = await Isolate.run(() => ZipSource.extract(zip, entries, target, prefix: prefix));
          // books.json and adventures.json only supply names; don't import them as data.
          final data = scan.content == ZipContent.data
              ? paths.where((f) => AppState.wantedDataFile(p.relative(f, from: target))).toList()
              : paths;
          return (data, dest, false, false);
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not read the zip file: $e')));
      if (mounted) setState(() => _busy = false);
      if (await dest.exists()) await dest.delete(recursive: true);
      return null;
    }
  }

  Future<void> _import({bool folder = false, bool github = false, bool zip = false}) async {
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    List<String> paths;
    Directory? downloaded;
    var pickedPartnered = false;
    var pickedHomebrew = false;
    if (github || zip) {
      final got = github ? await _downloadFromGitHub() : await _extractZip();
      if (got == null) return;
      (paths, downloaded, pickedPartnered, pickedHomebrew) = got;
      if (paths.isEmpty) {
        setState(() => _busy = false);
        messenger.showSnackBar(const SnackBar(content: Text('Nothing the importer can read was found.')));
        return;
      }
    } else if (folder) {
      final dir = await getDirectoryPath(confirmButtonText: 'Import');
      if (dir == null) return;
      setState(() => _busy = true);
      paths = await AppState.findDataFiles(dir);
      if (paths.isEmpty) {
        setState(() => _busy = false);
        messenger.showSnackBar(
          const SnackBar(
            content: Text('No 5e.tools data files found there. Pick the "data" folder of your 5e.tools copy.'),
          ),
        );
        return;
      }
    } else {
      final files = await openFiles(
        acceptedTypeGroups: const [
          XTypeGroup(label: '5e.tools JSON', extensions: ['json']),
        ],
      );
      if (files.isEmpty) return;
      paths = files.map((f) => f.path).toList();
      setState(() => _busy = true);
    }
    try {
      setState(() => _status = 'Reading 5e.tools data…');
      final pending = await state.readFiveTools(paths);
      // The downloaded copy is no longer needed once it has been read.
      if (downloaded != null && await downloaded.exists()) await downloaded.delete(recursive: true);
      if (!mounted) return;
      setState(() => _busy = false);
      if (pending.pack.sourceCounts.isEmpty) {
        await _showWarnings('Nothing to import', pending.warnings);
        return;
      }
      final choice = await showDialog<(Set<String>, String)>(
        context: context,
        builder: (_) =>
            ChooseBooksDialog(pending: pending, includePartnered: pickedPartnered, includeHomebrew: pickedHomebrew),
      );
      if (choice == null) return;
      setState(() => _busy = true);
      final packs = await state.commitImport(pending, choice.$1, choice.$2);
      messenger.showSnackBar(
        SnackBar(
          content: Text('Imported ${packs.map((p) => '${p.entryCount} entries as "${p.info.name}"').join(' and ')}.'),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Import failed: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showWarnings(String title, List<String> warnings) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Text(warnings.isEmpty ? 'No entries were found.' : warnings.take(50).join('\n')),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ),
  );

  String _counts(SourcePack p) => [
    if (p.classes.where((c) => !c.subclassOnly).isNotEmpty) '${p.classes.where((c) => !c.subclassOnly).length} classes',
    if (p.classes.any((c) => c.subclasses.isNotEmpty))
      '${p.classes.fold(0, (n, c) => n + c.subclasses.length)} subclasses',
    if (p.species.isNotEmpty) '${p.species.length} species',
    if (p.backgrounds.isNotEmpty) '${p.backgrounds.length} backgrounds',
    if (p.feats.isNotEmpty) '${p.feats.length} feats',
    if (p.spells.any((s) => s.level >= 0)) '${p.spells.where((s) => s.level >= 0).length} spells',
    if (p.items.isNotEmpty) '${p.items.length} items',
  ].join(', ');

  String _tableQuery = '';

  /// Switches for whole content types; turning one off hides all its books.
  Widget _contentTypes(BuildContext context, AppState state) {
    int books(SourceKind k) => {
      for (final p in state.packs)
        for (final s in p.sourceCounts.keys)
          if (p.kindOf(s) == k) s,
    }.length;
    Widget tile(SourceKind k, String title, String help) {
      final n = books(k);
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: state.isKindEnabled(k),
        onChanged: n == 0 ? null : (v) => state.setKindEnabled(k, v),
        title: Text('$title ($n ${n == 1 ? 'book' : 'books'})'),
        subtitle: Text(n == 0 ? 'None imported.' : help),
      );
    }

    return Section(
      title: 'Content types',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          tile(SourceKind.partnered, 'Partnered content', 'Third-party books sold with Wizards of the Coast.'),
          tile(SourceKind.playtest, 'Unearthed Arcana', 'Playtest options and rules that are not final.'),
          tile(SourceKind.homebrew, 'Homebrew', 'Fan-made content from homebrew files.'),
          Text(
            'Switched-off content stays on this device but is left out of every list and of character sheets.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  /// Every sourcebook, with a switch to leave it out of the choices.
  Widget _sourcebooks(BuildContext context, AppState state) {
    final t = Theme.of(context).textTheme;
    final q = _tableQuery.toLowerCase();
    final rows =
        <(SourcePack, String, int)>[
          for (final p in state.packs)
            for (final e in p.sourceCounts.entries) (p, e.key, e.value),
        ]..sort(
          (a, b) =>
              sourceName(a.$2, a.$1.bookNames).toLowerCase().compareTo(sourceName(b.$2, b.$1.bookNames).toLowerCase()),
        );
    final visible = rows
        .where(
          (r) =>
              q.isEmpty || sourceName(r.$2, r.$1.bookNames).toLowerCase().contains(q) || r.$2.toLowerCase().contains(q),
        )
        .toList();
    final on = rows.where((r) => state.isSourceEnabled(r.$1, r.$2)).length;
    return Section(
      title: 'Sourcebooks · $on of ${rows.length} on',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search books',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _tableQuery = v),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 20,
              headingTextStyle: t.labelLarge,
              columns: const [
                DataColumn(label: Text('On')),
                DataColumn(label: Text('Book')),
                DataColumn(label: Text('Code')),
                DataColumn(label: Text('Type')),
                DataColumn(label: Text('Entries'), numeric: true),
                DataColumn(label: Text('Imported as')),
              ],
              rows: [
                for (final (pack, source, count) in visible)
                  () {
                    final kind = pack.kindOf(source);
                    final kindOn = state.isKindEnabled(kind);
                    final enabled = state.isSourceEnabled(pack, source);
                    final muted = enabled ? null : TextStyle(color: Theme.of(context).disabledColor);
                    return DataRow(
                      cells: [
                        DataCell(
                          Tooltip(
                            message: kindOn ? '' : 'Turn on ${sourceKindLabels[kind]} above to use this book',
                            child: Switch(
                              value: enabled,
                              onChanged: kindOn ? (v) => state.setSourceEnabled(source, v) : null,
                            ),
                          ),
                        ),
                        DataCell(Text(sourceName(source, pack.bookNames), style: muted)),
                        DataCell(Text(source, style: muted)),
                        DataCell(Text(sourceKindLabels[kind]!, style: muted)),
                        DataCell(Text('$count', style: muted)),
                        DataCell(Text(pack.info.builtIn ? 'Built in' : pack.info.name, style: muted)),
                      ],
                    );
                  }(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Game data')),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.all(8),
            children: [
              _contentTypes(context, state),
              _sourcebooks(context, state),
              Section(
                title: 'Import',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Add books you own from your own copy of the 5e.tools data. Pick the data folder, or '
                      'individual files such as class/class-fighter.json, races.json, backgrounds.json, feats.json, '
                      'spells/spells-xphb.json, spells/sources.json, items-base.json and items.json.\n\n'
                      'Imported data is stored only on this device. Character files you export name the options '
                      'a character uses but never include their text, so whoever opens the file needs the same books.',
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          icon: const Icon(Icons.folder_open),
                          label: const Text('Import a data folder…'),
                          onPressed: _busy ? null : () => _import(folder: true),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.description_outlined),
                          label: const Text('Import files…'),
                          onPressed: _busy ? null : () => _import(),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.folder_zip_outlined),
                          label: const Text('Import a zip file…'),
                          onPressed: _busy ? null : () => _import(zip: true),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.cloud_download_outlined),
                          label: const Text('Import from GitHub…'),
                          onPressed: _busy ? null : () => _import(github: true),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (state.imported.isEmpty)
                      const Padding(padding: EdgeInsets.only(top: 8), child: Text('Nothing imported yet.')),
                    for (final p in state.imported)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Row(
                          children: [
                            Flexible(child: Text(p.info.name)),
                            for (final (kind, label) in const [
                              (SourceKind.partnered, 'Partnered'),
                              (SourceKind.playtest, 'Playtest'),
                              (SourceKind.homebrew, 'Homebrew'),
                            ])
                              if (p.sourceCounts.keys.any((s) => p.kindOf(s) == kind)) ...[
                                const SizedBox(width: 8),
                                Chip(label: Text(label), visualDensity: VisualDensity.compact),
                              ],
                          ],
                        ),
                        subtitle: Text(
                          '${(p.sourceCounts.keys.toList()..sort()).map((s) => sourceName(s, p.bookNames)).join(', ')}\n${_counts(p)}',
                        ),
                        isThreeLine: true,
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: 'Remove',
                          onPressed: () async {
                            if (await confirm(
                              context,
                              'Remove "${p.info.name}"?',
                              'Characters that use it keep their choices, but their rules text will be missing until you import it again.',
                              action: 'Remove',
                            )) {
                              await state.removePack(p);
                            }
                          },
                        ),
                      ),
                  ],
                ),
              ),
              Section(
                title: 'Built in',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(state.srd.info.name, style: t.titleMedium),
                    Text(_counts(state.srd)),
                    const SizedBox(height: 8),
                    Text(state.srd.info.attribution, style: t.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          if (_busy)
            Positioned.fill(
              child: ColoredBox(
                color: const Color(0x55000000),
                child: Center(
                  child: Card(
                    child: Padding(padding: const EdgeInsets.all(24), child: Text(_status)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Lets the user pick which books from the import to keep, and name it.
/// Partnered (third-party) content and Unearthed Arcana playtest material
/// each sit behind their own switch, off by default, and are stored as
/// separate packs.
class ChooseBooksDialog extends StatefulWidget {
  final PendingImport pending;

  /// Start with partnered content switched on (e.g. when the user already
  /// picked partnered homebrew files).
  final bool includePartnered;

  /// Start with homebrew switched on (when the user picked homebrew files).
  final bool includeHomebrew;
  const ChooseBooksDialog({
    super.key,
    required this.pending,
    this.includePartnered = false,
    this.includeHomebrew = false,
  });

  @override
  State<ChooseBooksDialog> createState() => ChooseBooksDialogState();
}

class ChooseBooksDialogState extends State<ChooseBooksDialog> {
  late final Map<String, int> _counts = widget.pending.pack.sourceCounts;
  late final Map<String, String> _names = widget.pending.pack.bookNames;
  String _name(String s) => sourceName(s, _names);
  List<String> _of(SourceKind k) =>
      _counts.keys.where((s) => widget.pending.pack.kindOf(s) == k).toList()
        ..sort((a, b) => _name(a).toLowerCase().compareTo(_name(b).toLowerCase()));
  late final List<String> _books = _of(SourceKind.official);
  late final List<String> _partnered = _of(SourceKind.partnered);
  late final List<String> _playtest = _of(SourceKind.playtest);
  late final List<String> _homebrew = _of(SourceKind.homebrew);
  late final Set<String> _keep = {..._books, ..._partnered, ..._playtest, ..._homebrew};
  late bool _includePartnered = widget.includePartnered;
  bool _includeUa = false;
  late bool _includeHomebrew = widget.includeHomebrew;
  late final TextEditingController _nameCtrl = TextEditingController(text: _defaultName());

  String _defaultName() {
    final list = _books.where(_keep.contains).toList();
    if (list.isEmpty) return 'Imported books';
    if (list.length == 1) return _name(list.first);
    if (list.length <= 3) return list.join(', ');
    return '${list.take(3).join(', ')} and ${list.length - 3} more';
  }

  Widget _tile(String b) => CheckboxListTile(
    dense: true,
    value: _keep.contains(b),
    title: Text(_name(b)),
    subtitle: Text('$b · ${_counts[b]} entries'),
    onChanged: (v) => setState(() {
      v == true ? _keep.add(b) : _keep.remove(b);
      _nameCtrl.text = _defaultName();
    }),
  );

  Widget _switch(List<String> books, bool on, ValueChanged<bool> set, String title, String note) => SwitchListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    value: on,
    onChanged: (v) => setState(() => set(v)),
    title: Text('$title (${books.length})'),
    subtitle: Text(note),
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 2),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );

  Set<String> get _chosen => {
    ..._books.where(_keep.contains),
    if (_includePartnered) ..._partnered.where(_keep.contains),
    if (_includeUa) ..._playtest.where(_keep.contains),
    if (_includeHomebrew) ..._homebrew.where(_keep.contains),
  };

  void _setAll(bool on) => setState(() {
    on ? _keep.addAll(_books) : _keep.removeAll(_books);
    _nameCtrl.text = _defaultName();
  });

  @override
  Widget build(BuildContext context) {
    final warnings = widget.pending.warnings;
    return AlertDialog(
      title: const Text('Choose books to import'),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Found ${_counts.length} book(s) in ${widget.pending.fileCount} file(s). Keep only the ones you own.'),
            if (_partnered.isNotEmpty)
              _switch(
                _partnered,
                _includePartnered,
                (v) => _includePartnered = v,
                'Also import partnered content',
                'Third-party books published with Wizards of the Coast, such as Humblewood or Tal\'Dorei. '
                    'Stored as a separate "Partnered content" entry you can remove on its own.',
              ),
            if (_playtest.isNotEmpty)
              _switch(
                _playtest,
                _includeUa,
                (v) => _includeUa = v,
                'Also import Unearthed Arcana',
                'Playtest options and rules that are not final and may conflict with published books. '
                    'Stored as a separate "Unearthed Arcana (playtest)" entry you can remove on its own.',
              ),
            if (_homebrew.isNotEmpty)
              _switch(
                _homebrew,
                _includeHomebrew,
                (v) => _includeHomebrew = v,
                'Also import homebrew',
                'Fan-made content from homebrew files. Stored as a separate "Homebrew" entry you can remove '
                    'or switch off on its own.',
              ),
            const Divider(),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (_includePartnered && _partnered.isNotEmpty) ...[
                    _heading('Partnered content'),
                    for (final b in _partnered) _tile(b),
                  ],
                  if (_includeUa && _playtest.isNotEmpty) ...[
                    _heading('Unearthed Arcana'),
                    for (final b in _playtest) _tile(b),
                  ],
                  if (_includeHomebrew && _homebrew.isNotEmpty) ...[
                    _heading('Homebrew'),
                    for (final b in _homebrew) _tile(b),
                  ],
                  if (_books.isNotEmpty) ...[
                    Row(
                      children: [
                        Expanded(child: _heading('Books')),
                        TextButton(onPressed: () => _setAll(true), child: const Text('All')),
                        TextButton(onPressed: () => _setAll(false), child: const Text('None')),
                      ],
                    ),
                    for (final b in _books) _tile(b),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Name for these books', border: OutlineInputBorder()),
            ),
            if (warnings.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${warnings.length} note(s) while reading, e.g. ${warnings.first}',
                  style: Theme.of(context).textTheme.bodySmall,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _chosen.isEmpty
              ? null
              : () => Navigator.pop(context, (
                  _chosen,
                  _nameCtrl.text.trim().isEmpty ? _defaultName() : _nameCtrl.text.trim(),
                )),
          child: const Text('Import'),
        ),
      ],
    );
  }
}

/// Picks books from the 5e.tools homebrew repository's index, listed by
/// category like the 5e.tools book list. Partnered content (third-party books
/// sold with Wizards of the Coast) is listed only when its switch is on, and
/// books with nothing a character can use only on request.
class HomebrewPickerDialog extends StatefulWidget {
  final HomebrewIndex index;
  const HomebrewPickerDialog({super.key, required this.index});

  @override
  State<HomebrewPickerDialog> createState() => HomebrewPickerDialogState();
}

class HomebrewPickerDialogState extends State<HomebrewPickerDialog> {
  bool _partnered = false;
  bool _showUnusable = false;
  String _query = '';
  String? _category; // null = all
  final Set<String> _kinds = {};
  final Set<String> _chosen = {};

  static String _categoryOf(HomebrewFile f) => homebrewCategories.containsKey(f.category) ? f.category : 'other';
  static String _categoryLabel(String c) => homebrewCategories[c] ?? 'Other';

  List<HomebrewFile> get _visible {
    final q = _query.toLowerCase();
    return widget.index.files.where((f) {
      if (f.partnered && !_partnered) return false;
      if (!f.usable && !_showUnusable) return false;
      if (_category != null && _categoryOf(f) != _category) return false;
      if (_kinds.isNotEmpty && !f.kinds.any(_kinds.contains)) return false;
      if (q.isEmpty) return true;
      return f.title.toLowerCase().contains(q) ||
          f.author.toLowerCase().contains(q) ||
          f.sources.any((s) => s.toLowerCase().contains(q));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final list = _visible;
    final order = [...homebrewCategories.keys, 'other'];
    // Group by category, in the order of the 5e.tools homebrew folders.
    final groups = <String, List<HomebrewFile>>{};
    for (final f in list) {
      (groups[_categoryOf(f)] ??= []).add(f);
    }
    final rows = <Object>[
      for (final c in order)
        if (groups[c] != null) ...[c, ...groups[c]!],
    ];
    final partneredCount = widget.index.files.where((f) => f.partnered).length;
    final chosen = widget.index.files.where((f) => _chosen.contains(f.path)).toList();
    final categoriesPresent = order.where((c) => widget.index.files.any((f) => _categoryOf(f) == c)).toList();

    return AlertDialog(
      title: const Text('Choose homebrew books'),
      content: SizedBox(
        width: 720,
        height: 680,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _partnered,
              onChanged: (v) => setState(() {
                _partnered = v;
                if (!v) _chosen.removeWhere((p) => widget.index.files.any((f) => f.path == p && f.partnered));
              }),
              title: Text('Show partnered content ($partneredCount)'),
              subtitle: const Text(
                'Third-party books sold with Wizards of the Coast, like Tal\'Dorei Reborn or Grim Hollow. '
                'They are saved as a separate "Partnered content" entry.',
              ),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _showUnusable,
              onChanged: (v) => setState(() => _showUnusable = v),
              title: const Text('Also list books without character options'),
              subtitle: const Text('Books with only creatures, adventures or rules. They can\'t be imported here.'),
            ),
            TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search by title, author or source',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('All'),
                  selected: _category == null,
                  onSelected: (_) => setState(() => _category = null),
                ),
                for (final c in categoriesPresent)
                  ChoiceChip(
                    label: Text(_categoryLabel(c)),
                    selected: _category == c,
                    onSelected: (on) => setState(() => _category = on ? c : null),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Contains:', style: t.bodySmall),
                for (final e in homebrewKinds.entries)
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(e.value),
                    selected: _kinds.contains(e.key),
                    onSelected: (on) => setState(() => on ? _kinds.add(e.key) : _kinds.remove(e.key)),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text('${list.length} books · ${chosen.length} chosen', style: t.bodySmall),
            Expanded(
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) {
                  final row = rows[i];
                  if (row is String) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 4),
                      child: Text('${_categoryLabel(row)} (${groups[row]!.length})', style: t.titleSmall),
                    );
                  }
                  final f = row as HomebrewFile;
                  return CheckboxListTile(
                    dense: true,
                    value: _chosen.contains(f.path),
                    onChanged: !f.usable
                        ? null
                        : (v) => setState(() => v == true ? _chosen.add(f.path) : _chosen.remove(f.path)),
                    title: Text(f.title + (f.partnered ? '  · Partnered' : '')),
                    subtitle: Text(
                      [
                        if (f.author.isNotEmpty) f.author,
                        if (f.sources.isNotEmpty) f.sources.join(', '),
                        f.usable
                            ? 'Contains ${f.kinds.map((k) => homebrewKinds[k]).whereType<String>().join(', ')}'
                            : 'No character options',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: chosen.isEmpty ? null : () => Navigator.pop(context, chosen),
          child: Text(chosen.isEmpty ? 'Download' : 'Download ${chosen.length}'),
        ),
      ],
    );
  }
}
