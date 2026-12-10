#!/usr/bin/env python3
"""Build tools/autoattack_flags.csv: player class spells of WoW Forever with the spell
attribute bits that decide whether a cast starts, keeps or stops auto attack.

Research helper for "attack with abilities" (MeredanUI_ActionBars/ActionBars/AutoAttack.lua).
Data: DB2 tables from wago.tools (SpellMisc, SpellName, SkillLineAbility, SpellEffect, SpellPower,
SpellCategories, SpellInterrupts).
Only the Python standard library is used. Downloads are cached in --cache (default .wago_cache).

Usage:
    python3 tools/autoattack_flags.py [--forever 1.60.1.70862] [--era auto] [--retail auto]
                                      [--cache DIR] [--out tools/autoattack_flags.csv]
"""
import argparse
import csv
import io
import json
import os
import sys
import time
import urllib.error
import urllib.request

UA = "MeredanUI"
BASE = "https://wago.tools"

# Class skill lines (classic era numbering) -> class
CLASS_LINES = {
    "Warrior": (26, 256, 257),
    "Paladin": (594, 267, 184),
    "Hunter": (50, 163, 51),
    "Rogue": (253, 38, 39),
    "Priest": (613, 56, 78),
    "Shaman": (375, 373, 374),
    "Mage": (237, 8, 6),
    "Warlock": (355, 354, 593),
    "Druid": (574, 134, 573),
}
# auto attack toggles and weapon shots (weapon skill lines, not class lines)
GENERAL_SPELLS = (6603, 5019, 2764, 2480, 7918, 7919)
# Warlock demon spells (pet bar, not player action bars; listed for completeness)
PET_LINES = {"Warlock (pet)": (188, 189, 204, 205)}

# (column index of Attributes_N, bit, short name, meaning)
FLAGS = [
    (0, 0x00000002, "RANGED_SLOT", "uses the ranged weapon (ammo, ranged range)"),
    (0, 0x00000004, "NEXT_SWING_ND", "on next swing (no damage)"),
    (0, 0x00000400, "NEXT_SWING", "on next melee swing (Heroic Strike, Raptor Strike)"),
    (0, 0x00100000, "STOP_ATTACK", "cancels auto attack after the cast (never start attack)"),
    (0, 0x04000000, "DEBUFF", "aura is a debuff (negative spell)"),
    (1, 0x00000200, "STARTS_ATTACK", "initiates combat, client starts auto attack on cast"),
    (1, 0x00000400, "NO_THREAT", "no threat, target does not engage"),
    (2, 0x00000020, "AUTO_REPEAT", "auto repeat (Auto Shot, Shoot)"),
    (2, 0x00020000, "NO_SWING_RESET", "does not reset the auto attack timers"),
    (2, 0x00100000, "STARTS_ATTACK_POST", "initiates combat after the cast (enables auto attack)"),
    (2, 0x00400000, "NO_INITIAL_THREAT", "no initial threat (does not pull by itself)"),
    (3, 0x00008000, "RANGED_ATTACK", "normal ranged attack (Auto Shot, Shoot, Throw)"),
    (4, 0x01000000, "AUTO_RANGED", "auto ranged combat"),
]

# implicit targets that hit enemies
ENEMY_TARGETS = {2, 6, 15, 16, 24, 28, 53, 54, 104, 108, 115, 116, 126, 127, 129, 134}
# effects that place a trap / area object: harmful, but no enemy target in the data
OBJECT_EFFECTS = {50, 76, 104, 105, 106, 107}  # trans door, summon object (wild / slot 1-4)
CHARGE_EFFECT = 96
# spell mechanics (SpellCategories.Mechanic / SpellEffect.EffectMechanic)
MECHANICS = {1: "charm", 2: "disorient", 3: "disarm", 4: "distract", 5: "fear", 7: "root",
             9: "silence", 10: "sleep", 11: "snare", 12: "stun", 13: "freeze", 14: "knockout",
             17: "polymorph", 18: "banish", 20: "shackle", 23: "turn", 24: "horror", 30: "sapped"}
# crowd control that breaks on damage: an auto attack swing would break it
BREAKABLE_CC = {"charm", "disorient", "distract", "fear", "sleep", "freeze", "knockout",
                "polymorph", "banish", "shackle", "turn", "sapped"}


def log(*a):
    print(*a, file=sys.stderr)


def fetch(url, path, tries=8):
    if os.path.exists(path) and os.path.getsize(path) > 0:
        return path
    wait = 5
    for attempt in range(tries):
        req = urllib.request.Request(url, headers={"User-Agent": UA})
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                data = r.read()
            if data.startswith(b"error code"):
                raise urllib.error.HTTPError(url, 429, data[:40].decode(), None, None)
            tmp = path + ".part"
            with open(tmp, "wb") as f:
                f.write(data)
            os.replace(tmp, path)
            time.sleep(1.5)  # be gentle with wago.tools
            return path
        except (urllib.error.URLError, TimeoutError, ConnectionError) as e:
            log(f"  retry {attempt + 1}/{tries} in {wait}s: {url} ({e})")
            time.sleep(wait)
            wait = min(wait * 2, 120)
    raise SystemExit(f"download failed: {url}")


def table(cache, name, build):
    path = os.path.join(cache, f"{name}.{build}.csv")
    fetch(f"{BASE}/db2/{name}/csv?build={build}", path)
    with open(path, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def latest(cache, product):
    path = os.path.join(cache, "builds.json")
    fetch(f"{BASE}/api/builds", path)
    with open(path, encoding="utf-8") as f:
        builds = json.load(f)
    return builds[product][0]["version"]


def misc_by_spell(rows):
    out = {}
    for r in rows:
        if r.get("DifficultyID", "0") not in ("0", ""):
            continue
        sid = int(r["SpellID"]) if "SpellID" in r and r["SpellID"] else int(r["ID"])
        out[sid] = [int(r.get(f"Attributes_{i}", 0) or 0) & 0xFFFFFFFF for i in range(5)]
    return out


def flag_names(attrs):
    if attrs is None:
        return None
    return [n for col, bit, n, _ in FLAGS if attrs[col] & bit]


def load(cache, build, with_skills=False):
    log(f"build {build}")
    d = {"misc": misc_by_spell(table(cache, "SpellMisc", build))}
    if with_skills:
        d["names"] = {int(r["ID"]): r["Name_lang"] for r in table(cache, "SpellName", build)}
        d["sla"] = table(cache, "SkillLineAbility", build)
        eff = {}
        for r in table(cache, "SpellEffect", build):
            if r.get("DifficultyID", "0") not in ("0", ""):
                continue
            eff.setdefault(int(r["SpellID"]), []).append(r)
        d["effects"] = eff
        d["passive"] = {s for s, a in d["misc"].items() if a[0] & 0x40}
        # spells with a cost row: separates the castable spell from its hidden helper spells
        # (e.g. Explosive Trap 13813 is cast, 13812 is the trap's own effect)
        d["costed"] = {int(r["SpellID"]) for r in table(cache, "SpellPower", build)}
        mech = {}
        for r in table(cache, "SpellCategories", build):
            if r.get("DifficultyID", "0") in ("0", "") and int(r["Mechanic"] or 0):
                mech.setdefault(int(r["SpellID"]), set()).add(int(r["Mechanic"]))
        for sid, effs in eff.items():
            for e in effs:
                if int(e.get("EffectMechanic") or 0):
                    mech.setdefault(sid, set()).add(int(e["EffectMechanic"]))
        d["mechanics"] = mech
        # aura ends on damage taken (AuraInterruptFlags_0 & 0x2): Polymorph, Sap, Gouge, Seduction ...
        d["breaks"] = {int(r["SpellID"]) for r in table(cache, "SpellInterrupts", build)
                       if r.get("DifficultyID", "0") in ("0", "") and int(r["AuraInterruptFlags_0"] or 0) & 0x2}
    return d


def harmful(effects, attrs):
    """'yes' (enemy target), 'object' (trap / ground object), 'no'."""
    kinds = set()
    for e in effects:
        tg = {int(e.get("ImplicitTarget_0") or 0), int(e.get("ImplicitTarget_1") or 0)}
        if tg & ENEMY_TARGETS:
            return "yes"
        kinds.add(int(e.get("Effect") or 0))
    if kinds & OBJECT_EFFECTS:
        return "object"
    return "no"


def mechanics(ids):
    return sorted({MECHANICS[m] for m in ids if m in MECHANICS})


def suggest(cls, name, flags, harm, mech, effects, breaks):
    f = set(flags)
    if "AUTO_REPEAT" in f or "RANGED_ATTACK" in f:
        return "never (auto attack toggle)"
    if harm == "no":
        return "not harmful"
    if "STOP_ATTACK" in f:
        return "never"
    if harm == "object":
        return "never (trap/object)"
    if "NEXT_SWING" in f or "NEXT_SWING_ND" in f:
        return "start-melee"
    starts = "STARTS_ATTACK" in f or "STARTS_ATTACK_POST" in f
    if not starts and (breaks or set(mech) & BREAKABLE_CC):
        return "never (breakable cc)"
    if starts:
        return "start-ranged" if "RANGED_SLOT" in f else "start-melee"
    if any(int(e.get("Effect") or 0) == CHARGE_EFFECT for e in effects):
        return "start-melee (charge)"
    if "NO_THREAT" in f:
        return "never (no threat)"
    if "RANGED_SLOT" in f:
        return "start-ranged"
    if cls in ("Priest", "Mage", "Warlock"):
        return "no-attack-for-casters"
    return "no flag (hand decision)"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--forever", default="1.60.1.70862")
    ap.add_argument("--era", default="auto", help="Classic Era build or 'auto' (latest) or 'none'")
    ap.add_argument("--retail", default="auto", help="Retail build or 'auto' (latest) or 'none'")
    ap.add_argument("--cache", default=".wago_cache")
    ap.add_argument("--out", default=os.path.join(os.path.dirname(__file__), "autoattack_flags.csv"))
    a = ap.parse_args()
    os.makedirs(a.cache, exist_ok=True)

    fv = load(a.cache, a.forever, with_skills=True)
    cmp = {}
    for label, arg, product in (("era", a.era, "wow_classic_era"), ("retail", a.retail, "wow")):
        if arg == "none":
            continue
        build = latest(a.cache, product) if arg == "auto" else arg
        cmp[label] = (build, load(a.cache, build)["misc"])

    line_class = {}
    for cls, lines in list(CLASS_LINES.items()) + list(PET_LINES.items()):
        for ln in lines:
            line_class[ln] = cls

    # one row per (class, spell name); rank 1 = lowest spell ID
    # AcquireMethod 3 rows are rune/engraving variants (other flags): left out
    groups = {}
    for r in fv["sla"]:
        cls = line_class.get(int(r["SkillLine"]))
        sid = int(r["Spell"])
        if not cls or sid in fv["passive"] or sid not in fv["names"] or r["AcquireMethod"] == "3":
            continue
        groups.setdefault((cls, fv["names"][sid]), set()).add(sid)
    for sid in GENERAL_SPELLS:
        if sid in fv["names"]:
            groups.setdefault(("General", fv["names"][sid]), set()).add(sid)
    sup = {int(r["Spell"]): int(r["SupercedesSpell"]) for r in fv["sla"] if r["SupercedesSpell"] != "0"}
    for key, ids in groups.items():
        costed = ids & fv["costed"]
        if costed:
            groups[key] = ids = costed
        # rank 1 = start of the SupercedesSpell chain (IDs are not ordered by rank, e.g. Sap)
        base = {i for i in ids if sup.get(i) not in ids}
        groups[key] = (ids, min(base or ids))

    order = ["General"] + list(CLASS_LINES) + list(PET_LINES)
    rows = []
    for (cls, name), (ids, rank1) in sorted(groups.items(), key=lambda kv: (order.index(kv[0][0]), kv[0][1])):
        attrs = fv["misc"].get(rank1)
        flags = flag_names(attrs) or []
        effects = fv["effects"].get(rank1, [])
        harm = harmful(effects, attrs)
        mech = mechanics(fv["mechanics"].get(rank1, ()))
        row = {
            "class": cls,
            "spell": name,
            "rank1_id": rank1,
            "ranks": len(ids),
            "harmful": harm,
            "flags": " ".join(flags),
            "mechanic": " ".join(mech),
            "breaks_on_damage": "yes" if rank1 in fv["breaks"] else "",
        }
        for label, (build, misc) in cmp.items():
            other = flag_names(misc.get(rank1))
            if other is None:
                row[f"{label}_diff"] = "missing"
            else:
                diff = sorted(set(flags) ^ set(other))
                row[f"{label}_diff"] = " ".join(("+" if x in other else "-") + x for x in diff) or "same"
        row["suggested"] = suggest(cls, name, flags, harm, mech, effects, rank1 in fv["breaks"])
        rows.append(row)

    cols = ["class", "spell", "rank1_id", "ranks", "harmful", "flags", "mechanic", "breaks_on_damage"]
    cols += [f"{k}_diff" for k in cmp] + ["suggested"]
    with open(a.out, "w", newline="", encoding="utf-8") as f:
        f.write(f"# forever {a.forever}; " + "; ".join(f"{k} {b}" for k, (b, _) in cmp.items()) + "\n")
        f.write("# flags: " + ", ".join(f"{n}=Attributes_{c}&0x{b:08X}" for c, b, n, _ in FLAGS) + "\n")
        f.write("# *_diff: +X = flag set there but not in Forever, -X = set in Forever only\n")
        w = csv.DictWriter(f, fieldnames=cols)
        w.writeheader()
        w.writerows(rows)
    log(f"{len(rows)} spells -> {a.out}")


if __name__ == "__main__":
    main()
