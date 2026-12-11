import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../data/compendium.dart';
import '../models/character.dart';
import '../models/rules.dart';
import 'describe.dart';
import 'sheet_screen.dart';
import 'widgets.dart';

// ---------------------------------------------------------------- Features

class FeaturesTab extends StatelessWidget {
  final Character c;
  final CharacterStats s;
  const FeaturesTab({super.key, required this.c, required this.s});

  @override
  Widget build(BuildContext context) {
    final features = s.features;
    if (features.isEmpty) {
      return const Center(child: Text('Choose a species, background and class on the Build tab.'));
    }
    final byOrigin = <String, List<SheetFeature>>{};
    for (final f in features) {
      (byOrigin[f.origin] ??= []).add(f);
    }
    return ListView(
      padding: const EdgeInsets.all(8),
      children: [
        for (final entry in byOrigin.entries)
          Section(
            title: entry.key,
            child: Column(
              children: [
                for (final f in entry.value)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(f.name),
                    subtitle: f.level == null ? null : Text('Level ${f.level}'),
                    childrenPadding: const EdgeInsets.only(bottom: 12),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [MarkdownText(f.text.isEmpty ? 'No description available.' : f.text)],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Inventory

class InventoryTab extends StatelessWidget {
  final Character c;
  final CharacterStats s;
  final Edit edit;
  const InventoryTab({super.key, required this.c, required this.s, required this.edit});

  Future<void> _addCustom(BuildContext context) async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Custom item'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Add')),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) edit(() => c.inventory.add(InventoryItem(name: name.trim())));
  }

  Future<void> _editNotes(BuildContext context, InventoryItem item) async {
    final ctrl = TextEditingController(text: item.notes);
    final notes = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(item.name),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 5,
          minLines: 2,
          decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    if (notes != null) edit(() => item.notes = notes);
  }

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context).data;
    var weight = 0.0;
    for (final i in c.inventory) {
      weight += (data.itemById(i.ref?.id)?.weight ?? 0) * i.quantity;
    }
    final money = Section(
      title: 'Coins',
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          for (final coin in const ['cp', 'sp', 'ep', 'gp', 'pp'])
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 28,
                  child: Text(coin.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                NumberStepper(
                  value: c.currency[coin] ?? 0,
                  min: 0,
                  max: 9999999,
                  onChanged: (v) => edit(() => c.currency[coin] = v),
                ),
              ],
            ),
        ],
      ),
    );
    final items = Section(
      title: 'Equipment',
      actions: [
        Text(
          '${weight % 1 == 0 ? weight.toInt() : weight.toStringAsFixed(1)} lb.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (c.inventory.isEmpty)
            const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Nothing carried yet.')),
          for (final item in c.inventory) _itemRow(context, data, item),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Add from the rules'),
                onPressed: () async {
                  final pick = await pickEntry<ItemDef>(
                    context,
                    data: data,
                    title: 'Item',
                    entries: data.items,
                    subtitle: itemLine,
                    details: describeItem,
                  );
                  if (pick != null) edit(() => c.inventory.add(InventoryItem(name: pick.name, ref: pick.ref)));
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Add a custom item'),
                onPressed: () => _addCustom(context),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Tick armor, shields and weapons to equip them. Equipped armor sets your AC.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
    return ListView(padding: const EdgeInsets.all(8), children: [money, items]);
  }

  Widget _itemRow(BuildContext context, Compendium data, InventoryItem item) {
    final def = data.itemById(item.ref?.id);
    final sub = [if (def != null) itemLine(def), if (item.notes.isNotEmpty) item.notes].join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Checkbox(value: item.equipped, onChanged: (v) => edit(() => item.equipped = v == true)),
      title: Text(item.name),
      subtitle: sub.isEmpty ? null : Text(sub),
      onTap: () => def != null
          ? showDetails(context, def.name, '${itemLine(def)} · ${def.source}', describeItem(def))
          : _editNotes(context, item),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NumberStepper(value: item.quantity, min: 1, max: 9999, onChanged: (v) => edit(() => item.quantity = v)),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'notes') _editNotes(context, item);
              if (v == 'remove') edit(() => c.inventory.remove(item));
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'notes', child: Text('Edit notes')),
              PopupMenuItem(value: 'remove', child: Text('Remove')),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- Spells

class SpellsTab extends StatelessWidget {
  final Character c;
  final CharacterStats s;
  final Edit edit;
  const SpellsTab({super.key, required this.c, required this.s, required this.edit});

  Widget _pips(BuildContext context, int total, int used, ValueChanged<int> set) {
    final color = Theme.of(context).colorScheme.primary;
    return Wrap(
      children: [
        for (var i = 0; i < total; i++)
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: i < used ? 'Expended' : 'Available',
            icon: Icon(i < used ? Icons.radio_button_unchecked : Icons.circle, color: color),
            onPressed: () => set(i < used ? i : i + 1),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context).data;
    final slots = s.slots;
    final (pactCount, pactLevel) = s.pact;
    final classNames = c.classes.map((e) => e.ref.name.toLowerCase()).toSet();
    final t = Theme.of(context).textTheme;

    final casting = Section(
      title: 'Spellcasting',
      child: s.spellAbility == null
          ? const Text(
              'Your class has no Spellcasting feature. You can still add spells from feats or species traits below.',
            )
          : Wrap(
              spacing: 24,
              runSpacing: 8,
              children: [
                Text('Ability: ${abilityNames[s.spellAbility]}', style: t.titleMedium),
                Text('Save DC: ${s.spellSaveDc}', style: t.titleMedium),
                Text('Attack: ${signed(s.spellAttack!)}', style: t.titleMedium),
              ],
            ),
    );

    final slotRows = <Widget>[
      for (var lvl = 1; lvl <= 9; lvl++)
        if (slots[lvl - 1] > 0)
          Row(
            children: [
              SizedBox(width: 90, child: Text(spellLevelNames[lvl])),
              _pips(context, slots[lvl - 1], c.slotsUsed[lvl - 1], (v) => edit(() => c.slotsUsed[lvl - 1] = v)),
            ],
          ),
      if (pactCount > 0)
        Row(
          children: [
            SizedBox(width: 90, child: Text('Pact (${spellLevelNames[pactLevel]})')),
            _pips(context, pactCount, c.slotsUsed[9], (v) => edit(() => c.slotsUsed[9] = v)),
          ],
        ),
    ];

    final byLevel = <int, List<KnownSpell>>{};
    for (final k in c.spells) {
      (byLevel[k.level] ??= []).add(k);
    }
    final levels = byLevel.keys.toList()..sort();

    final known = Section(
      title: 'Spells',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (c.spells.isEmpty) const Text('No spells yet.'),
          for (final lvl in levels) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(spellLevelNames[lvl.clamp(0, 9)], style: t.titleSmall),
            ),
            for (final k in byLevel[lvl]!..sort((a, b) => a.ref.name.compareTo(b.ref.name)))
              Builder(
                builder: (context) {
                  final def = data.spellById(k.ref.id);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: lvl == 0
                        ? const Icon(Icons.auto_awesome_outlined)
                        : Checkbox(value: k.prepared, onChanged: (v) => edit(() => k.prepared = v == true)),
                    title: Text(k.ref.name),
                    subtitle: Text(
                      def == null
                          ? '${k.ref.source} · not in your game data'
                          : '${def.castingTime} · ${def.range} · ${def.duration}',
                    ),
                    onTap: def == null
                        ? null
                        : () => showDetails(context, def.name, '${spellLine(def)} · ${def.source}', describeSpell(def)),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Remove spell',
                      onPressed: () => edit(() => c.spells.remove(k)),
                    ),
                  );
                },
              ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Add a spell'),
              onPressed: () async {
                final have = c.spells.map((e) => e.ref.id).toSet();
                final pick = await pickEntry<SpellDef>(
                  context,
                  data: data,
                  title: 'Spell',
                  entries: data.spells.where((e) => !have.contains(e.id)).toList()
                    ..sort((a, b) => a.level != b.level ? a.level.compareTo(b.level) : a.name.compareTo(b.name)),
                  subtitle: spellLine,
                  details: describeSpell,
                  filters: [
                    if (classNames.isNotEmpty)
                      ('Your classes\' spell lists', (e) => e.classes.any((n) => classNames.contains(n.toLowerCase()))),
                  ],
                );
                if (pick != null) edit(() => c.spells.add(KnownSpell(ref: pick.ref, level: pick.level)));
              },
            ),
          ),
          Text('Tick a spell to mark it prepared.', style: t.bodySmall),
        ],
      ),
    );

    return ResponsiveColumns(
      groups: [
        [
          casting,
          if (slotRows.isNotEmpty)
            Section(
              title: 'Spell slots',
              child: Column(children: slotRows),
            ),
        ],
        [known],
      ],
    );
  }
}

// ---------------------------------------------------------------- Notes

class NotesTab extends StatelessWidget {
  final Character c;
  final Edit edit;
  const NotesTab({super.key, required this.c, required this.edit});

  @override
  Widget build(BuildContext context) {
    Widget field(String label, String value, void Function(String) set) => Padding(
      padding: const EdgeInsets.all(8),
      child: SyncedTextField(
        label: label,
        value: value,
        maxLines: null,
        minLines: 4,
        onChanged: (v) => edit(() => set(v)),
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(8),
      children: [
        field('Appearance', c.appearance, (v) => c.appearance = v),
        field('Personality', c.personality, (v) => c.personality = v),
        field('Backstory', c.backstory, (v) => c.backstory = v),
        field('Notes', c.notes, (v) => c.notes = v),
      ],
    );
  }
}
