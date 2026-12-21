import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../data/foundry_export.dart';
import '../models/character.dart';
import 'sheet_screen.dart';
import 'sources_screen.dart';
import 'widgets.dart';
import 'books_screen.dart';
import 'rules_lookup_screen.dart';
import 'wizard_screen.dart';
import '../update/app_updater.dart';
import '../update/update_ui.dart';

const characterTypes = XTypeGroup(label: 'Character sheet', extensions: [characterFileExtension, 'json']);

Future<void> exportCharacter(BuildContext context, Character c) async {
  final state = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final safe = c.name.trim().isEmpty ? 'character' : c.name.trim().replaceAll(RegExp(r'[^\w\- ]'), '');
  final loc = await getSaveLocation(
    suggestedName: '$safe.$characterFileExtension',
    acceptedTypeGroups: const [characterTypes],
  );
  if (loc == null) return;
  var path = loc.path;
  if (!path.contains('.')) path = '$path.$characterFileExtension';
  await File(path).writeAsString(state.exportCharacter(c));
  messenger.showSnackBar(SnackBar(content: Text('Saved ${c.name} to $path')));
}

/// Saves a Foundry VTT (dnd5e) actor file and explains how to load it.
Future<void> exportFoundry(BuildContext context, Character c) async {
  final state = AppScope.of(context);
  final safe = c.name.trim().isEmpty ? 'character' : c.name.trim().replaceAll(RegExp(r'[^\w\- ]'), '');
  final loc = await getSaveLocation(
    suggestedName: '$safe.foundry.json',
    acceptedTypeGroups: const [
      XTypeGroup(label: 'Foundry actor', extensions: ['json']),
    ],
  );
  if (loc == null) return;
  var path = loc.path;
  if (!path.toLowerCase().endsWith('.json')) path = '$path.json';
  await File(path).writeAsString(FoundryExporter(state.data, c).toJson());
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Saved for Foundry VTT'),
      content: SizedBox(
        width: 520,
        child: MarkdownText(
          'Saved to $path\n\n'
          '**To load it in Foundry (dnd5e system):**\n'
          '- In the Actors sidebar, create a new Character actor (any name).\n'
          '- Right-click it and choose **Import Data**, then pick this file.\n\n'
          'The actor gets your ability scores, Hit Points, skills, coins, class levels, species, background, '
          'feats, spells and equipment. Every item is tagged with its source, so **Plutonium** '
          'recognises it and can supply the full rules text from your external sources. '
          'Rules text from imported books is not written into the file.',
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
    ),
  );
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Future<void> _import(BuildContext context) async {
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final file = await openFile(acceptedTypeGroups: const [characterTypes]);
    if (file == null) return;
    try {
      final c = state.importCharacter(await file.readAsString());
      final missing = CharacterStats(c, state.data).missing;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            missing.isEmpty
                ? 'Imported ${c.name}'
                : 'Imported ${c.name}. ${missing.length} option(s) it uses are not in your game data: '
                      '${missing.map((r) => '${r.name} (${r.source})').join(', ')}',
          ),
          duration: Duration(seconds: missing.isEmpty ? 4 : 10),
        ),
      );
      nav.push(MaterialPageRoute<void>(builder: (_) => SheetScreen(characterId: c.id)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not import: $e')));
    }
  }

  void _open(BuildContext context, Character c, {int tab = 0}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SheetScreen(characterId: c.id, initialTab: tab),
      ),
    );
  }

  void _about(BuildContext context) {
    final srd = AppScope.of(context).srd.info;
    showAboutDialog(
      context: context,
      applicationName: 'FifthSheetTools',
      applicationVersion: currentBuild > 0 ? '0.1.0 (build $currentBuild)' : '0.1.0 (built by hand)',
      applicationLegalese: 'For D&D 5th edition (2024 rules).',
      children: [
        const SizedBox(height: 16),
        const Text(
          'Only import books you own. Import rules from external sources only for books you have bought, '
          'physically or digitally.',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Text(srd.attribution),
        const SizedBox(height: 12),
        const Text(
          'Data you import from external sources stays on this device. Exported character files '
          'only name the options a character uses, never their text.',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final chars = state.characters;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Characters'),
        actions: [
          IconButton(
            tooltip: 'Import a character file',
            icon: const Icon(Icons.file_open_outlined),
            onPressed: () => _import(context),
          ),
          IconButton(
            tooltip: 'Game data',
            icon: const Icon(Icons.menu_book_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SourcesScreen())),
          ),
          IconButton(
            tooltip: 'Books',
            icon: const Icon(Icons.auto_stories_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BooksScreen())),
          ),
          IconButton(
            tooltip: 'Rules lookup',
            icon: const Icon(Icons.manage_search),
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RulesLookupScreen())),
          ),
          IconButton(
            tooltip: 'Check for app updates',
            icon: const Icon(Icons.system_update_alt),
            onPressed: () => checkForAppUpdate(context),
          ),
          IconButton(tooltip: 'About', icon: const Icon(Icons.info_outline), onPressed: () => _about(context)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('New character'),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WizardScreen())),
      ),
      body: chars.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.shield_outlined, size: 64, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 16),
                    Text('No characters yet', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    const Text(
                      'Create one, or import a character file someone shared with you.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 96, top: 8),
              itemCount: chars.length,
              itemBuilder: (context, i) {
                final c = chars[i];
                final missing = CharacterStats(c, state.data).missing;
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 800),
                    child: Card(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: ListTile(
                        leading: CircleAvatar(child: Text(c.totalLevel == 0 ? '–' : '${c.totalLevel}')),
                        title: Text(c.name.isEmpty ? 'Unnamed' : c.name),
                        subtitle: Text(
                          [
                            if (c.summary.isNotEmpty) c.summary else 'Not built yet',
                            if (missing.isNotEmpty) '${missing.length} missing from your game data',
                          ].join('\n'),
                        ),
                        isThreeLine: missing.isNotEmpty,
                        onTap: () => _open(context, c),
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) async {
                            switch (v) {
                              case 'export':
                                await exportCharacter(context, c);
                              case 'foundry':
                                await exportFoundry(context, c);
                              case 'duplicate':
                                state.duplicate(c);
                              case 'delete':
                                if (await confirm(
                                  context,
                                  'Delete ${c.name}?',
                                  'This cannot be undone. Export it first if you want a copy.',
                                )) {
                                  await state.deleteCharacter(c);
                                }
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'export', child: Text('Export to file…')),
                            PopupMenuItem(value: 'foundry', child: Text('Export for Foundry VTT…')),
                            PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
                            PopupMenuItem(value: 'delete', child: Text('Delete')),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
