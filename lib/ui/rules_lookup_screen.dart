import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../data/compendium.dart';
import 'describe.dart';
import 'widgets.dart';

/// One searchable list over all rules the app knows: rules text, conditions
/// and actions, plus spells, classes and their features, species,
/// backgrounds, feats and items, from the SRD and anything imported.
class RulesLookupScreen extends StatefulWidget {
  const RulesLookupScreen({super.key});

  @override
  State<RulesLookupScreen> createState() => _RulesLookupScreenState();
}

/// A lookup row: the entry, what kind it is, a subtitle and the full text.
class _Hit extends Entry {
  final Entry entry;
  final String kind;
  final String sub;
  final String text;
  _Hit(this.entry, this.kind, this.sub, this.text);
  @override
  String get id => '$kind|${entry.id}';
  @override
  String get name => entry.name;
  @override
  String get source => entry.source;
}

class _RulesLookupScreenState extends State<RulesLookupScreen> {
  String? _kind; // null = everything

  static const _kinds = [
    'Rules',
    'Conditions',
    'Actions',
    'Spells',
    'Class features',
    'Classes',
    'Subclasses',
    'Species',
    'Backgrounds',
    'Feats',
    'Items',
  ];

  List<_Hit> _hits(Compendium data) {
    String ruleKind(RuleDef r) => switch (r.category) {
      'Condition' || 'Disease' || 'Status' => 'Conditions',
      'Action' => 'Actions',
      _ => 'Rules',
    };
    final subclasses = <String, (ClassDef, SubclassDef)>{};
    for (final c in data.classes) {
      for (final s in data.subclassesFor(c.id)) {
        subclasses.putIfAbsent(s.id, () => (c, s));
      }
    }
    return [
      for (final r in data.rules) _Hit(r, ruleKind(r), r.category, r.text),
      for (final s in data.spells) _Hit(s, 'Spells', spellLine(s), describeSpell(s)),
      for (final c in data.classes) ...[
        _Hit(c, 'Classes', 'Class · d${c.hitDie}', describeClass(c)),
        for (final f in c.features)
          _Hit(
            RuleDef(id: '${c.id}|${f.name.toLowerCase()}', name: f.name, source: c.source, category: ''),
            'Class features',
            '${c.name} ${f.levels.join(', ')}',
            f.text,
          ),
      ],
      for (final (c, s) in subclasses.values) ...[
        _Hit(s, 'Subclasses', '${c.name} subclass', describeSubclass(s)),
        for (final f in s.features)
          _Hit(
            RuleDef(id: '${s.id}|${f.name.toLowerCase()}', name: f.name, source: s.source, category: ''),
            'Class features',
            '${s.name} ${f.level}',
            f.text,
          ),
      ],
      for (final s in data.species) _Hit(s, 'Species', '${s.size}, ${s.speed} ft', describeSpecies(s)),
      for (final b in data.backgrounds) _Hit(b, 'Backgrounds', b.feat, describeBackground(b)),
      for (final f in data.feats) _Hit(f, 'Feats', f.category, describeFeat(f)),
      for (final i in data.items) _Hit(i, 'Items', itemLine(i), describeItem(i)),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  Widget build(BuildContext context) {
    final data = AppScope.of(context).data;
    final all = _hits(data);
    final shown = _kind == null ? all : all.where((h) => h.kind == _kind).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Rules lookup')),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final k in [null, ..._kinds])
                    if (k == null || all.any((h) => h.kind == k))
                      Padding(
                        padding: const EdgeInsets.only(right: 6, bottom: 8),
                        child: ChoiceChip(
                          label: Text(k ?? 'Everything'),
                          selected: _kind == k,
                          onSelected: (_) => setState(() => _kind = k),
                        ),
                      ),
                ],
              ),
            ),
            Expanded(
              child: EntryBrowser<_Hit>(
                // A new list per type, so the search and selection start fresh.
                key: ValueKey(_kind),
                inline: true,
                entries: shown,
                filters: [('Hide versions replaced by 2024 rules', (h) => !data.isSuperseded(h.entry))],
                subtitle: (h) => _kind == null ? '${h.kind} · ${h.sub}' : h.sub,
                details: (h) => h.text.isEmpty ? 'No description available.' : h.text,
                // Wide screens show the text beside the list; on a phone, open it.
                onPick: (h) {
                  if (MediaQuery.sizeOf(context).width < 800) {
                    showDetails(context, h.name, '${h.kind} · ${h.sub} · ${h.source}', h.text);
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
