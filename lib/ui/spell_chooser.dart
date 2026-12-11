import 'package:material_ui/material_ui.dart';

import '../data/compendium.dart';
import '../models/character.dart';
import 'describe.dart';
import 'widgets.dart';

/// Spells picked in a wizard step, by spell id.
class SpellPicks {
  final Set<String> cantrips = {};

  /// New prepared or known spells, or for a Wizard the spells added to the
  /// spellbook.
  final Set<String> spells = {};

  /// Wizard only: spellbook spells (old or new) to prepare.
  final Set<String> prepare = {};

  void clear() {
    cantrips.clear();
    spells.clear();
    prepare.clear();
  }

  bool get isEmpty => cantrips.isEmpty && spells.isEmpty && prepare.isEmpty;

  /// Writes the picks onto a character for [caster].
  void applyTo(Character d, Compendium data, Caster caster) {
    final book = caster.def.style == 'spellbook';
    for (final id in [...cantrips, ...spells]) {
      final s = data.spellById(id);
      if (s == null) continue;
      d.spells.add(
        KnownSpell(
          ref: s.ref,
          level: s.level,
          casterId: caster.id,
          prepared: !book || s.level == 0 || prepare.contains(id),
        ),
      );
    }
    if (book) {
      for (final k in d.spells) {
        if (prepare.contains(k.ref.id)) k.prepared = true;
      }
    }
  }
}

/// Checkbox lists for choosing a caster's new cantrips and spells, used by the
/// creation and level-up wizards.
class SpellChooser extends StatelessWidget {
  final Compendium data;
  final Caster caster;
  final SpellPicks picks;
  final int newCantrips;
  final int newSpells;

  /// Wizard only: how many more spells to prepare.
  final int newPrepared;

  /// Spells the character already has for this caster.
  final List<KnownSpell> existing;
  final VoidCallback onChanged;

  const SpellChooser({
    super.key,
    required this.data,
    required this.caster,
    required this.picks,
    required this.newCantrips,
    required this.newSpells,
    this.newPrepared = 0,
    this.existing = const [],
    required this.onChanged,
  });

  Widget _group(BuildContext context, String title, String help, List<SpellDef> spells, Set<String> chosen, int max) =>
      Section(
        title: '$title · ${chosen.length} of $max',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(help, style: Theme.of(context).textTheme.bodySmall),
            if (spells.isEmpty) const Text('No matching spells in your game data.'),
            for (final s in spells)
              CheckboxListTile(
                dense: true,
                value: chosen.contains(s.id),
                onChanged: !chosen.contains(s.id) && chosen.length >= max
                    ? null
                    : (v) {
                        v == true ? chosen.add(s.id) : chosen.remove(s.id);
                        if (v != true) picks.prepare.remove(s.id);
                        onChanged();
                      },
                title: Text(s.name),
                subtitle: Text('${spellLine(s)} · ${s.source}'),
                secondary: IconButton(
                  icon: const Icon(Icons.info_outline),
                  tooltip: 'Details',
                  onPressed: () => showDetails(context, s.name, spellLine(s), describeSpell(s)),
                ),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final list = caster.spellList.toLowerCase();
    final known = {for (final k in existing) k.ref.id};
    final pool = data.spells
        .where((s) => !data.isSuperseded(s) && !known.contains(s.id) && s.classes.any((n) => n.toLowerCase() == list))
        .toList();
    final cantrips = pool.where((s) => s.level == 0).toList();
    final leveled = pool.where((s) => s.level > 0 && s.level <= caster.maxSpellLevel).toList()
      ..sort((a, b) => a.level != b.level ? a.level.compareTo(b.level) : a.name.compareTo(b.name));
    final book = caster.def.style == 'spellbook';

    // Spellbook spells that can be prepared: unprepared old ones plus new picks.
    final preparable = [
      for (final k in existing)
        if (k.level > 0 && !k.prepared) data.spellById(k.ref.id),
      for (final id in picks.spells) data.spellById(id),
    ].whereType<SpellDef>().toList()..sort((a, b) => a.name.compareTo(b.name));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(caster.changeRule, style: Theme.of(context).textTheme.bodyMedium),
        ),
        if (newCantrips > 0)
          _group(
            context,
            '${caster.name} cantrips',
            'Cantrips can be cast at will, without a spell slot.',
            cantrips,
            picks.cantrips,
            newCantrips,
          ),
        if (newSpells > 0)
          _group(
            context,
            book
                ? 'Add to your spellbook'
                : caster.def.style == 'known'
                ? 'Spells you know'
                : 'Prepared spells',
            book
                ? 'Spells up to level ${caster.maxSpellLevel} from the ${caster.spellList} list.'
                : 'Spells up to level ${caster.maxSpellLevel} from the ${caster.spellList} list. You cast them with spell slots.',
            leveled,
            picks.spells,
            newSpells,
          ),
        if (book && newPrepared > 0)
          _group(
            context,
            'Prepare from your spellbook',
            'These are the spellbook spells you can cast today.',
            preparable,
            picks.prepare,
            newPrepared,
          ),
      ],
    );
  }
}
