import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../data/compendium.dart';
import '../models/character.dart';
import '../models/rules.dart';
import 'describe.dart';
import 'sheet_screen.dart';
import 'widgets.dart';

/// Swaps the background, moving its skills and Origin feat along with it.
void applyBackground(Character c, Compendium data, BackgroundDef? old, BackgroundDef next) {
  if (old != null) {
    for (final sk in old.skills) {
      c.skillProficiencies.remove(sk);
      c.expertise.remove(sk);
    }
    final oldFeat = data.featByName(old.feat);
    if (oldFeat != null) c.feats.remove(oldFeat.ref);
  }
  c.background = next.ref;
  for (final sk in next.skills) {
    if (!c.skillProficiencies.contains(sk)) c.skillProficiencies.add(sk);
  }
  final feat = data.featByName(next.feat);
  if (feat != null && !c.feats.contains(feat.ref)) {
    c.feats.add(Ref(id: feat.id, name: next.feat, source: feat.source));
  }
  c.backgroundBonus = {};
  if (next.abilities.length >= 2) {
    c.backgroundBonus[next.abilities[0]] = 2;
    c.backgroundBonus[next.abilities[1]] = 1;
  }
  if (c.toolProficiencies.isEmpty && next.tools.isNotEmpty) c.toolProficiencies = next.tools;
}

class BuildTab extends StatelessWidget {
  final Character c;
  final CharacterStats s;
  final Edit edit;
  const BuildTab({super.key, required this.c, required this.s, required this.edit});

  Widget _choice(
    BuildContext context, {
    required String label,
    Ref? value,
    required VoidCallback onPick,
    VoidCallback? onInfo,
    String? extra,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(value?.name ?? 'Choose $label'),
      subtitle: Text([?value?.source, ?extra].join(' · ')),
      leading: Icon(value == null ? Icons.add_circle_outline : Icons.check_circle_outline),
      onTap: onPick,
      trailing: onInfo == null
          ? null
          : IconButton(icon: const Icon(Icons.info_outline), tooltip: 'Details', onPressed: onInfo),
    );
  }

  // ---------------- Species & background ----------------

  Widget _origin(BuildContext context) {
    final data = AppScope.of(context).data;
    final sp = data.speciesById(c.species?.id);
    final bg = data.backgroundById(c.background?.id);
    return Section(
      title: 'Origin',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Species', style: Theme.of(context).textTheme.titleSmall),
          _choice(
            context,
            label: 'a species',
            value: c.species,
            extra: sp == null ? null : '${sp.size}, speed ${sp.speed} ft',
            onPick: () async {
              final pick = await pickEntry<SpeciesDef>(
                context,
                data: data,
                title: 'Species',
                entries: data.species,
                subtitle: (e) => e.size,
                details: describeSpecies,
              );
              if (pick != null) edit(() => c.species = pick.ref);
            },
            onInfo: sp == null ? null : () => showDetails(context, sp.name, sp.source, describeSpecies(sp)),
          ),
          const Divider(),
          Text('Background', style: Theme.of(context).textTheme.titleSmall),
          _choice(
            context,
            label: 'a background',
            value: c.background,
            extra: bg == null
                ? null
                : [if (bg.feat.isNotEmpty) bg.feat, bg.skills.map(titleCase).join(', ')].join(' · '),
            onPick: () async {
              final pick = await pickEntry<BackgroundDef>(
                context,
                data: data,
                title: 'Background',
                entries: data.backgrounds,
                subtitle: (e) => e.feat,
                details: describeBackground,
              );
              if (pick != null) edit(() => applyBackground(c, data, bg, pick));
            },
            onInfo: bg == null ? null : () => showDetails(context, bg.name, bg.source, describeBackground(bg)),
          ),
          if (bg != null) ...[
            const SizedBox(height: 8),
            Text(
              bg.abilities.isEmpty
                  ? 'This background is from an older book and does not list ability scores. Under the 2024 rules '
                        'your ability score increases come from your background, so choose +2 and +1, or +1 to three '
                        'abilities. Species ability score increases from older books are not used.'
                  : 'Ability score increases: +2 and +1, or +1 to all three.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            for (final a in _bgAbilities(bg))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    SizedBox(width: 110, child: Text(abilityNames[a] ?? a)),
                    SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 0, label: Text('+0')),
                        ButtonSegment(value: 1, label: Text('+1')),
                        ButtonSegment(value: 2, label: Text('+2')),
                      ],
                      selected: {c.backgroundBonus[a] ?? 0},
                      onSelectionChanged: (v) => edit(() => c.backgroundBonus[a] = v.first),
                    ),
                  ],
                ),
              ),
            if (!_validBonus(bg))
              Text(
                'These should add up to 3, with no more than +2 on one ability.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ],
      ),
    );
  }

  /// Backgrounds from 2014 books name no abilities; any ability can be chosen.
  static List<String> _bgAbilities(BackgroundDef bg) => bg.abilities.isEmpty ? abilities : bg.abilities;

  bool _validBonus(BackgroundDef bg) {
    final values = _bgAbilities(bg).map((a) => c.backgroundBonus[a] ?? 0).toList();
    if (values.where((v) => v > 0).length > 3) return false;
    return values.fold(0, (a, b) => a + b) == 3 && values.every((v) => v <= 2);
  }

  // ---------------- Classes ----------------

  Widget _classes(BuildContext context) {
    final data = AppScope.of(context).data;
    return Section(
      title: 'Classes · level ${c.totalLevel}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final cl in c.classes) _classRow(context, data, cl),
          if (c.classes.isNotEmpty) ...[
            Builder(
              builder: (context) {
                final def = data.classById(c.classes.first.ref.id);
                if (def == null || def.skillChoices.count == 0) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    '${def.name} skills: choose ${def.skillChoices.count} from '
                    '${def.skillChoices.from.map(titleCase).join(', ')}. Mark them on the Sheet tab.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                );
              },
            ),
          ],
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label: Text(c.classes.isEmpty ? 'Choose a class' : 'Add a class (multiclass)'),
              onPressed: () async {
                final taken = c.classes.map((e) => e.ref.id).toSet();
                final pick = await pickEntry<ClassDef>(
                  context,
                  title: 'Class',
                  entries: data.classes.where((e) => !taken.contains(e.id)).toList(),
                  filters: data.classFilters,
                  subtitle: (e) => [
                    'd${e.hitDie} · ${e.primaryAbility}',
                    if (e.reskinOf.isNotEmpty) 'variant of ${e.reskinOf.split('|').first}',
                    if (data.isSidekick(e)) 'sidekick',
                  ].join(' · '),
                  details: describeClass,
                );
                if (pick == null) return;
                edit(() {
                  final first = c.classes.isEmpty;
                  c.classes.add(ClassLevel(ref: pick.ref));
                  if (first) c.currentHp = CharacterStats(c, data).maxHp;
                });
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _classRow(BuildContext context, Compendium data, ClassLevel cl) {
    final def = data.classById(cl.ref.id);
    final subs = data.subclassesFor(cl.ref.id);
    final subLevel = def?.subclassLevel ?? 3;
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: def == null ? null : () => showDetails(context, def.name, def.source, describeClass(def)),
                    child: Text('${cl.ref.name}  (${cl.ref.source})', style: Theme.of(context).textTheme.titleMedium),
                  ),
                ),
                const Text('Level'),
                NumberStepper(
                  value: cl.level,
                  min: 1,
                  max: 20,
                  onChanged: (v) => edit(() {
                    final before = s.maxHp;
                    cl.level = v;
                    // Keep current HP moving with the maximum when levelling.
                    final after = CharacterStats(c, data).maxHp;
                    c.currentHp = (c.currentHp + after - before).clamp(0, after);
                  }),
                ),
                IconButton(
                  tooltip: 'Remove class',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (await confirm(
                      context,
                      'Remove ${cl.ref.name}?',
                      'Levels in this class will be removed from the character.',
                      action: 'Remove',
                    )) {
                      edit(() => c.classes.remove(cl));
                    }
                  },
                ),
              ],
            ),
            if (subs.isNotEmpty || cl.subclass != null)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                enabled: cl.level >= subLevel || cl.subclass != null,
                leading: const Icon(Icons.subdirectory_arrow_right),
                title: Text(
                  cl.subclass?.name ?? (cl.level >= subLevel ? 'Choose a subclass' : 'Subclass at level $subLevel'),
                ),
                subtitle: cl.subclass == null ? null : Text(cl.subclass!.source),
                trailing: cl.subclass == null
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: 'Clear subclass',
                        onPressed: () => edit(() => cl.subclass = null),
                      ),
                onTap: () async {
                  final pick = await pickEntry<SubclassDef>(
                    context,
                    data: data,
                    title: '${cl.ref.name} subclass',
                    entries: subs,
                    details: describeSubclass,
                  );
                  if (pick != null) edit(() => cl.subclass = pick.ref);
                },
              ),
          ],
        ),
      ),
    );
  }

  // ---------------- Ability scores ----------------

  Widget _scores(BuildContext context) {
    final allInRange = abilities.every((a) {
      final v = c.baseScores[a] ?? 10;
      return v >= 8 && v <= 15;
    });
    final spent = allInRange ? abilities.fold(0, (t, a) => t + pointBuyCost[c.baseScores[a] ?? 10]!) : null;
    final t = Theme.of(context).textTheme;
    return Section(
      title: 'Ability scores',
      actions: [
        PopupMenuButton<String>(
          tooltip: 'Presets',
          icon: const Icon(Icons.auto_fix_high_outlined),
          onSelected: (v) => edit(() {
            if (v == 'array') {
              for (var i = 0; i < abilities.length; i++) {
                c.baseScores[abilities[i]] = standardArray[i];
              }
            } else {
              for (final a in abilities) {
                c.baseScores[a] = v == 'buy' ? 8 : 10;
              }
            }
          }),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'array', child: Text('Standard array (15, 14, 13, 12, 10, 8)')),
            PopupMenuItem(value: 'buy', child: Text('Start point buy (all 8)')),
            PopupMenuItem(value: 'reset', child: Text('Reset to 10')),
          ],
        ),
      ],
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(child: SizedBox()),
              SizedBox(
                width: 128,
                child: Text('Base', style: t.labelSmall, textAlign: TextAlign.center),
              ),
              SizedBox(
                width: 40,
                child: Text('Bkgd', style: t.labelSmall, textAlign: TextAlign.center),
              ),
              SizedBox(
                width: 128,
                child: Text('Other', style: t.labelSmall, textAlign: TextAlign.center),
              ),
              SizedBox(
                width: 64,
                child: Text('Total', style: t.labelSmall, textAlign: TextAlign.center),
              ),
            ],
          ),
          for (final a in abilities)
            Row(
              children: [
                Expanded(child: Text(abilityNames[a]!)),
                SizedBox(
                  width: 128,
                  child: NumberStepper(
                    value: c.baseScores[a] ?? 10,
                    min: 1,
                    max: 30,
                    onChanged: (v) => edit(() => c.baseScores[a] = v),
                  ),
                ),
                SizedBox(width: 40, child: Text(signed(c.backgroundBonus[a] ?? 0), textAlign: TextAlign.center)),
                SizedBox(
                  width: 128,
                  child: NumberStepper(
                    value: c.otherBonus[a] ?? 0,
                    min: -10,
                    max: 10,
                    format: signed,
                    onChanged: (v) => edit(() => c.otherBonus[a] = v),
                  ),
                ),
                SizedBox(
                  width: 64,
                  child: Text(
                    '${c.score(a)} (${signed(c.mod(a))})',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 8),
          Text(
            spent == null
                ? 'Point buy uses base scores from 8 to 15.'
                : 'Point buy: $spent of $pointBuyBudget points spent${spent > pointBuyBudget ? ' (over budget)' : ''}.',
            style: t.bodySmall,
          ),
          Text('"Other" is for Ability Score Improvements, magic items and the like.', style: t.bodySmall),
        ],
      ),
    );
  }

  // ---------------- Feats ----------------

  Widget _feats(BuildContext context) {
    final data = AppScope.of(context).data;
    return Section(
      title: 'Feats',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final f in c.feats)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(f.name),
              subtitle: Text([data.featById(f.id)?.category ?? '', f.source].where((x) => x.isNotEmpty).join(' · ')),
              onTap: () {
                final def = data.featById(f.id);
                showDetails(context, f.name, f.source, def == null ? '' : describeFeat(def));
              },
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Remove feat',
                onPressed: () => edit(() => c.feats.remove(f)),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Add a feat'),
              onPressed: () async {
                final pick = await pickEntry<FeatDef>(
                  context,
                  data: data,
                  title: 'Feat',
                  entries: data.feats,
                  subtitle: (e) => e.category,
                  details: describeFeat,
                );
                if (pick != null) edit(() => c.feats.add(pick.ref));
              },
            ),
          ),
        ],
      ),
    );
  }

  // ---------------- Proficiencies & adjustments ----------------

  Widget _profs(BuildContext context) {
    final classSaves = s.primaryClass?.saves ?? const [];
    return Section(
      title: 'Proficiencies',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Saving throws', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final a in abilities)
                FilterChip(
                  label: Text(abilityNames[a]!),
                  selected: classSaves.contains(a) || c.extraSaveProficiencies.contains(a),
                  onSelected: classSaves.contains(a)
                      ? null
                      : (on) => edit(() => on ? c.extraSaveProficiencies.add(a) : c.extraSaveProficiencies.remove(a)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (s.primaryClass != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                [
                  if (s.primaryClass!.armor.isNotEmpty) 'Armor: ${s.primaryClass!.armor}',
                  if (s.primaryClass!.weapons.isNotEmpty) 'Weapons: ${s.primaryClass!.weapons}',
                ].join('\n'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          SyncedTextField(
            label: 'Tools',
            value: c.toolProficiencies,
            onChanged: (v) => edit(() => c.toolProficiencies = v),
          ),
          const SizedBox(height: 12),
          SyncedTextField(label: 'Languages', value: c.languages, onChanged: (v) => edit(() => c.languages = v)),
        ],
      ),
    );
  }

  Widget _adjust(BuildContext context) {
    return Section(
      title: 'Adjustments',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Set maximum HP by hand'),
            subtitle: Text(c.maxHpOverride == null ? 'Using average rolls: ${s.maxHp}' : 'Rolled or custom value'),
            value: c.maxHpOverride != null,
            onChanged: (on) => edit(() => c.maxHpOverride = on ? s.maxHp : null),
          ),
          if (c.maxHpOverride != null)
            Row(
              children: [
                const Expanded(child: Text('Maximum HP')),
                NumberStepper(
                  value: c.maxHpOverride!,
                  min: 1,
                  max: 999,
                  onChanged: (v) => edit(() => c.maxHpOverride = v),
                ),
              ],
            ),
          Row(
            children: [
              const Expanded(child: Text('Extra AC (magic items, fighting style…)')),
              NumberStepper(
                value: c.acBonus,
                min: -10,
                max: 20,
                format: signed,
                onChanged: (v) => edit(() => c.acBonus = v),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _identity(BuildContext context) => Section(
    title: 'Character',
    child: Column(
      children: [
        SyncedTextField(label: 'Name', value: c.name, onChanged: (v) => edit(() => c.name = v)),
        const SizedBox(height: 12),
        SyncedTextField(label: 'Player', value: c.playerName, onChanged: (v) => edit(() => c.playerName = v)),
        const SizedBox(height: 12),
        SyncedTextField(label: 'Alignment', value: c.alignment, onChanged: (v) => edit(() => c.alignment = v)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ResponsiveColumns(
      groups: [
        [_identity(context), _origin(context)],
        [_classes(context), _scores(context)],
        [_feats(context), _profs(context), _adjust(context)],
      ],
    );
  }
}
