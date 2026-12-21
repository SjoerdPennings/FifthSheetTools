#!/usr/bin/env python3
"""Build assets/data/srd52.json from the SRD 5.2 data served by the Open5e API.

The SRD 5.2.1 is licensed under CC-BY-4.0 by Wizards of the Coast LLC.
Open5e (https://open5e.com) publishes it as structured data under the key
"srd-2024". This script downloads that data and converts it into the
compendium format the app uses (see lib/data/compendium.dart).

Usage:
    python3 tool/build_srd.py            # downloads from api.open5e.com
    python3 tool/build_srd.py <dir>      # reads <endpoint>.json files from <dir>
"""
import json
import os
import re
import sys
import urllib.request

API = "https://api.open5e.com/v2/{}/?document__key=srd-2024&limit=1000"
ENDPOINTS = ["classes", "species", "backgrounds", "feats", "spells", "items", "weapons", "armor"]
SOURCE = "SRD5.2"

ABILITIES = {
    "strength": "str", "dexterity": "dex", "constitution": "con",
    "intelligence": "int", "wisdom": "wis", "charisma": "cha",
}
SKILLS = [
    "acrobatics", "animal handling", "arcana", "athletics", "deception", "history",
    "insight", "intimidation", "investigation", "medicine", "nature", "perception",
    "performance", "persuasion", "religion", "sleight of hand", "stealth", "survival",
]
SPELL_ABILITY = {
    "bard": "cha", "cleric": "wis", "druid": "wis", "paladin": "cha",
    "ranger": "wis", "sorcerer": "cha", "warlock": "cha", "wizard": "int",
}
CASTER = {"FULL": "full", "HALF": "half", "PACT": "pact", "THIRD": "third", "NONE": "none"}

ATTRIBUTION = (
    "This work includes material from the System Reference Document 5.2.1 (\"SRD 5.2.1\") "
    "by Wizards of the Coast LLC, available at https://www.dndbeyond.com/srd. The SRD 5.2.1 "
    "is licensed under the Creative Commons Attribution 4.0 International License, available "
    "at https://creativecommons.org/licenses/by/4.0/legalcode."
)


def load(endpoint, local_dir):
    if local_dir:
        with open(os.path.join(local_dir, endpoint + ".json"), encoding="utf-8") as f:
            return json.load(f)["results"]
    req = urllib.request.Request(API.format(endpoint), headers={"User-Agent": "5e-sheet-srd-builder"})
    with urllib.request.urlopen(req) as r:
        return json.load(r)["results"]


def slug(key):
    return key.split("_", 1)[1] if "_" in key else key


def ident(name):
    return f"{name.lower()}|{SOURCE.lower()}"


def fix_text(s):
    # The source PDF extraction left a few words split across a space.
    for broken, fixed in [("Na ture", "Nature"), ("Ar mor", "Armor"), ("In sight", "Insight"),
                          ("Ar rows", "Arrows"), ("Ar cane", "Arcane")]:
        s = s.replace(broken, fixed)
    return s


def parse_skills(text):
    text = fix_text(text)
    low = text.lower()
    m = re.search(r"choose (any )?(\d+)", low)
    count = int(m.group(2)) if m else 0
    if m and m.group(1):
        return {"count": count, "from": list(SKILLS)}
    found = [s for s in SKILLS if s in low]
    return {"count": count or len(found), "from": found}


def parse_core_table(desc):
    rows = {}
    for line in desc.splitlines():
        parts = [p.strip() for p in line.strip().strip("|").split("|")]
        if len(parts) == 2 and parts[0] and not parts[0].startswith("-"):
            rows[parts[0]] = fix_text(parts[1])
    return rows


def features(raw):
    out = []
    table = {}
    for f in raw:
        t = f["feature_type"]
        if t == "CLASS_TABLE_DATA":
            col = {str(d["level"]): d["column_value"] for d in f["data_for_class_table"]}
            name = f["name"]
            if name in table:
                name += " (count)"
            table[name] = col
        elif t == "CLASS_LEVEL_FEATURE":
            levels = sorted(g["level"] for g in f["gained_at"]) or [1]
            out.append({
                "name": f["name"],
                "level": levels[0],
                "levels": levels,
                "text": fix_text(f["desc"]),
            })
    out.sort(key=lambda x: (x["level"], x["name"]))
    return out, table


def build_classes(raw):
    base = [c for c in raw if not c["subclass_of"]]
    subs = [c for c in raw if c["subclass_of"]]
    result = []
    for c in sorted(base, key=lambda c: c["name"]):
        core = {}
        for f in c["features"]:
            if f["feature_type"] == "CORE_TRAITS_TABLE":
                core = parse_core_table(f["desc"])
        saves = [ABILITIES[a.strip().lower()] for a in
                 core.get("Saving Throw Proficiencies", "").replace(" and ", ",").split(",") if a.strip()]
        feats, table = features(c["features"])
        key = slug(c["key"])
        cls = {
            "id": ident(c["name"]),
            "name": c["name"],
            "source": SOURCE,
            "hitDie": int(c["hit_dice"].lower().lstrip("d")),
            "primaryAbility": core.get("Primary Ability", ""),
            "saves": saves,
            "skillChoices": parse_skills(core.get("Skill Proficiencies", "")),
            "weapons": core.get("Weapon Proficiencies", ""),
            "armor": core.get("Armor Training", ""),
            "tools": core.get("Tool Proficiencies", ""),
            "startingEquipment": core.get("Starting Equipment", ""),
            "casterType": CASTER.get(c["caster_type"], "none"),
            "spellAbility": SPELL_ABILITY.get(key),
            "subclassLevel": 3,
            "features": feats,
            "table": table,
            "subclasses": [],
        }
        for s in sorted(subs, key=lambda s: s["name"]):
            parent = s["subclass_of"]["key"] if isinstance(s["subclass_of"], dict) else s["subclass_of"]
            if parent != c["key"]:
                continue
            sf, _ = features(s["features"])
            cls["subclasses"].append({
                "id": ident(s["name"]),
                "name": s["name"],
                "source": SOURCE,
                "features": sf,
            })
        result.append(cls)
    return result


def build_species(raw):
    out = []
    for s in sorted(raw, key=lambda s: s["name"]):
        size, speed, traits = "Medium", 30, []
        for t in sorted(s["traits"], key=lambda t: t["order"] or 0):
            if t["type"] == "SIZE":
                size = t["desc"]
            elif t["type"] == "SPEED":
                m = re.search(r"\d+", t["desc"])
                speed = int(m.group(0)) if m else 30
            else:
                traits.append({"name": t["name"], "text": fix_text(t["desc"])})
        darkvision = 0
        for t in traits:
            if t["name"] == "Darkvision":
                m = re.search(r"(\d+) feet", t["text"])
                darkvision = int(m.group(1)) if m else 60
        out.append({
            "id": ident(s["name"]), "name": s["name"], "source": SOURCE,
            "size": size, "speed": speed, "darkvision": darkvision,
            "text": fix_text(s.get("desc") or ""), "traits": traits,
        })
    return out


def build_backgrounds(raw):
    out = []
    for b in sorted(raw, key=lambda b: b["name"]):
        ben = {x["type"]: fix_text(x["desc"]) for x in b["benefits"]}
        abilities = [ABILITIES[a.strip().lower()] for a in ben.get("ability_score", "").split(",") if a.strip()]
        skills = [s for s in SKILLS if s in ben.get("skill_proficiency", "").lower()]
        out.append({
            "id": ident(b["name"]), "name": b["name"], "source": SOURCE,
            "abilities": abilities, "skills": skills,
            "tools": ben.get("tool_proficiency", ""),
            "feat": ben.get("feat", ""),
            "equipment": ben.get("equipment", "").replace("*", ""),
            "text": fix_text(b.get("desc") or ""),
        })
    return out


def build_feats(raw):
    out = []
    for f in sorted(raw, key=lambda f: f["name"]):
        parts = [f.get("desc") or ""] + ["- " + b["desc"] for b in f["benefits"]]
        out.append({
            "id": ident(f["name"]), "name": f["name"], "source": SOURCE,
            "category": f.get("type") or "",
            "prerequisite": f.get("prerequisite") or "",
            "text": fix_text("\n".join(p for p in parts if p)),
        })
    return out


def casting_time(t):
    return {"action": "Action", "bonus-action": "Bonus Action", "reaction": "Reaction",
            "1minute": "1 minute", "10minutes": "10 minutes", "1hour": "1 hour"}.get(t, t)


def build_spells(raw):
    out = []
    for s in sorted(raw, key=lambda s: s["name"]):
        comps = []
        if s["verbal"]:
            comps.append("V")
        if s["somatic"]:
            comps.append("S")
        if s["material"]:
            comps.append("M" + (f" ({s['material_specified']})" if s.get("material_specified") else ""))
        dur = s["duration"]
        if s["concentration"]:
            dur = "Concentration, up to " + dur
        out.append({
            "id": ident(s["name"]), "name": s["name"], "source": SOURCE,
            "level": s["level"], "school": s["school"]["name"],
            "castingTime": casting_time(s["casting_time"]),
            "range": s["range_text"] or "", "components": ", ".join(comps),
            "duration": dur[:1].upper() + dur[1:], "concentration": s["concentration"],
            "ritual": s["ritual"],
            "classes": sorted(c["name"] for c in s["classes"]),
            "text": fix_text(s["desc"] or ""),
            "higherLevel": fix_text(s.get("higher_level") or ""),
        })
    return out


def build_items(items, weapons, armor):
    wmap = {w["key"]: w for w in weapons}
    amap = {a["key"]: a for a in armor}
    out = []
    for i in sorted(items, key=lambda i: i["name"]):
        entry = {
            "id": ident(i["name"]), "name": i["name"], "source": SOURCE,
            "category": i["category"]["name"] if i.get("category") else "",
            "cost": float(i["cost"]) if i.get("cost") else None,
            "weight": float(i["weight"]) if i.get("weight") else None,
            "text": fix_text(i.get("desc") or ""),
        }
        w = i.get("weapon")
        if w:
            w = wmap.get(w["key"], w)
            props, mastery = [], ""
            for p in w.get("properties", []):
                name = p["property"]["name"]
                if p["property"].get("type") == "Mastery":
                    mastery = name
                else:
                    props.append(name + (f" ({p['detail']})" if p.get("detail") else ""))
            entry["weapon"] = {
                "damage": w.get("damage_dice") or "",
                "damageType": (w.get("damage_type") or {}).get("name", ""),
                "properties": props,
                "mastery": mastery,
                "martial": not w.get("is_simple", True),
                "ranged": bool(w.get("range")) and not any(p.startswith("Thrown") for p in props),
                "range": f"{w['range']}/{w['long_range']}" if w.get("range") else "",
            }
        a = i.get("armor")
        if a:
            a = amap.get(a["key"], a)
            entry["armor"] = {
                "type": a.get("category", ""),
                "ac": a.get("ac_base") or 0,
                "addDex": bool(a.get("ac_add_dexmod")),
                "dexCap": a.get("ac_cap_dexmod"),
                "stealthDisadvantage": bool(a.get("grants_stealth_disadvantage")),
                "strength": a.get("strength_score_required"),
            }
        if entry["category"] == "Shield" and "armor" not in entry:
            entry["armor"] = {"type": "shield", "ac": 2, "addDex": False, "dexCap": None,
                              "stealthDisadvantage": False, "strength": None}
        out.append(entry)
    # The API lists some items twice (e.g. "Chain Mail" and "Chain mail"); keep the richest copy.
    best = {}
    for e in out:
        k = e["name"].lower()
        score = (bool(e.get("weapon", {}).get("mastery")), len(e.get("weapon", {}).get("properties", [])),
                 e["name"] == e["name"].title())
        if k not in best or score > best[k][0]:
            best[k] = (score, e)
    return sorted((e for _, e in best.values()), key=lambda e: e["name"])


def fetch_all(url):
    out = []
    while url:
        req = urllib.request.Request(url, headers={"User-Agent": "5e-sheet-srd-builder"})
        with urllib.request.urlopen(req) as r:
            page = json.load(r)
        out += page["results"]
        url = page.get("next")
    return out


def build_rules():
    """Conditions and the core rules chapters (for the rules lookup)."""
    out = []
    for c in fetch_all("https://api.open5e.com/v2/conditions/?limit=100"):
        for d in c.get("descriptions", []):
            if d.get("document") == "srd-2024":
                out.append({"id": ident(c["name"]), "name": c["name"], "source": SOURCE,
                            "category": "Condition", "text": fix_text(d["desc"].strip())})
    for r in fetch_all("https://api.open5e.com/v2/rules/?document__key=srd-2024&limit=100"):
        chapter = r.get("ruleset", "").split("_", 1)[-1].replace("-", " ").title()
        out.append({"id": f"{r['name'].lower()}|{chapter.lower()}|{SOURCE.lower()}", "name": r["name"],
                    "source": SOURCE, "category": f"Rules: {chapter}", "text": fix_text(r["desc"].strip())})
    return sorted(out, key=lambda e: (e["category"], e["name"]))


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    path = os.path.join(root, "assets", "data", "srd52.json")
    if len(sys.argv) > 1 and sys.argv[1] == "--rules-only":
        # Refresh only the rules text in the existing file.
        with open(path, encoding="utf-8") as f:
            out = json.load(f)
        out["rules"] = build_rules()
        with open(path, "w", encoding="utf-8") as f:
            json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
        print(f"wrote {path}: rules={len(out['rules'])}")
        return
    local_dir = sys.argv[1] if len(sys.argv) > 1 else None
    data = {e: load(e, local_dir) for e in ENDPOINTS}
    out = {
        "format": "5e-sheet-compendium",
        "version": 1,
        "source": {
            "id": SOURCE,
            "name": "System Reference Document 5.2.1",
            "license": "CC-BY-4.0",
            "attribution": ATTRIBUTION,
        },
        "classes": build_classes(data["classes"]),
        "species": build_species(data["species"]),
        "backgrounds": build_backgrounds(data["backgrounds"]),
        "feats": build_feats(data["feats"]),
        "spells": build_spells(data["spells"]),
        "items": build_items(data["items"], data["weapons"], data["armor"]),
        "rules": [] if local_dir else build_rules(),
    }
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    print(f"wrote {path}: " + ", ".join(f"{k}={len(out[k])}" for k in
                                         ["classes", "species", "backgrounds", "feats", "spells", "items"]))


if __name__ == "__main__":
    main()
