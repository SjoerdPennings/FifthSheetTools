import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models/character.dart';
import '../models/rules.dart';
import 'describe.dart';
import 'sheet_screen.dart' show Edit;
import 'widgets.dart';

const _abilityHelp = {
  'str': 'Lifting, climbing, hitting hard',
  'dex': 'Agility, aim, sneaking, dodging',
  'con': 'Toughness and stamina',
  'int': 'Memory, reasoning, knowledge',
  'wis': 'Awareness, instinct, willpower',
  'cha': 'Charm, confidence, force of personality',
};

const _skillHelp = {
  'acrobatics': 'keep your balance, tumble, flip',
  'animal handling': 'calm or control animals',
  'arcana': 'know about magic',
  'athletics': 'climb, jump, swim, grapple',
  'deception': 'lie convincingly',
  'history': 'recall past events and lore',
  'insight': 'tell if someone is lying',
  'intimidation': 'scare or threaten',
  'investigation': 'search for clues, work things out',
  'medicine': 'treat wounds, diagnose',
  'nature': 'know about plants, animals, weather',
  'perception': 'notice things around you',
  'performance': 'entertain an audience',
  'persuasion': 'convince people politely',
  'religion': 'know about gods and rites',
  'sleight of hand': 'pick pockets, hide small things',
  'stealth': 'move without being seen or heard',
  'survival': 'track, hunt, find your way',
};

/// The first sentence of some rules text, without markdown, for a short summary.
String firstSentence(String text, [int maxLength = 170]) {
  final plain = text
      .replaceAll('**', '')
      .split('\n')
      .where((l) => l.trim().isNotEmpty && !l.trim().startsWith('|'))
      .join(' ')
      .replaceFirst(RegExp(r'^- '), '')
      .trim();
  final m = RegExp(r'^(.+?[.!?])(\s|$)').firstMatch(plain);
  var s = m?[1] ?? plain;
  if (s.length > maxLength) s = '${s.substring(0, maxLength).trimRight()}…';
  return s;
}

/// A one-page character sheet for people new to D&D: fewer numbers, each
/// with a short explanation of what it is for and what to roll.
class SimpleSheet extends StatelessWidget {
  final Character c;
  final CharacterStats s;
  final Edit edit;
  final VoidCallback onEditChoices;
  const SimpleSheet({super.key, required this.c, required this.s, required this.edit, required this.onEditChoices});

  Widget _card(BuildContext context, String title, IconData icon, List<Widget> children) => Card(
    margin: const EdgeInsets.symmetric(vertical: 6),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );

  Widget _hint(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );

  // ---------------------------------------------------------------- Who

  Widget _who(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final data = AppScope.of(context).data;
    final cls = c.classes
        .map((cl) => '${cl.ref.name}${cl.subclass != null ? ' (${cl.subclass!.name})' : ''}')
        .join(' / ');
    final bg = data.backgroundById(c.background?.id)?.name ?? c.background?.name;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(c.name.isEmpty ? 'Unnamed' : c.name, style: t.headlineMedium),
            Text(
              [
                if (c.totalLevel > 0) 'Level ${c.totalLevel}',
                if (c.species != null) c.species!.name,
                if (cls.isNotEmpty) cls,
              ].join(' '),
              style: t.titleMedium,
            ),
            if (bg != null) Text('Before adventuring: $bg', style: t.bodyMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                  avatar: const Icon(Icons.star_outline),
                  label: Text(c.heroicInspiration ? 'Inspired!' : 'Not inspired'),
                  selected: c.heroicInspiration,
                  tooltip: 'Heroic Inspiration: spend it to reroll any die. Your DM gives it for great play.',
                  onSelected: (v) => edit(() => c.heroicInspiration = v),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Change choices'),
                  onPressed: onEditChoices,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- Health

  Widget _health(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final max = s.maxHp;
    Future<void> change(String title, void Function(int n) apply) async {
      final n = await askNumber(context, null, title: title);
      if (n != null && n > 0) edit(() => apply(n));
    }

    final scheme = Theme.of(context).colorScheme;
    final ratio = max == 0 ? 0.0 : (c.currentHp / max).clamp(0.0, 1.0);
    return _card(context, 'Health', Icons.favorite_outline, [
      Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text('${c.currentHp}', style: t.displayMedium),
          Text(' of $max Hit Points', style: t.titleMedium),
          if (c.tempHp > 0) Text('  (+${c.tempHp} extra)', style: t.titleMedium),
        ],
      ),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(
          value: ratio,
          minHeight: 12,
          color: ratio > 0.5 ? scheme.primary : scheme.error,
          backgroundColor: scheme.surfaceContainerHighest,
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.tonalIcon(
            icon: const Icon(Icons.heart_broken_outlined),
            label: const Text('I took damage'),
            onPressed: () => change('How much damage?', (n) {
              final fromTemp = n < c.tempHp ? n : c.tempHp;
              c.tempHp -= fromTemp;
              c.currentHp = (c.currentHp - (n - fromTemp)).clamp(0, max);
            }),
          ),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.healing_outlined),
            label: const Text('I was healed'),
            onPressed: () => change('How many Hit Points?', (n) {
              c.currentHp = (c.currentHp + n).clamp(0, max);
              c.deathSuccesses = 0;
              c.deathFailures = 0;
            }),
          ),
        ],
      ),
      _hint(context, 'Hit Points show how much harm you can take. At 0 you fall unconscious. Resting brings them back.'),
      if (c.currentHp == 0 && max > 0) ...[
        const Divider(height: 24),
        Text('You are down! Each turn, roll a d20: 10 or more is a success, 9 or less a failure.', style: t.bodyMedium),
        Row(
          children: [
            const SizedBox(width: 90, child: Text('Successes')),
            for (var i = 0; i < 3; i++)
              IconButton(
                icon: Icon(i < c.deathSuccesses ? Icons.check_circle : Icons.circle_outlined, color: scheme.primary),
                onPressed: () => edit(() => c.deathSuccesses = i < c.deathSuccesses ? i : i + 1),
              ),
          ],
        ),
        Row(
          children: [
            const SizedBox(width: 90, child: Text('Failures')),
            for (var i = 0; i < 3; i++)
              IconButton(
                icon: Icon(i < c.deathFailures ? Icons.cancel : Icons.circle_outlined, color: scheme.error),
                onPressed: () => edit(() => c.deathFailures = i < c.deathFailures ? i : i + 1),
              ),
          ],
        ),
        _hint(context, 'Three successes and you stabilise. Three failures and your character dies.'),
      ],
    ]);
  }

  // ---------------------------------------------------------------- Fight

  Widget _stat(BuildContext context, String value, String label, String help) {
    final t = Theme.of(context).textTheme;
    return SizedBox(
      width: 200,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: t.headlineMedium),
          Text(label, style: t.titleSmall),
          Text(help, style: t.bodySmall),
        ],
      ),
    );
  }

  Widget _fight(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final str = c.mod('str');
    return _card(context, 'In a fight', Icons.shield_outlined, [
      Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          _stat(context, '${s.armorClass}', 'Armor Class', 'Enemies must roll this or higher to hit you.'),
          _stat(context, '${s.speed} ft', 'Speed', 'How far you can move on your turn.'),
          _stat(context, signed(s.initiative), 'Initiative', 'Add to a d20 when a fight starts to see who goes first.'),
        ],
      ),
      const Divider(height: 28),
      Text('Attacks', style: t.titleMedium),
      const SizedBox(height: 4),
      for (final a in s.attacks)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '${a.name}: ', style: const TextStyle(fontWeight: FontWeight.bold)),
                TextSpan(text: 'roll d20 ${a.toHit} to hit. '),
                if (a.damage.isNotEmpty) TextSpan(text: 'On a hit, deal ${a.damage} damage.'),
              ],
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'Unarmed Strike: ', style: TextStyle(fontWeight: FontWeight.bold)),
              TextSpan(
                text: 'roll d20 ${signed(str + c.proficiency)} to hit. On a hit, deal ${1 + str < 1 ? 1 : 1 + str} '
                    'Bludgeoning damage.',
              ),
            ],
          ),
        ),
      ),
      _hint(context, 'If your roll plus the bonus equals or beats the target\'s Armor Class, you hit.'),
    ]);
  }

  // ---------------------------------------------------------------- Abilities & skills

  Widget _abilities(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return _card(context, 'Your abilities', Icons.fitness_center_outlined, [
      Text(
        'For most things you try, the DM asks for a check: roll a d20 and add the number for that ability.',
        style: t.bodyMedium,
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final a in abilities)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => showDetails(
                context,
                abilityNames[a]!,
                'Score ${c.score(a)}',
                '**${abilityNames[a]} check:** roll d20 ${signed(c.mod(a))}\n\n'
                    '**${abilityNames[a]} saving throw** (to resist something): roll d20 ${signed(s.save(a))}'
                    '${s.saveProficiencies.contains(a) ? ' (you are trained in this save)' : ''}\n\n'
                    '${_abilityHelp[a]}.',
              ),
              child: Container(
                width: 150,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(abilityNames[a]!, style: t.titleSmall),
                    Text(signed(c.mod(a)), style: t.headlineMedium),
                    Text(_abilityHelp[a]!, style: t.bodySmall, maxLines: 2),
                  ],
                ),
              ),
            ),
        ],
      ),
    ]);
  }

  Widget _skills(BuildContext context) {
    final trained = [
      for (final sk in skills.keys)
        if (c.skillProficiencies.contains(sk)) sk,
    ];
    Widget row(String sk) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text('d20 ${signed(s.skill(sk))}', style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: titleCase(sk) + (c.expertise.contains(sk) ? ' (expert)' : ''),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: ': ${_skillHelp[sk]}'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return _card(context, 'What you\'re good at', Icons.psychology_outlined, [
      if (trained.isEmpty) const Text('You have no trained skills yet.') else for (final sk in trained) row(sk),
      _hint(context, 'When the DM asks for a check with one of these skills, roll a d20 and add the number.'),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text('All other skills'),
        children: [
          for (final sk in skills.keys)
            if (!trained.contains(sk)) row(sk),
        ],
      ),
    ]);
  }

  // ---------------------------------------------------------------- Spells

  Widget _spells(BuildContext context) {
    final data = AppScope.of(context).data;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final slots = s.slots;
    final (pactCount, pactLevel) = s.pact;
    final known = [...c.spells]
      ..sort((a, b) => a.level != b.level ? a.level.compareTo(b.level) : a.ref.name.compareTo(b.ref.name));
    final ready = known.where((k) => k.level == 0 || k.prepared).toList();

    Widget pips(int total, int used, void Function(int) set) => Wrap(
      children: [
        for (var i = 0; i < total; i++)
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: i < used ? 'Used' : 'Ready',
            icon: Icon(i < used ? Icons.radio_button_unchecked : Icons.circle, color: scheme.primary),
            onPressed: () => edit(() => set(i < used ? i : i + 1)),
          ),
      ],
    );

    return _card(context, 'Magic', Icons.auto_awesome_outlined, [
      if (s.spellAbility != null)
        Text(
          'Spell attacks: roll d20 ${signed(s.spellAttack!)}. '
          'When a spell makes someone resist, they must roll ${s.spellSaveDc} or higher.',
          style: t.bodyMedium,
        ),
      const SizedBox(height: 8),
      for (var lvl = 1; lvl <= 9; lvl++)
        if (slots[lvl - 1] > 0)
          Row(
            children: [
              SizedBox(width: 130, child: Text('Level $lvl spell slots')),
              pips(slots[lvl - 1], c.slotsUsed[lvl - 1], (v) => c.slotsUsed[lvl - 1] = v),
            ],
          ),
      if (pactCount > 0)
        Row(
          children: [
            SizedBox(width: 130, child: Text('Pact slots (level $pactLevel)')),
            pips(pactCount, c.slotsUsed[9], (v) => c.slotsUsed[9] = v),
          ],
        ),
      _hint(
        context,
        'Casting a spell of level 1 or higher uses a slot. Tap a dot to mark it used. Cantrips are free. '
        'Slots come back when you rest.',
      ),
      const Divider(height: 24),
      if (ready.isEmpty) const Text('No spells ready. Add them on the Spells tab of the full layout.'),
      for (final k in ready)
        Builder(
          builder: (context) {
            final def = data.spellById(k.ref.id);
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(child: Text(k.level == 0 ? '∞' : '${k.level}')),
              title: Text(k.ref.name),
              subtitle: Text(
                def == null
                    ? 'Not in your game data'
                    : '${def.castingTime} · ${def.range}${def.concentration ? ' · needs concentration' : ''}\n'
                          '${firstSentence(def.text)}',
              ),
              isThreeLine: def != null,
              onTap: def == null ? null : () => showDetails(context, def.name, spellLine(def), describeSpell(def)),
            );
          },
        ),
    ]);
  }

  // ---------------------------------------------------------------- Features

  Widget _features(BuildContext context) {
    final features = s.features.where((f) => f.name != 'Description' && !f.name.toLowerCase().contains('subclass'));
    return _card(context, 'Special abilities', Icons.bolt_outlined, [
      for (final f in features)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(f.name),
          subtitle: Text(firstSentence(f.text.isEmpty ? f.origin : f.text)),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          children: [MarkdownText(f.text.isEmpty ? 'No description available.' : f.text)],
        ),
      for (final (label, value) in s.classCounters)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('$label: $value', style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
    ]);
  }

  Widget _howTo(BuildContext context) => Card(
    margin: const EdgeInsets.symmetric(vertical: 6),
    child: const ExpansionTile(
      leading: Icon(Icons.help_outline),
      title: Text('How rolling works'),
      childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MarkdownText(
          '- **Roll a d20** (the 20-sided die) and add the number next to what you are doing.\n'
          '- **Meet or beat the target** to succeed. The DM sets it, or it is the enemy\'s Armor Class.\n'
          '- **Advantage**: roll two d20s and keep the higher. **Disadvantage**: keep the lower.\n'
          '- **A natural 20** on an attack is a critical hit: roll the damage dice twice.\n'
          '- **On your turn** you can move up to your Speed and take one action, such as attacking or casting a spell.\n'
          '- **Short rest** (an hour): spend Hit Dice to heal. **Long rest** (a night): get everything back.',
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _who(context),
                _health(context),
                _fight(context),
                _abilities(context),
                _skills(context),
                if (s.isCaster) _spells(context),
                _features(context),
                _howTo(context),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
