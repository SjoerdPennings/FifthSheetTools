import '../data/compendium.dart';
import 'describe.dart';

final _cache = Expando<BookDef>();

/// The bundled SRD 5.2.1 as a readable book, put together from its rules,
/// classes, origins, feats, equipment and spells. Shown in Books while no
/// book text has been imported.
BookDef srdBook(SourcePack srd) => _cache[srd] ??= _build(srd);

BookDef _build(SourcePack srd) {
  List<RuleDef> rules(String category) => srd.rules.where((r) => r.category == category).toList();
  List<(String, String)> ruleSections(List<String> categories) => [
    for (final c in categories)
      for (final r in rules(c)) (r.name, r.text),
  ];
  String spellText(SpellDef s) => '${spellLine(s)}\n\n${describeSpell(s)}';
  int byName(Entry a, Entry b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());

  final classes = [...srd.classes.where((c) => !c.subclassOnly)]..sort(byName);
  final spells = [...srd.spells]..sort(byName);
  final letters = <String, List<SpellDef>>{};
  for (final s in spells) {
    (letters[s.name.substring(0, 1).toUpperCase()] ??= []).add(s);
  }
  final itemCategories = <String, List<ItemDef>>{};
  for (final i in [...srd.items]..sort(byName)) {
    (itemCategories[i.category.isEmpty ? 'Other' : i.category] ??= []).add(i);
  }

  final chapters = <BookChapter>[
    BookChapter('About this book', [('', '**System Reference Document 5.2.1**\n\n${srd.info.attribution}')]),
    BookChapter(
      'Playing the Game',
      ruleSections([
        'Rules: The Six Abilities',
        'Rules: D20 Tests',
        'Rules: Proficiency',
        'Rules: Social Interaction',
        'Rules: Exploration',
        'Rules: Combat',
        'Rules: Damage And Healing',
      ]),
    ),
    BookChapter('Character Creation', ruleSections(['Rules: Create Your Character', 'Rules: Multiclassing'])),
    BookChapter('Classes', [
      for (final c in classes) ...[
        (c.name, describeClass(c)),
        for (final s in c.subclasses) ('${c.name}: ${s.name}', describeSubclass(s)),
      ],
    ]),
    BookChapter('Character Origins', [
      for (final b in [...srd.backgrounds]..sort(byName)) ('Background: ${b.name}', describeBackground(b)),
      for (final s in [...srd.species]..sort(byName)) ('Species: ${s.name}', describeSpecies(s)),
    ]),
    BookChapter('Feats', [
      for (final f in [...srd.feats]..sort(byName)) (f.name, describeFeat(f)),
    ]),
    BookChapter('Equipment', [
      for (final MapEntry(key: category, value: items) in itemCategories.entries)
        (category, items.map((i) => '**${i.name}** (${itemLine(i)})\n\n${describeItem(i)}').join('\n\n')),
    ]),
    BookChapter('Spells', [
      for (final MapEntry(key: letter, value: list) in letters.entries)
        (letter, list.map((s) => '**${s.name}**\n\n${spellText(s)}').join('\n\n')),
    ]),
    BookChapter('Conditions', [for (final r in rules('Condition')) (r.name, r.text)]),
  ];
  return BookDef(
    id: 'srd5.2|book',
    name: 'System Reference Document 5.2.1',
    source: 'SRD 5.2.1',
    chapters: [
      for (final c in chapters)
        if (c.sections.isNotEmpty) c,
    ],
  );
}
