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
            onPressed: () => edit(() => set(i < used ? i : i + 1)),
          ),
      ],
    );
  }

  /// Adds a spell, optionally from one caster's list and up to a level.
  Future<void> _add(BuildContext context, {Caster? caster, required bool cantrip}) async {
    final data = AppScope.of(context).data;
    final have = {
      for (final k in c.spells)
        if (s.casterOf(k) == caster?.id) k.ref.id,
    };
    final list = caster?.spellList.toLowerCase();
    final maxLevel = caster?.maxSpellLevel ?? 9;
    final pick = await pickEntry<SpellDef>(
      context,
      data: data,
      title: caster == null
          ? 'Add a spell'
          : cantrip
          ? '${caster.name} cantrip'
          : '${caster.name} spell',
      entries:
          data.spells
              .where((e) => !have.contains(e.id) && (cantrip ? e.level == 0 : (caster == null || e.level > 0)))
              .toList()
            ..sort((a, b) => a.level != b.level ? a.level.compareTo(b.level) : a.name.compareTo(b.name)),
      subtitle: spellLine,
      details: describeSpell,
      filters: [
        if (list != null) ('${caster!.spellList} spells', (e) => e.classes.any((n) => n.toLowerCase() == list)),
        if (caster != null && !cantrip) ('Up to level $maxLevel', (e) => e.level <= maxLevel),
      ],
    );
    if (pick == null) return;
    edit(
      () => c.spells.add(
        KnownSpell(
          ref: pick.ref,
          level: pick.level,
          casterId: caster?.id,
          // Spellbook spells start unprepared; everyone else's are ready.
          prepared: caster?.def.style != 'spellbook',
        ),
      ),
    );
  }

  Widget _spellRow(BuildContext context, KnownSpell k, Caster? caster, {bool canPrepareMore = true}) {
    final data = AppScope.of(context).data;
    final def = data.spellById(k.ref.id);
    final book = caster?.def.style == 'spellbook' && k.level > 0;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: book && !k.alwaysPrepared
          ? Checkbox(
              value: k.prepared,
              onChanged: !k.prepared && !canPrepareMore ? null : (v) => edit(() => k.prepared = v == true),
            )
          : Icon(k.level == 0 ? Icons.auto_awesome_outlined : Icons.bookmark_outline),
      title: Text(k.ref.name + (k.alwaysPrepared ? '  (always prepared)' : '')),
      subtitle: Text(
        def == null ? '${k.ref.source} · not in your game data' : '${def.castingTime} · ${def.range} · ${def.duration}',
      ),
      onTap: def == null
          ? null
          : () => showDetails(context, def.name, '${spellLine(def)} · ${def.source}', describeSpell(def)),
      trailing: PopupMenuButton<String>(
        onSelected: (v) => edit(() {
          if (v == 'always') {
            k.alwaysPrepared = !k.alwaysPrepared;
            if (k.alwaysPrepared) k.prepared = true;
          }
          if (v == 'remove') c.spells.remove(k);
          if (v.startsWith('move:')) k.casterId = v.substring(5) == '-' ? '' : v.substring(5);
        }),
        itemBuilder: (_) => [
          if (k.level > 0)
            PopupMenuItem(
              value: 'always',
              child: Text(k.alwaysPrepared ? 'Count it as a normal spell' : 'Always prepared (doesn\'t count)'),
            ),
          for (final other in s.casters)
            if (other.id != caster?.id) PopupMenuItem(value: 'move:${other.id}', child: Text('Move to ${other.name}')),
          if (caster != null) const PopupMenuItem(value: 'move:-', child: Text('Move to other spells')),
          PopupMenuItem(value: 'remove', child: Text(book ? 'Remove from spellbook' : 'Remove')),
        ],
      ),
    );
  }

  List<Widget> _byLevel(BuildContext context, List<KnownSpell> spells, Caster? caster, {bool canPrepareMore = true}) {
    final t = Theme.of(context).textTheme;
    final levels = {for (final k in spells) k.level}.toList()..sort();
    return [
      for (final lvl in levels) ...[
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(spellLevelNames[lvl.clamp(0, 9)], style: t.titleSmall),
        ),
        for (final k in spells.where((k) => k.level == lvl).toList()..sort((a, b) => a.ref.name.compareTo(b.ref.name)))
          _spellRow(context, k, caster, canPrepareMore: canPrepareMore),
      ],
    ];
  }

  Widget _casterSection(BuildContext context, Caster k) {
    final t = Theme.of(context).textTheme;
    final spells = k.spells(s.casterOf);
    final cantrips = spells.where((x) => x.level == 0).toList();
    final leveled = spells.where((x) => x.level > 0).toList();
    final counted = leveled.where((x) => !x.alwaysPrepared).toList();
    final book = k.def.style == 'spellbook';
    final preparedCount = book ? counted.where((x) => x.prepared).length : counted.length;
    final max = k.preparedMax;
    final canPrepareMore = max == null || preparedCount < max;
    final word = k.def.style == 'known' ? 'Known' : 'Prepared';

    Widget chip(String label, int have, int? limit) => Chip(
      label: Text(limit == null ? '$label $have' : '$label $have / $limit'),
      backgroundColor: limit != null && have > limit ? Theme.of(context).colorScheme.errorContainer : null,
    );

    return Section(
      title: '${k.name} spells · level ${k.level}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              Text(
                '${abilityNames[k.ability] ?? k.ability} · Save DC ${k.saveDc} · Attack ${signed(k.attack)}',
                style: t.titleSmall,
              ),
              Text(
                k.def.type == 'pact'
                    ? 'Pact Magic, slot level ${k.maxSpellLevel}'
                    : 'Spells up to level ${k.maxSpellLevel}',
                style: t.bodyMedium,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (k.cantripMax > 0 || cantrips.isNotEmpty) chip('Cantrips', cantrips.length, k.cantripMax),
              if (book) chip('Spellbook', counted.length, k.spellbookSize),
              chip(word, preparedCount, max),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(k.changeRule, style: t.bodySmall),
          ),
          ..._byLevel(context, cantrips, k),
          ..._byLevel(context, leveled, k, canPrepareMore: canPrepareMore),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (k.cantripMax > 0)
                OutlinedButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Add a cantrip'),
                  onPressed: () => _add(context, caster: k, cantrip: true),
                ),
              if (k.maxSpellLevel > 0)
                OutlinedButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(switch (k.def.style) {
                    'spellbook' => 'Add to spellbook',
                    'known' => 'Learn a spell',
                    _ => 'Prepare a spell',
                  }),
                  onPressed: () => _add(context, caster: k, cantrip: false),
                ),
            ],
          ),
          if (book)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Tick the spellbook spells you have prepared today.', style: t.bodySmall),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final slots = s.slots;
    final (pactCount, pactLevel) = s.pact;
    final casters = s.casters;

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

    final other = [
      for (final k in c.spells)
        if (s.casterOf(k) == null) k,
    ];
    final otherSection = Section(
      title: casters.isEmpty ? 'Spells' : 'Other spells',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            casters.isEmpty
                ? 'Your class has no Spellcasting feature. Add spells you get from feats, your species or items here.'
                : 'Spells from feats, your species or items. They don\'t count against your class limits.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ..._byLevel(context, other, null),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Add a spell'),
              onPressed: () => _add(context, cantrip: false),
            ),
          ),
        ],
      ),
    );

    return ResponsiveColumns(
      groups: [
        [
          if (slotRows.isNotEmpty)
            Section(
              title: 'Spell slots',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...slotRows,
                  if (pactCount > 0 && slots.any((x) => x > 0))
                    Text(
                      'Pact Magic slots come back on a Short Rest and can cast any of your spells.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          if (casters.isEmpty || other.isNotEmpty) otherSection,
        ],
        [for (final k in casters) _casterSection(context, k), if (casters.isNotEmpty && other.isEmpty) otherSection],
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
