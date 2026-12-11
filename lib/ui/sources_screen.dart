import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../data/compendium.dart';
import 'widgets.dart';

/// Lists the bundled SRD and any 5e.tools data imported on this device.
class SourcesScreen extends StatefulWidget {
  const SourcesScreen({super.key});

  @override
  State<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends State<SourcesScreen> {
  bool _busy = false;

  Future<void> _import({required bool folder}) async {
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    List<String> paths;
    if (folder) {
      final dir = await getDirectoryPath(confirmButtonText: 'Import');
      if (dir == null) return;
      setState(() => _busy = true);
      paths = await AppState.findDataFiles(dir);
      if (paths.isEmpty) {
        setState(() => _busy = false);
        messenger.showSnackBar(const SnackBar(
          content: Text('No 5e.tools data files found there. Pick the "data" folder of your 5e.tools copy.'),
        ));
        return;
      }
    } else {
      final files = await openFiles(acceptedTypeGroups: const [
        XTypeGroup(label: '5e.tools JSON', extensions: ['json']),
      ]);
      if (files.isEmpty) return;
      paths = files.map((f) => f.path).toList();
      setState(() => _busy = true);
    }
    try {
      final pending = await state.readFiveTools(paths);
      if (!mounted) return;
      setState(() => _busy = false);
      if (pending.pack.sourceCounts.isEmpty) {
        await _showWarnings('Nothing to import', pending.warnings);
        return;
      }
      final choice = await showDialog<(Set<String>, String)>(
        context: context,
        builder: (_) => _ChooseBooks(pending: pending),
      );
      if (choice == null) return;
      setState(() => _busy = true);
      final pack = await state.commitImport(pending, choice.$1, choice.$2);
      messenger.showSnackBar(SnackBar(content: Text('Imported ${pack.entryCount} entries as "${pack.info.name}".')));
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
            child: SingleChildScrollView(child: Text(warnings.isEmpty ? 'No entries were found.' : warnings.take(50).join('\n'))),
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

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Game data')),
      body: Stack(children: [
        ListView(padding: const EdgeInsets.all(8), children: [
          Section(
            title: 'Built in',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(state.srd.info.name, style: t.titleMedium),
              Text(_counts(state.srd)),
              const SizedBox(height: 8),
              Text(state.srd.info.attribution, style: t.bodySmall),
            ]),
          ),
          Section(
            title: 'Imported on this device',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text(
                'Add books you own from your own copy of the 5e.tools data. Pick the data folder, or '
                'individual files such as class/class-fighter.json, races.json, backgrounds.json, feats.json, '
                'spells/spells-xphb.json, spells/sources.json, items-base.json and items.json.\n\n'
                'Imported data is stored only on this device. Character files you export name the options '
                'a character uses but never include their text, so whoever opens the file needs the same books.',
              ),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.icon(
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Import a data folder…'),
                  onPressed: _busy ? null : () => _import(folder: true),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('Import files…'),
                  onPressed: _busy ? null : () => _import(folder: false),
                ),
              ]),
              const SizedBox(height: 8),
              if (state.imported.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Nothing imported yet.')),
              for (final p in state.imported)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(p.info.name),
                  subtitle: Text('${p.bookSources.join(', ')}\n${_counts(p)}'),
                  isThreeLine: true,
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Remove',
                    onPressed: () async {
                      if (await confirm(context, 'Remove "${p.info.name}"?',
                          'Characters that use it keep their choices, but their rules text will be missing until you import it again.',
                          action: 'Remove')) {
                        await state.removePack(p);
                      }
                    },
                  ),
                ),
            ]),
          ),
        ]),
        if (_busy)
          const Positioned.fill(
            child: ColoredBox(
              color: Color(0x55000000),
              child: Center(child: Card(child: Padding(padding: EdgeInsets.all(24), child: Text('Reading 5e.tools data…')))),
            ),
          ),
      ]),
    );
  }
}

/// Lets the user pick which books from the import to keep, and name it.
class _ChooseBooks extends StatefulWidget {
  final PendingImport pending;
  const _ChooseBooks({required this.pending});

  @override
  State<_ChooseBooks> createState() => _ChooseBooksState();
}

class _ChooseBooksState extends State<_ChooseBooks> {
  late final Map<String, int> _counts = widget.pending.pack.sourceCounts;
  late final List<String> _books = _counts.keys.toList()..sort();
  late final Set<String> _keep = {..._books};
  late final TextEditingController _name = TextEditingController(text: _defaultName());

  String _defaultName() {
    final list = _keep.toList()..sort();
    return list.length <= 4 ? list.join(', ') : '${list.take(4).join(', ')} and ${list.length - 4} more';
  }

  @override
  Widget build(BuildContext context) {
    final warnings = widget.pending.warnings;
    return AlertDialog(
      title: const Text('Choose books to import'),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Found ${_books.length} book(s) in ${widget.pending.fileCount} file(s). Keep only the ones you own.'),
          Row(children: [
            TextButton(onPressed: () => setState(() => _keep.addAll(_books)), child: const Text('All')),
            TextButton(onPressed: () => setState(_keep.clear), child: const Text('None')),
          ]),
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              for (final b in _books)
                CheckboxListTile(
                  dense: true,
                  value: _keep.contains(b),
                  title: Text(b),
                  subtitle: Text('${_counts[b]} entries'),
                  onChanged: (v) => setState(() {
                    v == true ? _keep.add(b) : _keep.remove(b);
                    _name.text = _defaultName();
                  }),
                ),
            ]),
          ),
          const SizedBox(height: 8),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name for this import', border: OutlineInputBorder())),
          if (warnings.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('${warnings.length} note(s) while reading, e.g. ${warnings.first}',
                  style: Theme.of(context).textTheme.bodySmall, maxLines: 3, overflow: TextOverflow.ellipsis),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _keep.isEmpty
              ? null
              : () => Navigator.pop(context, (_keep, _name.text.trim().isEmpty ? _defaultName() : _name.text.trim())),
          child: const Text('Import'),
        ),
      ],
    );
  }
}
