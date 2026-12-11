import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../data/compendium.dart';
import '../models/character.dart';
import '../models/equipment.dart';
import '../models/rules.dart';
import 'build_tab.dart' show applyBackground;
import 'describe.dart';
import 'sheet_screen.dart';
import 'widgets.dart';

enum _Method { standard, pointBuy, manual }

/// Guided character creation following the 2024 Player's Handbook order:
/// class, origin (background and species), ability scores, then details.
class WizardScreen extends StatefulWidget {
  const WizardScreen({super.key});

  @override
  State<WizardScreen> createState() => _WizardScreenState();
}

class _WizardScreenState extends State<WizardScreen> {
  final Character c = Character(id: newId(), name: '');
  int _step = 0;

  // Ability scores
  _Method _method = _Method.standard;
  final Map<String, int?> _assigned = {for (final a in abilities) a: null};
  bool _plusOneEach = false;

  // Skills picked from the class list (background skills are separate).
  final Set<String> _classSkills = {};

  // Equipment
  String? _classOption;
  String? _backgroundOption;

  // Spells
  final Set<String> _cantrips = {};
  final Set<String> _prepared = {};

  Compendium get data => AppScope.of(context).data;
  ClassDef? get _class => c.classes.isEmpty ? null : data.classById(c.classes.first.ref.id);
  BackgroundDef? get _bg => data.backgroundById(c.background?.id);
  CharacterStats get _stats => CharacterStats(c, data);

  // ---------------------------------------------------------------- Steps

  List<(String, Widget Function(), String? Function())> get _steps => [
    ('Class', _classStep, () => _class == null ? 'Choose a class.' : null),
    ('Background', _backgroundStep, _backgroundProblem),
    ('Species', _speciesStep, () => c.species == null ? 'Choose a species.' : null),
    ('Ability scores', _abilityStep, _abilityProblem),
    ('Skills', _skillsStep, _skillsProblem),
    ('Equipment', _equipmentStep, _equipmentProblem),
    if (_isCaster) ('Spells', _spellsStep, () => null),
    ('Details', _detailsStep, () => null),
  ];

  String _classSubtitle(ClassDef e) => [
    'd${e.hitDie} · ${e.primaryAbility}',
    if (e.reskinOf.isNotEmpty) 'variant of ${e.reskinOf.split('|').first}',
    if (data.isSidekick(e)) 'sidekick',
  ].join(' · ');

  bool get _isCaster => _cantripCount > 0 || _preparedCount > 0;

  // ---------------------------------------------------------------- Class

  Widget _classStep() {
    final cls = _class;
    final cl = c.classes.isEmpty ? null : c.classes.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _intro(
          'Your class is your character\'s main calling: it sets your Hit Points, proficiencies and the '
          'features you gain as you level up.',
        ),
        if (cl != null)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            children: [
              Text('Starting level', style: Theme.of(context).textTheme.titleSmall),
              NumberStepper(
                value: cl.level,
                min: 1,
                max: 20,
                onChanged: (v) => setState(() {
                  cl.level = v;
                  if (cls != null && v < cls.subclassLevel) cl.subclass = null;
                  _cantrips.clear();
                  _prepared.clear();
                }),
              ),
              if (cls != null && cl.level >= cls.subclassLevel)
                OutlinedButton.icon(
                  icon: const Icon(Icons.subdirectory_arrow_right),
                  label: Text(cl.subclass?.name ?? 'Choose a subclass'),
                  onPressed: () async {
                    final pick = await pickEntry<SubclassDef>(
                      context,
                      data: data,
                      title: '${cls.name} subclass',
                      entries: data.subclassesFor(cls.id),
                      details: describeSubclass,
                    );
                    if (pick != null) setState(() => cl.subclass = pick.ref);
                  },
                ),
            ],
          ),
        const SizedBox(height: 8),
        Expanded(
          child: EntryBrowser<ClassDef>(
            inline: true,
            selectedId: cls?.id,
            entries: data.classes,
            filters: data.classFilters,
            subtitle: _classSubtitle,
            details: describeClass,
            onPick: (e) => setState(() {
              final level = cl?.level ?? 1;
              c.classes = [ClassLevel(ref: e.ref, level: level)];
              _classSkills.clear();
              _classOption = null;
              _picked.removeWhere((k, _) => k.startsWith('class/'));
              _cantrips.clear();
              _prepared.clear();
              _assigned.updateAll((k, v) => null);
            }),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- Background

  List<String> get _bgAbilities {
    final bg = _bg;
    if (bg == null) return const [];
    return bg.abilities.isEmpty ? abilities : bg.abilities;
  }

  String? _backgroundProblem() {
    if (_bg == null) return 'Choose a background.';
    final values = c.backgroundBonus.values.where((v) => v > 0).toList();
    final total = values.fold(0, (a, b) => a + b);
    if (total != 3 || values.any((v) => v > 2)) return 'Choose your ability score increases.';
    return null;
  }

  Widget _backgroundStep() {
    final bg = _bg;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _intro(
          'Your background is what you did before adventuring. It gives you ability score increases, '
          'an Origin feat, two skills and a tool.',
        ),
        Expanded(
          child: EntryBrowser<BackgroundDef>(
            inline: true,
            selectedId: bg?.id,
            entries: data.backgrounds,
            filters: [newestFilter(data)],
            subtitle: (e) => e.feat,
            details: describeBackground,
            onPick: (e) => setState(() {
              applyBackground(c, data, _bg, e);
              _plusOneEach = false;
              _classSkills.removeAll(e.skills);
              _backgroundOption = null;
              _picked.removeWhere((k, _) => k.startsWith('bg/'));
              if (e.abilities.isEmpty) c.backgroundBonus = {};
              _suggestBonus(e);
            }),
          ),
        ),
        if (bg != null) _bonusPanel(bg),
      ],
    );
  }

  /// Puts +2 on the class's main ability and +1 on Constitution (or the
  /// next listed ability) when the background allows it.
  void _suggestBonus(BackgroundDef bg) {
    final text = _class?.primaryAbility.toLowerCase() ?? '';
    final main = bg.abilities.where((a) => text.contains(abilityNames[a]!.toLowerCase())).firstOrNull;
    if (main == null) return;
    final second = bg.abilities.contains('con') && main != 'con' ? 'con' : bg.abilities.firstWhere((a) => a != main);
    c.backgroundBonus = {main: 2, second: 1};
  }

  Widget _bonusPanel(BackgroundDef bg) {
    final opts = _bgAbilities;
    final t = Theme.of(context).textTheme;
    String? withBonus(int n) {
      for (final e in c.backgroundBonus.entries) {
        if (e.value == n) return e.key;
      }
      return null;
    }

    Widget pick(String label, int bonus, String? other) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label),
        const SizedBox(width: 8),
        DropdownButton<String>(
          value: withBonus(bonus),
          hint: const Text('Ability'),
          items: [
            for (final a in opts)
              if (a != other) DropdownMenuItem(value: a, child: Text(abilityNames[a] ?? a)),
          ],
          onChanged: (a) => setState(() {
            c.backgroundBonus.removeWhere((k, v) => v == bonus);
            if (a != null) c.backgroundBonus[a] = bonus;
          }),
        ),
      ],
    );

    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Ability score increases', style: t.titleSmall),
            if (bg.abilities.isEmpty)
              Text(
                'This background is from an older book. Under the 2024 rules you choose the increases here.',
                style: t.bodySmall,
              ),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('+2 and +1')),
                ButtonSegment(value: true, label: Text('+1 to three')),
              ],
              selected: {_plusOneEach},
              onSelectionChanged: (v) => setState(() {
                _plusOneEach = v.first;
                c.backgroundBonus = {};
                if (_plusOneEach && opts.length == 3) {
                  for (final a in opts) {
                    c.backgroundBonus[a] = 1;
                  }
                }
              }),
            ),
            const SizedBox(height: 8),
            if (!_plusOneEach)
              Wrap(spacing: 24, runSpacing: 8, children: [pick('+2', 2, withBonus(1)), pick('+1', 1, withBonus(2))])
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final a in opts)
                    FilterChip(
                      label: Text(abilityNames[a] ?? a),
                      selected: (c.backgroundBonus[a] ?? 0) > 0,
                      onSelected: opts.length == 3
                          ? null
                          : (on) => setState(() {
                              if (on && c.backgroundBonus.length < 3) {
                                c.backgroundBonus[a] = 1;
                              } else {
                                c.backgroundBonus.remove(a);
                              }
                            }),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- Species

  Widget _speciesStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _intro(
        'Your species sets your size, speed and special traits. Under the 2024 rules it does not '
        'change your ability scores.',
      ),
      Expanded(
        child: EntryBrowser<SpeciesDef>(
          inline: true,
          selectedId: c.species?.id,
          entries: data.species,
          filters: [newestFilter(data)],
          subtitle: (e) => '${e.size}, ${e.speed} ft',
          details: describeSpecies,
          onPick: (e) => setState(() => c.species = e.ref),
        ),
      ),
    ],
  );

  // ---------------------------------------------------------------- Abilities

  int get _pointsSpent => abilities.fold(0, (t, a) => t + (pointBuyCost[c.baseScores[a] ?? 8] ?? 99));

  String? _abilityProblem() => switch (_method) {
    _Method.standard => _assigned.values.any((v) => v == null) ? 'Assign all six numbers.' : null,
    _Method.pointBuy => _pointsSpent > pointBuyBudget ? 'You have spent more than $pointBuyBudget points.' : null,
    _Method.manual => null,
  };

  void _setMethod(_Method m) => setState(() {
    _method = m;
    _assigned.updateAll((k, v) => null);
    for (final a in abilities) {
      c.baseScores[a] = m == _Method.pointBuy ? 8 : 10;
    }
  });

  /// Puts the highest numbers in the class's primary abilities, then
  /// Constitution and Dexterity.
  void _suggestArray() {
    final primary = <String>[];
    final text = _class?.primaryAbility.toLowerCase() ?? '';
    for (final a in abilities) {
      if (text.contains(abilityNames[a]!.toLowerCase())) primary.add(a);
    }
    final order = <String>[...primary];
    for (final a in ['con', 'dex', 'wis', 'cha', 'int', 'str']) {
      if (!order.contains(a)) order.add(a);
    }
    setState(() {
      for (var i = 0; i < order.length; i++) {
        _assigned[order[i]] = standardArray[i];
        c.baseScores[order[i]] = standardArray[i];
      }
    });
  }

  Widget _abilityStep() {
    final t = Theme.of(context).textTheme;
    final used = _assigned.values.whereType<int>().toList();
    Widget row(String a) {
      final Widget control = switch (_method) {
        _Method.standard => DropdownButton<int>(
          value: _assigned[a],
          hint: const Text('—'),
          items: [
            for (final v in standardArray)
              if (!used.contains(v) || _assigned[a] == v) DropdownMenuItem(value: v, child: Text('$v')),
          ],
          onChanged: (v) => setState(() {
            _assigned[a] = v;
            c.baseScores[a] = v ?? 10;
          }),
        ),
        _Method.pointBuy => NumberStepper(
          value: c.baseScores[a] ?? 8,
          min: 8,
          max: 15,
          onChanged: (v) => setState(() => c.baseScores[a] = v),
        ),
        _Method.manual => NumberStepper(
          value: c.baseScores[a] ?? 10,
          min: 3,
          max: 20,
          onChanged: (v) => setState(() => c.baseScores[a] = v),
        ),
      };
      final bonus = c.backgroundBonus[a] ?? 0;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(abilityNames[a]!, overflow: TextOverflow.ellipsis)),
            SizedBox(
              width: 130,
              child: Align(alignment: Alignment.centerLeft, child: control),
            ),
            SizedBox(width: 32, child: Text(bonus == 0 ? '' : '+$bonus')),
            SizedBox(
              width: 76,
              child: Text('= ${c.score(a)} (${signed(c.mod(a))})', style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
    }

    return ListView(
      children: [
        _intro(
          'Generate your six ability scores. Your background increases are added on top.'
          '${_class != null ? ' ${_class!.name}s rely most on ${_class!.primaryAbility}.' : ''}',
        ),
        SegmentedButton<_Method>(
          segments: const [
            ButtonSegment(value: _Method.standard, label: Text('Standard array')),
            ButtonSegment(value: _Method.pointBuy, label: Text('Point buy')),
            ButtonSegment(value: _Method.manual, label: Text('Rolled / manual')),
          ],
          selected: {_method},
          onSelectionChanged: (v) => _setMethod(v.first),
        ),
        const SizedBox(height: 12),
        Text(switch (_method) {
          _Method.standard => 'Assign 15, 14, 13, 12, 10 and 8, one to each ability.',
          _Method.pointBuy =>
            'Each score starts at 8. You have $pointBuyBudget points: ${pointBuyBudget - _pointsSpent} left. '
                'Scores 14 and 15 cost 2 points per step.',
          _Method.manual => 'Roll 4d6 six times, drop the lowest die each time, and enter the totals.',
        }, style: t.bodyMedium),
        if (_method == _Method.standard && _class != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.auto_fix_high_outlined),
              label: Text('Suggest for a ${_class!.name}'),
              onPressed: _suggestArray,
            ),
          ),
        const SizedBox(height: 8),
        for (final a in abilities) row(a),
      ],
    );
  }

  // ---------------------------------------------------------------- Skills

  int get _skillCount => _class?.skillChoices.count ?? 0;
  List<String> get _skillOptions => _class?.skillChoices.from ?? const [];

  String? _skillsProblem() {
    final available = _skillOptions.where((s) => !(_bg?.skills.contains(s) ?? false)).length;
    final need = _skillCount < available ? _skillCount : available;
    return _classSkills.length < need ? 'Choose ${need - _classSkills.length} more skill(s).' : null;
  }

  Widget _skillsStep() {
    final bgSkills = _bg?.skills ?? const [];
    final full = _classSkills.length >= _skillCount;
    return ListView(
      children: [
        _intro(
          'Your background gives you two skills. Your class lets you choose $_skillCount more '
          '(${_classSkills.length} chosen).',
        ),
        for (final s in bgSkills)
          CheckboxListTile(
            dense: true,
            value: true,
            onChanged: null,
            title: Text(titleCase(s)),
            subtitle: Text('From ${_bg!.name} · ${abilityNames[skills[s]] ?? ''}'),
          ),
        const Divider(),
        for (final s in _skillOptions)
          if (!bgSkills.contains(s))
            CheckboxListTile(
              dense: true,
              value: _classSkills.contains(s),
              onChanged: !_classSkills.contains(s) && full
                  ? null
                  : (v) => setState(() => v == true ? _classSkills.add(s) : _classSkills.remove(s)),
              title: Text(titleCase(s)),
              subtitle: Text(abilityNames[skills[s]] ?? ''),
            ),
      ],
    );
  }

  // ---------------------------------------------------------------- Equipment

  /// Items picked for "of your choice" entries, keyed by group, option and index.
  final Map<String, ItemDef> _picked = {};

  String get _classEquipment => _class?.startingEquipment ?? '';
  String get _bgEquipment => _bg?.equipment ?? '';

  EquipmentOption? _selected(String text, String? letter) {
    if (letter == null) return null;
    for (final o in parseEquipment(text, data)) {
      if (o.letter == letter) return o;
    }
    return null;
  }

  String? _equipmentProblem() {
    for (final (group, text, letter) in [
      ('class', _classEquipment, _classOption),
      ('bg', _bgEquipment, _backgroundOption),
    ]) {
      final o = _selected(text, letter);
      if (o == null) continue;
      for (var i = 0; i < o.choices.length; i++) {
        if (_picked['$group/${o.letter}/$i'] == null) return 'Choose: ${o.choices[i].label}.';
      }
    }
    return null;
  }

  Widget _optionGroup(String group, String title, String text, String? selected, ValueChanged<String> onSelect) {
    final options = parseEquipment(text, data);
    if (options.isEmpty) return const SizedBox.shrink();
    return Section(
      title: title,
      child: RadioGroup<String>(
        groupValue: selected,
        onChanged: (v) {
          if (v != null) onSelect(v);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final o in options) ...[
              RadioListTile<String>(
                value: o.letter,
                title: Text(options.length > 1 ? 'Option ${o.letter}' : 'Starting equipment'),
                subtitle: Text(o.text),
              ),
              if (o.letter == selected)
                for (var i = 0; i < o.choices.length; i++) _choiceButton('$group/${o.letter}/$i', o.choices[i]),
            ],
          ],
        ),
      ),
    );
  }

  Widget _choiceButton(String key, ItemChoice choice) {
    final picked = _picked[key];
    final options = choice.options(data);
    return Padding(
      padding: const EdgeInsets.only(left: 56, bottom: 8),
      child: Row(
        children: [
          Flexible(child: Text('${choice.quantity > 1 ? '${choice.quantity} × ' : ''}${choice.label}:')),
          const SizedBox(width: 12),
          options.isEmpty
              ? const Text('none in your game data')
              : picked == null
              ? FilledButton.tonal(onPressed: () => _pickChoice(key, choice, options), child: const Text('Choose…'))
              : OutlinedButton.icon(
                  icon: const Icon(Icons.check),
                  label: Text(picked.name),
                  onPressed: () => _pickChoice(key, choice, options),
                ),
        ],
      ),
    );
  }

  Future<void> _pickChoice(String key, ItemChoice choice, List<ItemDef> options) async {
    final pick = await pickEntry<ItemDef>(
      context,
      title: choice.label,
      entries: options,
      subtitle: itemLine,
      details: describeItem,
    );
    if (pick != null) setState(() => _picked[key] = pick);
  }

  Widget _equipmentStep() {
    final cls = _class, bg = _bg;
    return ListView(
      children: [
        _intro(
          'Pick a starting package from your class and from your background. Packages that are only gold '
          'let you buy your own gear later. Where a package lets you choose an item, pick it below the option. '
          'You can also skip this and fill in the Inventory tab yourself.',
        ),
        if (cls != null && _classEquipment.isNotEmpty)
          _optionGroup(
            'class',
            '${cls.name} equipment',
            _classEquipment,
            _classOption,
            (v) => setState(() => _classOption = v),
          ),
        if (bg != null && _bgEquipment.isNotEmpty)
          _optionGroup(
            'bg',
            '${bg.name} equipment',
            _bgEquipment,
            _backgroundOption,
            (v) => setState(() => _backgroundOption = v),
          ),
      ],
    );
  }

  void _applyEquipment() {
    for (final (group, text, letter) in [
      ('class', _classEquipment, _classOption),
      ('bg', _bgEquipment, _backgroundOption),
    ]) {
      final o = _selected(text, letter);
      if (o == null) continue;
      c.inventory.addAll(o.items);
      o.coins.forEach((k, v) => c.currency[k] = (c.currency[k] ?? 0) + v);
      for (var i = 0; i < o.choices.length; i++) {
        final def = _picked['$group/${o.letter}/$i'];
        if (def == null) continue;
        c.inventory.add(
          InventoryItem(
            name: def.name,
            ref: def.ref,
            quantity: o.choices[i].quantity,
            equipped: def.weapon != null || def.armor != null,
          ),
        );
      }
    }
  }

  // ---------------------------------------------------------------- Spells

  int _tableNumber(String contains) {
    final cls = _class;
    if (cls == null || c.classes.isEmpty) return 0;
    for (final col in cls.table.keys) {
      if (col.toLowerCase().contains(contains)) {
        return int.tryParse(cls.tableValue(col, c.classes.first.level) ?? '') ?? 0;
      }
    }
    return 0;
  }

  int get _cantripCount => _tableNumber('cantrip');
  int get _preparedCount => _tableNumber('prepared');

  int get _maxSpellLevel {
    final s = _stats;
    var max = 0;
    for (var i = 0; i < 9; i++) {
      if (s.slots[i] > 0) max = i + 1;
    }
    final (_, pactLevel) = s.pact;
    return pactLevel > max ? pactLevel : max;
  }

  Widget _spellsStep() {
    final cls = _class!;
    final name = cls.name.toLowerCase();
    final list = data.spells
        .where((s) => !data.isSuperseded(s) && s.classes.any((n) => n.toLowerCase() == name))
        .toList();
    final cantrips = list.where((s) => s.level == 0).toList();
    final leveled = list.where((s) => s.level > 0 && s.level <= _maxSpellLevel).toList()
      ..sort((a, b) => a.level != b.level ? a.level.compareTo(b.level) : a.name.compareTo(b.name));

    Widget group(String title, List<SpellDef> spells, Set<String> chosen, int max) => Section(
      title: '$title · ${chosen.length} of $max',
      child: spells.isEmpty
          ? const Text('No spells for this class in your game data.')
          : Column(
              children: [
                for (final s in spells)
                  CheckboxListTile(
                    dense: true,
                    value: chosen.contains(s.id),
                    onChanged: !chosen.contains(s.id) && chosen.length >= max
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
          'Choose the spells you know at level ${c.classes.first.level}. You can change them later on the '
          'Spells tab. Spells from your subclass or feats can be added there too.',
        ),
        if (_cantripCount > 0) group('Cantrips', cantrips, _cantrips, _cantripCount),
        if (_preparedCount > 0) group('Prepared spells', leveled, _prepared, _preparedCount),
      ],
    );
  }

  // ---------------------------------------------------------------- Details

  static const _alignments = [
    'Lawful Good', 'Neutral Good', 'Chaotic Good', //
    'Lawful Neutral', 'Neutral', 'Chaotic Neutral',
    'Lawful Evil', 'Neutral Evil', 'Chaotic Evil', 'Unaligned',
  ];

  Widget _detailsStep() {
    final s = _stats;
    final t = Theme.of(context).textTheme;
    return ListView(
      children: [
        _intro('Name your character and check the summary. Everything can be changed later on the sheet.'),
        SyncedTextField(label: 'Character name', value: c.name, onChanged: (v) => setState(() => c.name = v)),
        const SizedBox(height: 12),
        SyncedTextField(label: 'Player', value: c.playerName, onChanged: (v) => c.playerName = v),
        const SizedBox(height: 12),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            const Text('Alignment'),
            DropdownButton<String>(
              value: c.alignment.isEmpty ? null : c.alignment,
              hint: const Text('Choose'),
              items: [for (final a in _alignments) DropdownMenuItem(value: a, child: Text(a))],
              onChanged: (v) => setState(() => c.alignment = v ?? ''),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SyncedTextField(label: 'Languages', value: c.languages, onChanged: (v) => c.languages = v),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('You know Common plus two more standard languages of your choice.', style: t.bodySmall),
        ),
        const SizedBox(height: 16),
        Section(
          title: 'Summary',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(c.summary.isEmpty ? '—' : '${c.summary}, ${_bg?.name ?? ''} background', style: t.titleMedium),
              const SizedBox(height: 8),
              Text(abilities.map((a) => '${a.toUpperCase()} ${c.score(a)}').join('   ')),
              const SizedBox(height: 8),
              Text(
                'Hit Points ${s.maxHp} · Armor Class ${s.armorClass} (before equipment) · Speed ${s.speed} ft · '
                'Proficiency ${signed(c.proficiency)}',
              ),
              const SizedBox(height: 8),
              Text('Skills: ${{...c.skillProficiencies, ..._classSkills}.map(titleCase).join(', ')}'),
              if (c.feats.isNotEmpty) Text('Feats: ${c.feats.map((f) => f.name).join(', ')}'),
              if (_cantrips.isNotEmpty || _prepared.isNotEmpty)
                Text('Spells: ${_cantrips.length} cantrips, ${_prepared.length} prepared'),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- Finish

  void _finish() {
    final state = AppScope.of(context);
    if (c.name.trim().isEmpty) c.name = 'Unnamed';
    for (final sk in _classSkills) {
      if (!c.skillProficiencies.contains(sk)) c.skillProficiencies.add(sk);
    }
    _applyEquipment();
    for (final id in [..._cantrips, ..._prepared]) {
      final s = data.spellById(id);
      if (s != null) c.spells.add(KnownSpell(ref: s.ref, level: s.level, prepared: s.level > 0));
    }
    c.currentHp = _stats.maxHp;
    c.createdAt = DateTime.now();
    state.addCharacter(c);
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => SheetScreen(characterId: c.id)));
  }

  Widget _intro(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
  );

  Future<bool> _confirmLeave() async {
    if (_class == null && _bg == null && c.species == null) return true;
    return confirm(context, 'Discard this character?', 'Your choices so far will be lost.', action: 'Discard');
  }

  @override
  Widget build(BuildContext context) {
    final steps = _steps;
    if (_step >= steps.length) _step = steps.length - 1;
    final (title, body, problemOf) = steps[_step];
    final problem = problemOf();
    final last = _step == steps.length - 1;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await _confirmLeave()) nav.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('New character · $title'),
          actions: [
            TextButton(
              onPressed: () async {
                final nav = Navigator.of(context);
                final state = AppScope.of(context);
                if (!await _confirmLeave()) return;
                final blank = state.createCharacter();
                nav.pushReplacement(
                  MaterialPageRoute<void>(builder: (_) => SheetScreen(characterId: blank.id, initialTab: 1)),
                );
              },
              child: const Text('Use a blank sheet instead'),
            ),
          ],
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
                        // Earlier steps can always be revisited; later ones once
                        // everything before them is complete.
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
            constraints: const BoxConstraints(maxWidth: 1200),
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
                  child: Text(last ? 'Create character' : 'Next'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
