import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../data/compendium.dart';
import '../models/character.dart';
import '../models/rules.dart';
import 'describe.dart';
import 'widgets.dart';

/// A class feature at the new level that grants a feat.
enum _GrantKind { asi, epicBoon, fightingStyle }

class _Grant {
  final _GrantKind kind;
  final String feature;

  /// For an Ability Score Improvement: true = raise scores, false = take a feat.
  bool raiseScores = true;
  final Map<String, int> raise = {};
  FeatDef? feat;
  String? featAbility;
  _Grant(this.kind, this.feature);
}

/// Abilities a feat's "Increase your X or Y score by 1" line lets you raise,
/// and the cap, or null when the feat raises none.
(List<String>, int)? featAbilityIncrease(FeatDef f) {
  final m = RegExp(
    r'Increase (your|one ability score)([^.]*?)by 1, to a maximum of (\d+)',
    caseSensitive: false,
  ).firstMatch(f.text);
  if (m == null) return null;
  final text = '${m[1]}${m[2]}'.toLowerCase();
  final cap = int.parse(m[3]!);
  if (text.contains('of your choice')) return (abilities, cap);
  final list = [
    for (final a in abilities)
      if (text.contains(abilityNames[a]!.toLowerCase())) a,
  ];
  return list.isEmpty ? null : (list, cap);
}

/// Guided level up: which class, hit points, subclass, Ability Score
/// Improvements or feats, new spells, then a summary of what changes.
class LevelUpScreen extends StatefulWidget {
  final String characterId;
  const LevelUpScreen({super.key, required this.characterId});

  @override
  State<LevelUpScreen> createState() => _LevelUpScreenState();
}

class _LevelUpScreenState extends State<LevelUpScreen> {
  final _rng = Random();
  int _step = 0;

  /// Index into the character's classes, or null when adding [_newClass].
  int? _classIndex = 0;
  ClassDef? _newClass;

  bool _rollHp = false;
  int? _hpRoll;

  SubclassDef? _subclass;
  final Map<String, _Grant> _grants = {};
  final Set<String> _newCantrips = {};
  final Set<String> _newSpells = {};

  Compendium get data => AppScope.of(context).data;
  Character get c => AppScope.of(context).character(widget.characterId)!;

  ClassDef? get _targetDef => _classIndex == null ? _newClass : data.classById(c.classes[_classIndex!].ref.id);
  int get _newLevel => _classIndex == null ? 1 : c.classes[_classIndex!].level + 1;
  bool get _isFirstClass => _classIndex == 0;
  int get _die => _targetDef?.hitDie ?? 8;

  /// The character as it will be after levelling up.
  Character _preview() {
    final d = c.copy();
    final def = _targetDef;
    if (def == null) return d;
    ClassLevel target;
    if (_classIndex == null) {
      target = ClassLevel(ref: def.ref, level: 1);
      d.classes.add(target);
    } else {
      target = d.classes[_classIndex!];
      target.level++;
    }
    // Hit points: rolls are stored per class level; earlier levels without a
    // stored roll use the average.
    final index = _newLevel - (_isFirstClass ? 2 : 1);
    if (_rollHp && _hpRoll != null && index >= 0) {
      while (target.hpRolls.length < index) {
        target.hpRolls.add(averageHitDie(def.hitDie));
      }
      if (target.hpRolls.length == index) target.hpRolls.add(_hpRoll!);
    }
    if (_subclass != null) target.subclass = _subclass!.ref;
    for (final g in _grants.values) {
      if (g.kind == _GrantKind.asi && g.raiseScores) {
        final asi = data.featByName('Ability Score Improvement');
        if (asi != null) d.feats.add(asi.ref);
        g.raise.forEach((a, v) => d.otherBonus[a] = (d.otherBonus[a] ?? 0) + v);
      } else if (g.feat != null) {
        d.feats.add(g.feat!.ref);
        if (g.featAbility != null) d.otherBonus[g.featAbility!] = (d.otherBonus[g.featAbility!] ?? 0) + 1;
      }
    }
    for (final id in [..._newCantrips, ..._newSpells]) {
      final s = data.spellById(id);
      if (s != null) d.spells.add(KnownSpell(ref: s.ref, level: s.level, prepared: s.level > 0));
    }
    final before = CharacterStats(c, data).maxHp;
    final after = CharacterStats(d, data).maxHp;
    d.currentHp = (c.currentHp + after - before).clamp(0, after);
    return d;
  }

  /// Class and subclass features gained at the new level.
  List<(String, Feature)> get _newFeatures {
    final def = _targetDef;
    if (def == null) return const [];
    final out = <(String, Feature)>[
      for (final f in def.features)
        if (f.levels.contains(_newLevel)) (def.name, f),
    ];
    final subId = _subclass?.id ?? (_classIndex == null ? null : c.classes[_classIndex!].subclass?.id);
    final sub = data.subclass(def.id, subId);
    if (sub != null) {
      for (final f in sub.features) {
        if (f.level == _newLevel) out.add((sub.name, f));
      }
    }
    return out;
  }

  void _syncGrants() {
    final wanted = <String, _GrantKind>{};
    for (final (_, f) in _newFeatures) {
      final n = f.name.toLowerCase();
      if (n.contains('ability score improvement')) {
        wanted[f.name] = _GrantKind.asi;
      } else if (n.contains('epic boon')) {
        wanted[f.name] = _GrantKind.epicBoon;
      } else if (n == 'fighting style' || n.startsWith('fighting style')) {
        wanted[f.name] = _GrantKind.fightingStyle;
      }
    }
    _grants.removeWhere((k, _) => !wanted.containsKey(k));
    wanted.forEach((k, kind) => _grants.putIfAbsent(k, () => _Grant(kind, k)..raiseScores = kind == _GrantKind.asi));
  }

  // ---------------------------------------------------------------- Spell counts

  int _tableNumber(Character ch, String contains) {
    final def = _targetDef;
    if (def == null) return 0;
    ClassLevel? cl;
    for (final x in ch.classes) {
      if (x.ref.id == def.id) cl = x;
    }
    if (cl == null) return 0;
    for (final col in def.table.keys) {
      if (col.toLowerCase().contains(contains)) return int.tryParse(def.tableValue(col, cl.level) ?? '') ?? 0;
    }
    return 0;
  }

  int get _cantripGain => max(0, _tableNumber(_preview(), 'cantrip') - _tableNumber(c, 'cantrip'));
  int get _spellGain => max(0, _tableNumber(_preview(), 'prepared') - _tableNumber(c, 'prepared'));

  int get _maxSpellLevel {
    final s = CharacterStats(_preview(), data);
    var m = 0;
    for (var i = 0; i < 9; i++) {
      if (s.slots[i] > 0) m = i + 1;
    }
    return max(m, s.pact.$2);
  }

  // ---------------------------------------------------------------- Steps

  List<(String, Widget Function(), String? Function())> get _steps {
    _syncGrants();
    final def = _targetDef;
    final needsSubclass =
        def != null &&
        _newLevel == def.subclassLevel &&
        (_classIndex == null || c.classes[_classIndex!].subclass == null) &&
        data.subclassesFor(def.id).isNotEmpty;
    return [
      ('Class', _classStep, () => def == null ? 'Choose a class.' : null),
      ('Hit points', _hpStep, () => _rollHp && _hpRoll == null ? 'Roll or enter your Hit Points.' : null),
      if (needsSubclass) ('Subclass', _subclassStep, () => _subclass == null ? 'Choose a subclass.' : null),
      for (final g in _grants.values) (g.feature, () => _grantStep(g), () => _grantProblem(g)),
      if (_cantripGain > 0 || _spellGain > 0) ('Spells', _spellsStep, () => null),
      ('Summary', _summaryStep, () => null),
    ];
  }

  Widget _intro(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
  );

  void _resetChoices() {
    _hpRoll = null;
    _subclass = null;
    _grants.clear();
    _newCantrips.clear();
    _newSpells.clear();
  }

  // Class --------------------------------------------------------------

  bool _meetsMulticlass(ClassDef def) {
    final text = def.primaryAbility.toLowerCase();
    final abil = [
      for (final a in abilities)
        if (text.contains(abilityNames[a]!.toLowerCase())) a,
    ];
    if (abil.isEmpty) return true;
    // "Strength or Dexterity" needs one of them; "Strength and Charisma" needs both.
    return text.contains(' or ') ? abil.any((a) => c.score(a) >= 13) : abil.every((a) => c.score(a) >= 13);
  }

  Widget _classStep() {
    final t = Theme.of(context).textTheme;
    return ListView(
      children: [
        _intro('Choose the class you gain a level in. Your character is level ${c.totalLevel} now.'),
        RadioGroup<int>(
          groupValue: _classIndex ?? -1,
          onChanged: (v) => setState(() {
            _classIndex = v;
            _newClass = null;
            _resetChoices();
          }),
          child: Column(
            children: [
              for (var i = 0; i < c.classes.length; i++)
                RadioListTile<int>(
                  value: i,
                  title: Text('${c.classes[i].ref.name} ${c.classes[i].level} → ${c.classes[i].level + 1}'),
                  subtitle: c.classes[i].level >= 20 ? const Text('Already level 20') : null,
                  enabled: c.classes[i].level < 20,
                ),
            ],
          ),
        ),
        const Divider(),
        ListTile(
          leading: Icon(_classIndex == null ? Icons.radio_button_checked : Icons.add),
          title: Text(
            _newClass == null ? 'Take a level in a new class (multiclass)' : 'New class: ${_newClass!.name} 1',
          ),
          subtitle: _newClass == null
              ? null
              : Text(
                  _meetsMulticlass(_newClass!) &&
                          c.classes.every((cl) {
                            final d = data.classById(cl.ref.id);
                            return d == null || _meetsMulticlass(d);
                          })
                      ? 'You meet the multiclassing requirements (13 in each class\'s primary ability).'
                      : 'Multiclassing normally needs a score of 13 in the primary ability of your current '
                            'classes and of the new one. Check with your DM.',
                  style: t.bodySmall,
                ),
          onTap: () async {
            final taken = c.classes.map((e) => e.ref.id).toSet();
            final pick = await pickEntry<ClassDef>(
              context,
              title: 'New class',
              entries: data.classes.where((e) => !taken.contains(e.id)).toList(),
              filters: data.classFilters,
              subtitle: (e) => 'd${e.hitDie} · ${e.primaryAbility}',
              details: describeClass,
            );
            if (pick != null) {
              setState(() {
                _classIndex = null;
                _newClass = pick;
                _resetChoices();
              });
            }
          },
        ),
      ],
    );
  }

  // Hit points ---------------------------------------------------------

  Widget _hpStep() {
    final con = c.mod('con');
    final avg = averageHitDie(_die);
    final firstEver = c.classes.isEmpty;
    return ListView(
      children: [
        _intro(
          'Each level adds one Hit Die (d$_die) to your Hit Points, plus your Constitution modifier '
          '(${signed(con)}). Take the fixed value or roll.',
        ),
        if (firstEver)
          Text('First level: you get the full $_die ${signed(con)}.')
        else
          RadioGroup<bool>(
            groupValue: _rollHp,
            onChanged: (v) => setState(() {
              _rollHp = v ?? false;
              _hpRoll = null;
            }),
            child: Column(
              children: [
                RadioListTile<bool>(
                  value: false,
                  title: Text('Take the fixed value: $avg ${signed(con)} = ${max(1, avg + con)} HP'),
                ),
                RadioListTile<bool>(value: true, title: Text('Roll 1d$_die ${signed(con)}')),
              ],
            ),
          ),
        if (_rollHp)
          Padding(
            padding: const EdgeInsets.only(left: 56),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.casino_outlined),
                  label: const Text('Roll'),
                  onPressed: () => setState(() => _hpRoll = _rng.nextInt(_die) + 1),
                ),
                TextButton(
                  onPressed: () async {
                    final v = await askNumber(context, _hpRoll, title: 'Your d$_die roll');
                    if (v != null) setState(() => _hpRoll = v.clamp(1, _die));
                  },
                  child: const Text('Enter my own roll'),
                ),
                if (_hpRoll != null)
                  Text(
                    'Rolled $_hpRoll ${signed(con)} = ${max(1, _hpRoll! + con)} HP',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  // Subclass -----------------------------------------------------------

  Widget _subclassStep() {
    final def = _targetDef!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _intro('At level $_newLevel your ${def.name} chooses a subclass.'),
        Expanded(
          child: EntryBrowser<SubclassDef>(
            inline: true,
            selectedId: _subclass?.id,
            entries: data.subclassesFor(def.id),
            filters: [newestFilter(data)],
            details: describeSubclass,
            onPick: (e) => setState(() => _subclass = e),
          ),
        ),
      ],
    );
  }

  // ASI / feats --------------------------------------------------------

  String? _grantProblem(_Grant g) {
    if (g.kind == _GrantKind.asi && g.raiseScores) {
      final total = g.raise.values.fold(0, (a, b) => a + b);
      if (total != 2) return 'Spend 2 points: +2 to one ability or +1 to two.';
      for (final e in g.raise.entries) {
        if (c.score(e.key) + e.value > 20) return '${abilityNames[e.key]} can\'t go above 20.';
      }
      return null;
    }
    if (g.feat == null) return 'Choose a feat.';
    if (featAbilityIncrease(g.feat!) != null && g.featAbility == null) return 'Choose which ability the feat raises.';
    return null;
  }

  List<FeatDef> _featsFor(_Grant g) {
    final owned = c.feats.map((f) => f.id).toSet();
    final repeatable = {'ability score improvement'};
    return data.feats.where((f) {
      if (owned.contains(f.id) && !repeatable.contains(f.name.toLowerCase())) return false;
      if (f.name.toLowerCase() == 'ability score improvement') return false;
      final cat = f.category.toLowerCase();
      return switch (g.kind) {
        _GrantKind.fightingStyle => cat.startsWith('fighting style'),
        _GrantKind.epicBoon => cat == 'epic boon' || cat == 'general',
        _GrantKind.asi => cat == 'general' || cat.isEmpty,
      };
    }).toList();
  }

  Widget _grantStep(_Grant g) {
    final t = Theme.of(context).textTheme;
    final feature = _newFeatures.where((f) => f.$2.name == g.feature).firstOrNull;
    final increase = g.feat == null ? null : featAbilityIncrease(g.feat!);
    return ListView(
      children: [
        _intro(switch (g.kind) {
          _GrantKind.asi =>
            'Ability Score Improvement: raise your ability scores, or take a General feat you qualify for instead.',
          _GrantKind.epicBoon => 'Epic Boon: choose an Epic Boon feat (or another feat you qualify for).',
          _GrantKind.fightingStyle => 'Fighting Style: choose a Fighting Style feat.',
        }),
        if (g.kind == _GrantKind.asi)
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Raise ability scores')),
              ButtonSegment(value: false, label: Text('Take a feat')),
            ],
            selected: {g.raiseScores},
            onSelectionChanged: (v) => setState(() => g.raiseScores = v.first),
          ),
        const SizedBox(height: 12),
        if (g.kind == _GrantKind.asi && g.raiseScores) ...[
          Text(
            'Spend 2 points (${2 - g.raise.values.fold(0, (a, b) => a + b)} left). No score can go above 20.',
            style: t.bodyMedium,
          ),
          for (final a in abilities)
            Row(
              children: [
                Expanded(child: Text('${abilityNames[a]} ${c.score(a)}')),
                NumberStepper(
                  value: g.raise[a] ?? 0,
                  min: 0,
                  max: 2,
                  format: (v) => '+$v',
                  onChanged: (v) => setState(() {
                    final others = g.raise.entries.where((e) => e.key != a).fold(0, (s, e) => s + e.value);
                    if (others + v > 2 || c.score(a) + v > 20) return;
                    if (v == 0) {
                      g.raise.remove(a);
                    } else {
                      g.raise[a] = v;
                    }
                  }),
                ),
                SizedBox(width: 72, child: Text('→ ${c.score(a) + (g.raise[a] ?? 0)}')),
              ],
            ),
        ] else ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(g.feat == null ? Icons.add_circle_outline : Icons.check_circle_outline),
            title: Text(g.feat?.name ?? 'Choose a feat'),
            subtitle: g.feat == null
                ? null
                : Text([g.feat!.category, g.feat!.prerequisite, g.feat!.source].where((s) => s.isNotEmpty).join(' · ')),
            onTap: () async {
              final pick = await pickEntry<FeatDef>(
                context,
                data: data,
                title: 'Feat',
                entries: _featsFor(g),
                subtitle: (f) => [f.category, if (f.prerequisite.isNotEmpty) 'Needs ${f.prerequisite}'].join(' · '),
                details: describeFeat,
              );
              if (pick != null) {
                setState(() {
                  g.feat = pick;
                  final inc = featAbilityIncrease(pick);
                  g.featAbility = inc != null && inc.$1.length == 1 ? inc.$1.first : null;
                });
              }
            },
          ),
          if (increase != null)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                const Text('This feat raises one ability by 1:'),
                DropdownButton<String>(
                  value: g.featAbility,
                  hint: const Text('Ability'),
                  items: [
                    for (final a in increase.$1)
                      DropdownMenuItem(
                        value: a,
                        enabled: c.score(a) < increase.$2,
                        child: Text('${abilityNames[a]} (${c.score(a)})'),
                      ),
                  ],
                  onChanged: (v) => setState(() => g.featAbility = v),
                ),
              ],
            ),
          if (g.feat != null) Padding(padding: const EdgeInsets.only(top: 8), child: MarkdownText(g.feat!.text)),
        ],
        if (feature != null) ...[
          const Divider(height: 32),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('About ${feature.$2.name}'),
            children: [MarkdownText(feature.$2.text)],
          ),
        ],
      ],
    );
  }

  // Spells -------------------------------------------------------------

  Widget _spellsStep() {
    final def = _targetDef!;
    final name = def.name.toLowerCase();
    final known = c.spells.map((s) => s.ref.id).toSet();
    final list = data.spells
        .where((s) => !data.isSuperseded(s) && !known.contains(s.id) && s.classes.any((n) => n.toLowerCase() == name))
        .toList();
    final cantrips = list.where((s) => s.level == 0).toList();
    final leveled = list.where((s) => s.level > 0 && s.level <= _maxSpellLevel).toList()
      ..sort((a, b) => a.level != b.level ? a.level.compareTo(b.level) : a.name.compareTo(b.name));

    Widget group(String title, List<SpellDef> spells, Set<String> chosen, int maxCount) => Section(
      title: '$title · ${chosen.length} of $maxCount',
      child: Column(
        children: [
          for (final s in spells)
            CheckboxListTile(
              dense: true,
              value: chosen.contains(s.id),
              onChanged: !chosen.contains(s.id) && chosen.length >= maxCount
                  ? null
                  : (v) => setState(() => v == true ? chosen.add(s.id) : chosen.remove(s.id)),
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

    return ListView(
      children: [
        _intro(
          'At ${def.name} level $_newLevel you can prepare more spells'
          '${_maxSpellLevel > 0 ? ', up to level $_maxSpellLevel' : ''}. Pick them now or later on the Spells tab. '
          'You can also swap spells you already know there.',
        ),
        if (_cantripGain > 0) group('New cantrips', cantrips, _newCantrips, _cantripGain),
        if (_spellGain > 0) group('New prepared spells', leveled, _newSpells, _spellGain),
      ],
    );
  }

  // Summary ------------------------------------------------------------

  Widget _summaryStep() {
    final d = _preview();
    final before = CharacterStats(c, data), after = CharacterStats(d, data);
    final t = Theme.of(context).textTheme;
    final changes = <String>[
      'Level ${c.totalLevel} → ${d.totalLevel}',
      'Hit Points ${before.maxHp} → ${after.maxHp}',
      if (c.proficiency != d.proficiency) 'Proficiency Bonus ${signed(c.proficiency)} → ${signed(d.proficiency)}',
      for (final a in abilities)
        if (c.score(a) != d.score(a)) '${abilityNames[a]} ${c.score(a)} → ${d.score(a)}',
      for (var i = 0; i < 9; i++)
        if (before.slots[i] != after.slots[i]) '${spellLevelNames[i + 1]} slots ${before.slots[i]} → ${after.slots[i]}',
      if (before.pact != after.pact) 'Pact Magic ${after.pact.$1} slots of level ${after.pact.$2}',
      for (final (label, value) in after.classCounters)
        if (!before.classCounters.contains((label, value))) '$label: $value',
      if (_subclass != null) 'Subclass: ${_subclass!.name}',
      for (final g in _grants.values)
        if (g.kind == _GrantKind.asi && g.raiseScores)
          'Ability Score Improvement: ${g.raise.entries.map((e) => '+${e.value} ${abilityNames[e.key]}').join(', ')}'
        else if (g.feat != null)
          'Feat: ${g.feat!.name}${g.featAbility != null ? ' (+1 ${abilityNames[g.featAbility]})' : ''}',
      if (_newCantrips.isNotEmpty || _newSpells.isNotEmpty)
        'New spells: ${[..._newCantrips, ..._newSpells].map((id) => data.spellById(id)?.name ?? id).join(', ')}',
    ];
    return ListView(
      children: [
        Section(
          title: 'What changes',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final ch in changes) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• $ch')),
            ],
          ),
        ),
        Section(
          title: 'New features',
          child: _newFeatures.isEmpty
              ? const Text('No new features at this level.')
              : Column(
                  children: [
                    for (final (origin, f) in _newFeatures)
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text(f.name),
                        subtitle: Text(origin),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        children: [MarkdownText(f.text.isEmpty ? 'No description available.' : f.text)],
                      ),
                  ],
                ),
        ),
        if (_classIndex == null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              'When multiclassing you gain only some of the new class\'s proficiencies. Add them on the Build tab.',
              style: t.bodySmall,
            ),
          ),
      ],
    );
  }

  void _finish() {
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final d = _preview();
    state.replaceCharacter(d);
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(content: Text('${d.name} is now level ${d.totalLevel}.')));
  }

  @override
  Widget build(BuildContext context) {
    final steps = _steps;
    if (_step >= steps.length) _step = steps.length - 1;
    final (title, body, problemOf) = steps[_step];
    final problem = problemOf();
    final last = _step == steps.length - 1;
    return Scaffold(
      appBar: AppBar(
        title: Text('Level up ${c.name} · $title'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                for (var i = 0; i < steps.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('${i + 1}. ${steps[i].$1}'),
                      selected: i == _step,
                      onSelected: i <= _step || steps.take(i).every((s) => s.$3() == null)
                          ? (_) => setState(() => _step = i)
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 0), child: body()),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              if (_step > 0) OutlinedButton(onPressed: () => setState(() => _step--), child: const Text('Back')),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  problem ?? '',
                  textAlign: TextAlign.right,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: problem != null
                    ? null
                    : last
                    ? _finish
                    : () => setState(() => _step++),
                child: Text(last ? 'Level up' : 'Next'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
