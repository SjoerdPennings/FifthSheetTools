import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models/character.dart';
import '../models/rules.dart';
import 'widgets.dart';

/// Short rest: restores Pact Magic slots and lets the character spend Hit
/// Dice to regain Hit Points (roll each die and add the Constitution modifier).
Future<void> shortRest(BuildContext context, Character c, CharacterStats s) async {
  final state = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final result = await showDialog<(int, int)>(
    context: context,
    builder: (_) => _ShortRestDialog(c: c, s: s),
  );
  if (result == null) return;
  final (dice, hp) = result;
  c.hitDiceUsed += dice;
  c.currentHp = (c.currentHp + hp).clamp(0, s.maxHp);
  c.slotsUsed[9] = 0;
  state.save(c);
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        'Short rest: ${dice == 0 ? 'no Hit Dice spent' : 'spent $dice Hit ${dice == 1 ? 'Die' : 'Dice'}, regained $hp HP'}'
        '${s.pact.$1 > 0 ? ', Pact Magic slots restored' : ''}.',
      ),
    ),
  );
}

class _ShortRestDialog extends StatefulWidget {
  final Character c;
  final CharacterStats s;
  const _ShortRestDialog({required this.c, required this.s});

  @override
  State<_ShortRestDialog> createState() => _ShortRestDialogState();
}

class _ShortRestDialogState extends State<_ShortRestDialog> {
  final _rng = Random();
  int _dice = 0;
  late final int _die = widget.s.hitDice.keys.fold(0, (a, b) => b > a ? b : a);
  final List<int> _rolls = [];
  int? _manual;

  int get _available => widget.c.totalLevel - widget.c.hitDiceUsed;
  int get _con => widget.c.mod('con');
  int get _rolledHp => _rolls.fold(0, (t, r) => t + max(0, r + _con));
  int get _hp => _manual ?? _rolledHp;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final t = Theme.of(context).textTheme;
    final pool = widget.s.hitDice.entries.map((e) => '${e.value}d${e.key}').join(' + ');
    return AlertDialog(
      title: const Text('Short rest'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('HP ${c.currentHp} / ${widget.s.maxHp} · Hit Dice left: $_available of $pool'),
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(child: Text('Hit Dice to spend')),
                NumberStepper(
                  value: _dice,
                  min: 0,
                  max: _available,
                  onChanged: (v) => setState(() {
                    _dice = v;
                    _rolls.clear();
                    _manual = null;
                  }),
                ),
              ],
            ),
            if (_dice > 0) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.casino_outlined),
                    label: Text('Roll ${_dice}d$_die ${_con >= 0 ? '+' : '−'} ${_con.abs() * _dice}'),
                    onPressed: () => setState(() {
                      _manual = null;
                      _rolls
                        ..clear()
                        ..addAll(List.generate(_dice, (_) => _rng.nextInt(_die) + 1));
                    }),
                  ),
                  TextButton(
                    onPressed: () async {
                      final v = await askNumber(context, _manual, title: 'Hit Points regained');
                      if (v != null) setState(() => _manual = max(0, v));
                    },
                    child: const Text('Enter my own roll'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_rolls.isNotEmpty && _manual == null)
                Text('Rolled ${_rolls.join(', ')} (each ${signed(_con)}) = $_rolledHp HP', style: t.bodyMedium),
              if (_manual != null) Text('Regaining $_manual HP', style: t.bodyMedium),
            ],
            const SizedBox(height: 8),
            if (widget.s.pact.$1 > 0) Text('Your Pact Magic slots are restored.', style: t.bodySmall),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _dice > 0 && _rolls.isEmpty && _manual == null ? null : () => Navigator.pop(context, (_dice, _hp)),
          child: const Text('Finish short rest'),
        ),
      ],
    );
  }
}

/// Long rest: full Hit Points, all spell slots, half the Hit Dice back.
Future<void> longRest(BuildContext context, Character c, CharacterStats s) async {
  final state = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final regain = (c.totalLevel / 2).ceil();
  final ok = await confirm(
    context,
    'Long rest',
    'You regain all Hit Points, all spell slots and up to $regain spent Hit Dice. '
        'Temporary Hit Points and death saving throws are reset.',
    action: 'Take long rest',
  );
  if (!ok) return;
  c.currentHp = s.maxHp;
  c.tempHp = 0;
  c.deathSuccesses = 0;
  c.deathFailures = 0;
  c.hitDiceUsed = (c.hitDiceUsed - regain).clamp(0, 999);
  c.slotsUsed = List.filled(10, 0);
  state.save(c);
  messenger.showSnackBar(const SnackBar(content: Text('Long rest finished. You are fully rested.')));
}
