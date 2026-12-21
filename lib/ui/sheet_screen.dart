import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models/character.dart';
import '../models/rules.dart';
import 'build_tab.dart';
import 'home_screen.dart' show exportCharacter, exportFoundry;
import 'level_up_screen.dart';
import 'rest_dialogs.dart';
import 'rules_lookup_screen.dart';
import 'sheet_tabs.dart';
import 'widgets.dart';

typedef Edit = void Function(VoidCallback change);

/// Lays out groups of sections side by side when there is room, or as one
/// scrolling column on narrow screens.
class ResponsiveColumns extends StatelessWidget {
  final List<List<Widget>> groups;
  final Widget? header;
  const ResponsiveColumns({super.key, required this.groups, this.header});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final cols = (box.maxWidth / 400).floor().clamp(1, groups.length);
        if (cols == 1) {
          return ListView(padding: const EdgeInsets.all(8), children: [?header, for (final g in groups) ...g]);
        }
        // Spread the groups over the available columns, keeping their order.
        final columns = List.generate(cols, (_) => <Widget>[]);
        for (var i = 0; i < groups.length; i++) {
          columns[(i * cols) ~/ groups.length].addAll(groups[i]);
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.all(8),
          child: Column(
            children: [
              ?header,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [for (final c in columns) Expanded(child: Column(children: c))],
              ),
            ],
          ),
        );
      },
    );
  }
}

class SheetScreen extends StatefulWidget {
  final String characterId;
  final int initialTab;

  const SheetScreen({super.key, required this.characterId, this.initialTab = 0});

  @override
  State<SheetScreen> createState() => _SheetScreenState();
}

class _SheetScreenState extends State<SheetScreen> {
  static const _tabs = ['Sheet', 'Build', 'Features', 'Inventory', 'Spells', 'Notes'];

  /// Level up and rests sit in the toolbar: labelled on wide screens,
  /// icons with tooltips on narrow ones.
  List<Widget> _actions(BuildContext context, Character c, CharacterStats s) {
    final wide = MediaQuery.sizeOf(context).width > 760;
    final items = [
      (
        Icons.upgrade,
        c.classes.isEmpty ? 'Level up' : 'Level up to ${c.totalLevel + 1}',
        c.totalLevel >= 20 || c.classes.isEmpty
            ? null
            : () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LevelUpScreen(characterId: c.id))),
      ),
      (Icons.free_breakfast_outlined, 'Short rest', () => shortRest(context, c, s)),
      (Icons.bedtime_outlined, 'Long rest', () => longRest(context, c, s)),
    ];
    return [
      for (final (icon, label, onTap) in items)
        if (wide)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: icon == Icons.upgrade
                ? FilledButton.tonalIcon(onPressed: onTap, icon: Icon(icon), label: Text(label))
                : OutlinedButton.icon(onPressed: onTap, icon: Icon(icon), label: Text(label)),
          )
        else
          IconButton(tooltip: label, icon: Icon(icon), onPressed: onTap),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = state.character(widget.characterId);
    if (c == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This character no longer exists.')),
      );
    }
    final s = CharacterStats(c, state.data);
    void edit(VoidCallback change) {
      change();
      state.save(c);
    }

    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(c.name.isEmpty ? 'Unnamed' : c.name),
        if (c.summary.isNotEmpty)
          Text(c.summary, style: Theme.of(context).textTheme.bodySmall, overflow: TextOverflow.ellipsis),
      ],
    );
    final menu = PopupMenuButton<String>(
      onSelected: (v) {
        if (v == 'export') exportCharacter(context, c);
        if (v == 'foundry') exportFoundry(context, c);
        if (v == 'rules') {
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RulesLookupScreen()));
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'rules', child: Text('Rules lookup')),
        PopupMenuItem(value: 'export', child: Text('Export to file…')),
        PopupMenuItem(value: 'foundry', child: Text('Export for Foundry VTT…')),
      ],
    );

    return DefaultTabController(
      length: _tabs.length,
      initialIndex: widget.initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: title,
          actions: [..._actions(context, c, s), menu],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [for (final t in _tabs) Tab(text: t)],
          ),
        ),
        body: TabBarView(
          children: [
            OverviewTab(c: c, s: s, edit: edit),
            BuildTab(c: c, s: s, edit: edit),
            FeaturesTab(c: c, s: s),
            InventoryTab(c: c, s: s, edit: edit),
            SpellsTab(c: c, s: s, edit: edit),
            NotesTab(c: c, edit: edit),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Overview

class _StatBox extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onTap;
  final bool highlight;
  const _StatBox(this.label, this.value, {this.onTap, this.highlight = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: highlight ? scheme.primaryContainer : null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 104,
          constraints: const BoxConstraints(minHeight: 84),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(value, style: Theme.of(context).textTheme.headlineSmall),
              Text(label, style: Theme.of(context).textTheme.labelSmall, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

class OverviewTab extends StatelessWidget {
  final Character c;
  final CharacterStats s;
  final Edit edit;
  const OverviewTab({super.key, required this.c, required this.s, required this.edit});

  Widget _abilities(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Section(
      title: 'Abilities & saves',
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          for (final a in abilities)
            Container(
              width: 112,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).dividerColor),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Text(abilityNames[a]!.toUpperCase(), style: t.labelSmall),
                  Text(signed(c.mod(a)), style: t.headlineMedium),
                  Text('${c.score(a)}', style: t.bodyMedium),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        s.saveProficiencies.contains(a) ? Icons.circle : Icons.circle_outlined,
                        size: 12,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          'Save ${signed(s.save(a))}',
                          style: t.bodySmall,
                          overflow: TextOverflow.fade,
                          softWrap: false,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _skills(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Section(
      title: 'Skills',
      child: Column(
        children: [
          for (final sk in skills.keys)
            InkWell(
              onTap: () => edit(() {
                // none -> proficient -> expertise -> none
                if (c.expertise.contains(sk)) {
                  c.expertise.remove(sk);
                  c.skillProficiencies.remove(sk);
                } else if (c.skillProficiencies.contains(sk)) {
                  c.expertise.add(sk);
                } else {
                  c.skillProficiencies.add(sk);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Icon(
                      c.expertise.contains(sk)
                          ? Icons.stars
                          : c.skillProficiencies.contains(sk)
                          ? Icons.circle
                          : Icons.circle_outlined,
                      size: 16,
                      color: primary,
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 36,
                      child: Text(signed(s.skill(sk)), style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    Expanded(child: Text(titleCase(sk))),
                    Text(skills[sk]!.toUpperCase(), style: Theme.of(context).textTheme.labelSmall),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            'Tap a skill to cycle: not proficient, proficient, expertise.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _hp(BuildContext context) {
    final max = s.maxHp;
    final t = Theme.of(context).textTheme;
    Future<void> change(String title, void Function(int n) apply) async {
      final n = await askNumber(context, null, title: title);
      if (n != null && n > 0) edit(() => apply(n));
    }

    final dice = s.hitDice.entries.map((e) => '${e.value}d${e.key}').join(' + ');
    return Section(
      title: 'Hit points',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('${c.currentHp}', style: t.displaySmall),
              Text(' / $max', style: t.titleLarge),
              if (c.tempHp > 0) Text('  +${c.tempHp} temp', style: t.titleMedium),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                icon: const Icon(Icons.heart_broken_outlined),
                label: const Text('Damage'),
                onPressed: () => change('Damage taken', (n) {
                  final fromTemp = n < c.tempHp ? n : c.tempHp;
                  c.tempHp -= fromTemp;
                  c.currentHp = (c.currentHp - (n - fromTemp)).clamp(0, max);
                }),
              ),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.favorite_outline),
                label: const Text('Heal'),
                onPressed: () => change('Hit points regained', (n) {
                  c.currentHp = (c.currentHp + n).clamp(0, max);
                  c.deathSuccesses = 0;
                  c.deathFailures = 0;
                }),
              ),
              OutlinedButton(
                onPressed: () => change('Temporary hit points', (n) => c.tempHp = n > c.tempHp ? n : c.tempHp),
                child: const Text('Temp HP'),
              ),
            ],
          ),
          const Divider(height: 24),
          Row(
            children: [
              Expanded(child: Text('Hit Dice ${dice.isEmpty ? '–' : dice}\nUsed')),
              NumberStepper(
                value: c.hitDiceUsed,
                min: 0,
                max: c.totalLevel,
                onChanged: (v) => edit(() => c.hitDiceUsed = v),
              ),
            ],
          ),
          if (c.currentHp == 0 && max > 0) ...[const Divider(height: 24), _deathSaves(context)],
        ],
      ),
    );
  }

  Widget _deathSaves(BuildContext context) {
    Widget row(String label, int value, void Function(int) set, Color color) => Row(
      children: [
        SizedBox(width: 90, child: Text(label)),
        for (var i = 0; i < 3; i++)
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(i < value ? Icons.circle : Icons.circle_outlined, color: color),
            onPressed: () => edit(() => set(i < value ? i : i + 1)),
          ),
      ],
    );
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Death saving throws', style: Theme.of(context).textTheme.titleSmall),
        row('Successes', c.deathSuccesses, (v) => c.deathSuccesses = v, scheme.primary),
        row('Failures', c.deathFailures, (v) => c.deathFailures = v, scheme.error),
      ],
    );
  }

  Widget _attacks(BuildContext context) {
    final list = s.attacks;
    return Section(
      title: 'Weapons',
      child: list.isEmpty
          ? const Text('Add weapons on the Inventory tab to see attacks here.')
          : Column(
              children: [
                for (final a in list)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(a.name),
                    subtitle: a.notes.isEmpty ? null : Text(a.notes),
                    trailing: Text('${a.toHit}   ${a.damage}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                Text(
                  'Attack bonus assumes you are proficient with the weapon.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
    );
  }

  /// Alignment, languages and tool proficiencies, which the Build tab edits.
  Widget _about(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 100, child: Text(label, style: t.labelLarge)),
          Expanded(child: Text(value.trim().isEmpty ? '—' : value)),
        ],
      ),
    );
    // Armor and weapon training come from the first class; later classes
    // add only part of theirs when multiclassing.
    final cls = s.primaryClass;
    final saves = abilities.where(s.saveProficiencies.contains).map((a) => abilityNames[a]!).join(', ');
    final trained = [
      for (final sk in skills.keys)
        if (c.skillProficiencies.contains(sk)) titleCase(sk) + (c.expertise.contains(sk) ? ' (expertise)' : ''),
    ].join(', ');
    return Section(
      title: 'Proficiencies & languages',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row('Alignment', c.alignment),
          row('Languages', c.languages),
          row('Armor', cls?.armor ?? ''),
          row('Weapons', cls?.weapons ?? ''),
          row('Tools', c.toolProficiencies),
          row('Saves', saves),
          row('Skills', trained),
          Text('Change these on the Build tab.', style: t.bodySmall),
        ],
      ),
    );
  }

  Widget _counters(BuildContext context) {
    final list = s.classCounters;
    if (list.isEmpty) return const SizedBox.shrink();
    return Section(
      title: 'Class resources',
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (final (label, value) in list) Chip(label: Text('$label: $value'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final missing = s.missing;
    final header = Column(
      children: [
        if (missing.isNotEmpty)
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: ListTile(
              leading: const Icon(Icons.warning_amber),
              title: const Text('Some options are not in your game data'),
              subtitle: Text(
                '${missing.map((r) => '${r.name} (${r.source})').join(', ')}. '
                'Import the book from external sources on the Game data screen to see their rules.',
              ),
            ),
          ),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            _StatBox('Armor Class', '${s.armorClass}'),
            _StatBox('Initiative', signed(s.initiative)),
            _StatBox('Speed', '${s.speed} ft'),
            _StatBox('Proficiency', signed(c.proficiency)),
            _StatBox('Passive\nPerception', '${s.passivePerception}'),
            _StatBox(
              'Heroic\nInspiration',
              c.heroicInspiration ? '★' : '–',
              highlight: c.heroicInspiration,
              onTap: () => edit(() => c.heroicInspiration = !c.heroicInspiration),
            ),
          ],
        ),
      ],
    );
    return ResponsiveColumns(
      header: header,
      groups: [
        [_abilities(context), _hp(context)],
        [_attacks(context), _counters(context), _about(context)],
        [_skills(context)],
      ],
    );
  }
}
