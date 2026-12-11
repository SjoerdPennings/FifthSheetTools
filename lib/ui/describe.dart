/// Turns compendium entries into readable text for detail views.
library;

import '../data/compendium.dart';
import '../models/rules.dart';

String _abil(String a) => abilityNames[a] ?? a;

String describeClass(ClassDef c) {
  final b = StringBuffer()
    ..writeln('**Hit Die:** d${c.hitDie}')
    ..writeln()
    ..writeln('**Primary ability:** ${c.primaryAbility}')
    ..writeln()
    ..writeln('**Saving throws:** ${c.saves.map(_abil).join(', ')}')
    ..writeln()
    ..writeln('**Skills:** choose ${c.skillChoices.count} from ${c.skillChoices.from.map(titleCase).join(', ')}')
    ..writeln();
  if (c.weapons.isNotEmpty) {
    b
      ..writeln('**Weapons:** ${c.weapons}')
      ..writeln();
  }
  if (c.armor.isNotEmpty) {
    b
      ..writeln('**Armor:** ${c.armor}')
      ..writeln();
  }
  if (c.tools.isNotEmpty) {
    b
      ..writeln('**Tools:** ${c.tools}')
      ..writeln();
  }
  if (c.startingEquipment.isNotEmpty) {
    b
      ..writeln('**Starting equipment:** ${c.startingEquipment}')
      ..writeln();
  }
  if (c.casterType != 'none') {
    b
      ..writeln(
        '**Spellcasting:** ${c.casterType} caster${c.spellAbility != null ? ', ${_abil(c.spellAbility!)}' : ''}',
      )
      ..writeln();
  }
  for (final f in c.features) {
    b
      ..writeln('**${f.name}** (level ${f.levels.join(', ')})')
      ..writeln()
      ..writeln(f.text)
      ..writeln();
  }
  return b.toString();
}

String describeSubclass(SubclassDef s) =>
    s.features.map((f) => '**${f.name}** (level ${f.level})\n\n${f.text}').join('\n\n');

String describeSpecies(SpeciesDef s) {
  final b = StringBuffer()
    ..writeln('**Size:** ${s.size}  ')
    ..writeln()
    ..writeln('**Speed:** ${s.speed} feet')
    ..writeln();
  if (s.text.isNotEmpty) {
    b
      ..writeln(s.text)
      ..writeln();
  }
  for (final t in s.traits) {
    b
      ..writeln('**${t.name}.** ${t.text}')
      ..writeln();
  }
  return b.toString();
}

String describeBackground(BackgroundDef bg) {
  final b = StringBuffer();
  if (bg.abilities.isNotEmpty) {
    b
      ..writeln('**Ability scores:** ${bg.abilities.map(_abil).join(', ')}')
      ..writeln();
  }
  if (bg.feat.isNotEmpty) {
    b
      ..writeln('**Feat:** ${bg.feat}')
      ..writeln();
  }
  if (bg.skills.isNotEmpty) {
    b
      ..writeln('**Skills:** ${bg.skills.map(titleCase).join(', ')}')
      ..writeln();
  }
  if (bg.tools.isNotEmpty) {
    b
      ..writeln('**Tools:** ${bg.tools}')
      ..writeln();
  }
  if (bg.equipment.isNotEmpty) {
    b
      ..writeln('**Equipment:** ${bg.equipment}')
      ..writeln();
  }
  if (bg.text.isNotEmpty) b.writeln(bg.text);
  return b.toString();
}

String describeFeat(FeatDef f) {
  final b = StringBuffer();
  if (f.category.isNotEmpty) {
    b
      ..writeln('**Category:** ${f.category}')
      ..writeln();
  }
  if (f.prerequisite.isNotEmpty) {
    b
      ..writeln('**Prerequisite:** ${f.prerequisite}')
      ..writeln();
  }
  b.writeln(f.text);
  return b.toString();
}

String spellLine(SpellDef s) {
  final lvl = s.level == 0 ? '${s.school} cantrip' : 'Level ${s.level} ${s.school}';
  return [lvl, if (s.concentration) 'Concentration', if (s.ritual) 'Ritual'].join(' · ');
}

String describeSpell(SpellDef s) {
  final b = StringBuffer()
    ..writeln('**Casting time:** ${s.castingTime}')
    ..writeln()
    ..writeln('**Range:** ${s.range}')
    ..writeln()
    ..writeln('**Components:** ${s.components}')
    ..writeln()
    ..writeln('**Duration:** ${s.duration}')
    ..writeln();
  if (s.classes.isNotEmpty) {
    b
      ..writeln('**Classes:** ${s.classes.join(', ')}')
      ..writeln();
  }
  b
    ..writeln(s.text)
    ..writeln();
  if (s.higherLevel.isNotEmpty) b.writeln('**Using a higher-level spell slot.** ${s.higherLevel}');
  return b.toString();
}

String itemLine(ItemDef i) {
  final parts = <String>[i.category];
  if (i.weapon != null) parts.add('${i.weapon!.damage} ${i.weapon!.damageType}');
  if (i.armor != null) parts.add(i.armor!.type == 'shield' ? '+${i.armor!.ac} AC' : 'AC ${i.armor!.ac}');
  return parts.where((s) => s.trim().isNotEmpty).join(' · ');
}

String describeItem(ItemDef i) {
  final b = StringBuffer();
  if (i.cost != null) {
    b
      ..writeln('**Cost:** ${_money(i.cost!)}')
      ..writeln();
  }
  if (i.weight != null) {
    b
      ..writeln('**Weight:** ${i.weight} lb.')
      ..writeln();
  }
  final w = i.weapon;
  if (w != null) {
    b
      ..writeln('**Damage:** ${w.damage} ${w.damageType}')
      ..writeln();
    if (w.properties.isNotEmpty) {
      b
        ..writeln('**Properties:** ${w.properties.join(', ')}')
        ..writeln();
    }
    if (w.mastery.isNotEmpty) {
      b
        ..writeln('**Mastery:** ${w.mastery}')
        ..writeln();
    }
  }
  final a = i.armor;
  if (a != null) {
    final ac = a.type == 'shield'
        ? '+${a.ac}'
        : '${a.ac}${a.addDex ? ' + Dex modifier${a.dexCap != null ? ' (max ${a.dexCap})' : ''}' : ''}';
    b
      ..writeln('**Armor Class:** $ac')
      ..writeln();
    if (a.strength != null) {
      b
        ..writeln('**Strength:** ${a.strength}')
        ..writeln();
    }
    if (a.stealthDisadvantage) {
      b
        ..writeln('**Stealth:** Disadvantage')
        ..writeln();
    }
  }
  b.writeln(i.text);
  return b.toString();
}

String _money(double gp) {
  if (gp >= 1) return '${gp % 1 == 0 ? gp.toInt() : gp} GP';
  if (gp >= 0.1) return '${(gp * 10).round()} SP';
  return '${(gp * 100).round()} CP';
}
