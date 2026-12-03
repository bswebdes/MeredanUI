#!/usr/bin/env python3
"""Forever BiS rank: write the item list per slot to Upgrades/ForeverItems.lua.

Sources:
  * WoWSims Forever item database (github.com/wowsims/forever, MIT): assets/database/db.json and
    leftover_db.json (stats, DPS, slot, weapon and armor type, required level, sources, random suffixes)
  * QuestieDB Forever (github.com/Questie/QuestieDB), facts only: item sources and required levels when
    the WoWSims entry has none, quest levels and race/class masks

Download the QuestieDB files into one folder (raw.githubusercontent.com/Questie/QuestieDB/HEAD/<path>,
slashes replaced by underscores; the loader is tools/questiedb.py):
  data/Forever/foreverQuestDB.lua, data/Forever/foreverNpcDB.lua, data/Forever/foreverItemDB.lua,
  src/corrections/Forever/legacy/classicQuestFixes.lua, src/corrections/Forever/legacy/classicNPCFixes.lua,
  src/corrections/Forever/legacy/classicItemFixes.lua,
  src/corrections/Forever/generated/foreverBaseQuest.lua, src/corrections/Forever/generated/foreverBaseNpc.lua,
  src/corrections/Forever/generated/foreverBaseItem.lua,
  src/corrections/Forever/foreverQuestFixes.lua, src/corrections/Forever/foreverNPCFixes.lua,
  src/corrections/Forever/foreverItemFixes.lua, src/corrections/enum/zones.lua
Only phase 1 items that can be gotten outside raids and PvP get a row. Items that only drop in raids are
listed in ns.FOREVER_RAID_ONLY (any phase) so the rank can leave them out of the pool.
Output: Upgrades/ForeverItems.lua (read by Upgrades/BisRank.lua).
usage: python3 -I tools/update_forever_items.py <questie folder> [target] [--db FILE --leftover FILE]
  --db and --leftover read local copies of the two WoWSims files instead of downloading them."""
import argparse
import json
import pathlib
import sys
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import questiedb  # noqa: E402

WOWSIMS = "https://raw.githubusercontent.com/wowsims/forever/master/assets/database/"
USER_AGENT = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
              "(KHTML, like Gecko) Chrome/131.0 Safari/537.36")

DROP, QUEST, VENDOR, CRAFT, REP = 1, 2, 4, 8, 16
# MC, BWL, Onyxia, ZG, AQ20, AQ40, Naxx
RAID_ZONES = {2717, 2677, 2159, 1977, 3429, 3428, 3456}
RAID_DIFFICULTY = 2

ARMOR_SLOTS = "head neck shoulder back chest wrist hands waist legs feet finger trinket".split()
# slot codes in file order
SLOT_ORDER = ARMOR_SLOTS + ["2h", "mh", "1h", "ohw", "shield", "held", "ranged", "relic"]
HAND_TYPE = {4: "2h", 1: "mh", 2: "1h"}
RELIC_TYPES = (6, 7, 8)

# WoWSims weaponType -> (subclass, two-hand subclass)
WEAPON_SUBCLASS = {1: (0, 1), 2: (15, 15), 3: (13, 13), 4: (4, 5), 6: (6, 6), 8: (10, 10), 9: (7, 8)}
WEAPON_OTHER = 14  # no weaponType: fishing poles, tools
SHIELD, HELD = 6, 0
# WoWSims rangedWeaponType -> Blizzard subclass (Bow, Crossbow, Gun, Thrown, Wand, Idol, Libram, Totem)
RANGED_SUBCLASS = {1: 2, 2: 18, 3: 3, 4: 16, 5: 19, 6: 8, 7: 7, 8: 9}

# WoWSims stat index -> mUI key
STAT_KEYS = {0: "str", 1: "agi", 2: "sta", 3: "int", 4: "heal", 5: "sp", 6: "arcane", 7: "fire", 8: "frost",
             9: "holy", 10: "nature", 11: "shadow", 12: "spellpen", 13: "spi", 14: "ap", 15: "rap", 16: "feral",
             17: "hit", 18: "crit", 19: "haste", 20: "arp", 21: "exp", 22: "def", 23: "block", 24: "blockvalue",
             25: "dodge", 26: "parry", 27: "armor", 28: "armor", 31: "mp5"}
# pseudo stat index -> (mUI key, factor)
PSEUDO_KEYS = {14: ("crit", 14), 15: ("crit", 14), 25: ("crit", 14), 24: ("hit", 10), 4: ("dodge", 12)}

ALLIANCE_RACES = 1 + 4 + 8 + 64 + (1 << 32)
HORDE_RACES = 2 + 16 + 32 + 128 + (1 << 33)


def slot_code(item):
    t = item.get("type")
    if t is None:
        return None
    if 1 <= t <= 12:
        return ARMOR_SLOTS[t - 1]
    if t == 13:
        hand, weapon = item.get("handType"), item.get("weaponType")
        if hand == 3:
            return "shield" if weapon == 7 else "held" if weapon == 5 else "ohw"
        return HAND_TYPE.get(hand)
    if t == 14:
        return "relic" if item.get("rangedWeaponType") in RELIC_TYPES else "ranged"
    return None


def subclass(item):
    """The Blizzard item subclass (weapon type, armor type, shield, relic)."""
    t = item.get("type")
    if t == 14:
        return RANGED_SUBCLASS.get(item.get("rangedWeaponType"), 0)
    if t == 13:
        weapon = item.get("weaponType")
        if weapon == 7:
            return SHIELD
        if weapon == 5:
            return HELD
        pair = WEAPON_SUBCLASS.get(weapon)
        if not pair:
            return WEAPON_OTHER
        return pair[1] if item.get("handType") == 4 else pair[0]
    return item.get("armorType") or 0


def _num(v):
    return int(v) if v == int(v) else round(v, 4)


def _map_stats(raw, with_rap_rule):
    out = {}
    for idx, value in raw.items():
        key = STAT_KEYS.get(int(idx))
        if key and value:
            out[key] = out.get(key, 0) + value
    if with_rap_rule and "ap" in out:
        out.pop("rap", None)
    return {k: _num(v) for k, v in out.items()}


def item_stats(item):
    option = (item.get("scalingOptions") or {}).get("0") or {}
    out = _map_stats(option.get("stats") or {}, True)
    pseudo = {}
    for idx, value in enumerate(item.get("pseudoStats") or []):
        if value and idx in PSEUDO_KEYS:
            key, factor = PSEUDO_KEYS[idx]
            pseudo[key] = max(pseudo.get(key, 0), value * factor)
    for key, value in pseudo.items():
        out[key] = _num(out.get(key, 0) + value)
    return out


def suffix_stats(suffix):
    return _map_stats({i: v for i, v in enumerate(suffix.get("stats") or [])}, False)


def _ids(value):
    """IDs of a QuestieDB list field (a list or a Lua table parsed as a dict)."""
    if isinstance(value, dict):
        value = list(value.values())
    return [x for x in (value or []) if x is not None]


def classify_sources(item, q_item, npcs):
    flags, quests, rep = 0, set(), None
    raid_drop = pvp = False
    sources = item.get("sources") or []
    for src in sources:
        if "drop" in src:
            if src["drop"].get("difficulty") == RAID_DIFFICULTY:
                raid_drop = True
            else:
                flags |= DROP
        if "quest" in src:
            flags |= QUEST
            quests.add(src["quest"]["id"])
        if "soldBy" in src:
            flags |= VENDOR
        if "crafted" in src:
            flags |= CRAFT
        if "rep" in src:
            flags |= REP
            if rep is None:
                rep = (src["rep"]["repFactionId"], src["rep"]["repLevel"])
        if "pvp" in src:
            pvp = True
    if not sources and q_item:
        rewards = _ids(q_item.get("questRewards"))
        if rewards:
            flags |= QUEST
            quests.update(rewards)
        if _ids(q_item.get("vendors")):
            flags |= VENDOR
        if _ids(q_item.get("objectDrops")) or _ids(q_item.get("itemDrops")):
            flags |= DROP
        mobs = _ids(q_item.get("npcDrops"))
        if mobs:
            if all((npcs.get(str(n)) or {}).get("zoneID") in RAID_ZONES for n in mobs):
                raid_drop = True
            else:
                flags |= DROP
    return {"flags": flags, "rep": rep, "quests": sorted(quests),
            "raid_only": raid_drop and not flags,
            "pvp_only": pvp and not flags and not raid_drop}


def _stats_text(stats):
    return "/".join("%s=%s" % (k, stats[k]) for k in sorted(stats))


def _side_from_races(mask):
    alliance, horde = bool(mask & ALLIANCE_RACES), bool(mask & HORDE_RACES)
    return 1 if alliance and not horde else 2 if horde and not alliance else 0


def build(db, leftover, quests, items, npcs):
    """The whole Lua text. Deterministic: sorted IDs, no date."""
    all_items = {i["id"]: i for i in leftover.get("items", [])}
    all_items.update({i["id"]: i for i in db.get("items", [])})
    suffixes = {s["id"]: s for s in leftover.get("randomSuffixes", []) + db.get("randomSuffixes", [])}

    rows = {slot: [] for slot in SLOT_ORDER}
    raid_only, used_quests, quest_side = [], set(), {}
    suffix_sets, set_ids = {}, {}
    for iid in sorted(all_items):
        item = all_items[iid]
        slot = slot_code(item)
        if slot is None:
            continue
        q_item = items.get(str(iid))
        src = classify_sources(item, q_item, npcs)
        if src["raid_only"]:
            raid_only.append(iid)
        if item.get("phase") != 1 or src["raid_only"] or src["pvp_only"]:
            continue
        for s in item.get("sources") or []:
            if "quest" in s and s["quest"].get("faction") in (1, 2):
                quest_side[s["quest"]["id"]] = s["quest"]["faction"]
        used_quests.update(src["quests"])
        req = item.get("reqLvl")
        if req is None and q_item:
            req = q_item.get("requiredLevel")
        option = (item.get("scalingOptions") or {}).get("0") or {}
        dps = option.get("unroundedDps")
        set_id = rpp = ""
        options = tuple(sorted(item.get("randomSuffixOptions") or []))
        if options:
            set_id = set_ids.setdefault(options, len(set_ids) + 1)
            suffix_sets[set_id] = options
            rpp = option.get("randPropPoints", "")
        mask = sum(1 << (c - 1) for c in item.get("classAllowlist") or [])
        rep = src["rep"]
        fields = [iid, "" if req is None else req, subclass(item), _stats_text(item_stats(item)),
                  "" if dps is None else "%.2f" % dps, set_id, rpp, item.get("factionRestriction") or "",
                  mask or "", src["flags"] or "", rep[0] if rep else "", rep[1] if rep else "",
                  "/".join(map(str, src["quests"]))]
        rows[slot].append(",".join(str(f) for f in fields))

    lines = [
        "-- GENERATED by tools/update_forever_items.py - do not edit by hand.",
        "-- Item list for the BiS rank (Upgrades/BisRank.lua), WoW Forever only.",
        "-- Sources: WoWSims Forever item database (MIT), QuestieDB Forever (facts only).",
        "local _, ns = ...",
        "if not ns.IS_FOREVER then return end",
        "",
        '-- One string per slot code; rows separated by ";", fields by ",", empty field = none.',
        "-- id,req,sub,stats,dps,suffixSet,rpp,side,classMask,flags,repFaction,repLevel,quests",
        '-- stats: key=value joined by "/" (mUI keys); quests: IDs joined by "/"; side: 1 Alliance, 2 Horde',
        "-- Field details:",
        "--   req: required level; empty = unknown, 0 = no requirement.",
        "--   sub: Blizzard item subclass (weapon, armor, shield or relic type).",
        "--   stats: sorted by key name (alphabetical).",
        "--   dps: 2 decimals; empty for items that are not weapons.",
        "--   suffixSet: key into ns.FOREVER_SUFFIX_SETS; empty = no random suffix.",
        "--   rpp: random property points, filled only when suffixSet is set.",
        "--   side: the item's factionRestriction (1 Alliance, 2 Horde); empty = both.",
        "--   classMask: sum of 2^(class-1) over the allowed classes; empty = any class.",
        "--   flags: sum of DROP=1, QUEST=2, VENDOR=4, CRAFT=8, REP=16; empty = no known source.",
        "--   repFaction, repLevel: reputation source; empty = none.",
        '-- Slot codes: head neck shoulder back chest wrist hands waist legs feet finger trinket 2h mh 1h ohw shield',
        '-- held ranged relic. The keys ["2h"] and ["1h"] are quoted. A slot with no rows is absent.',
        "ns.FOREVER_ITEMS = {",
    ]
    for slot in SLOT_ORDER:
        if rows[slot]:
            lines.append('    ["%s"] = "%s",' % (slot, ";".join(rows[slot])) if slot[0].isdigit()
                         else '    %s = "%s",' % (slot, ";".join(rows[slot])))
    lines.append("}")
    lines.append("-- suffixSet -> list of suffix IDs (the random suffixes an item of that set can roll)")
    lines.append("ns.FOREVER_SUFFIX_SETS = {")
    used_suffixes = set()
    for set_id in sorted(suffix_sets):
        used_suffixes.update(suffix_sets[set_id])
        lines.append("    [%d] = { %s }," % (set_id, ", ".join(map(str, suffix_sets[set_id]))))
    lines.append("}")
    lines.append("-- suffix ID -> raw stats as key=value joined by \"/\" (mUI keys); empty = no mapped stat.")
    lines.append("-- Stat given by a suffix on an item: floor(suffix * rpp / 10000 + 0.5), added to the item's own stat.")
    lines.append("ns.FOREVER_SUFFIXES = {")
    for sid in sorted(used_suffixes):
        lines.append('    [%d] = "%s",' % (sid, _stats_text(suffix_stats(suffixes.get(sid) or {}))))
    lines.append("}")

    quest_rows = []
    for qid in sorted(used_quests):
        rec = quests.get(str(qid)) or {}
        level = rec.get("questLevel") or 0
        if level < 1:  # -1 = scales with the player
            level = rec.get("requiredLevel") or 0
        races = rec.get("requiredRaces") or 0
        side = quest_side.get(qid) or _side_from_races(races)
        quest_rows.append("%d,%d,%d,%d,%d" % (qid, level, side, races, rec.get("requiredClasses") or 0))
    lines.append("-- qid,level,side,raceMask,classMask (0 = any); rows separated by \";\". side: 1 Alliance, 2 Horde, 0 both.")
    lines.append("-- raceMask goes up to 2^33: Lua 5.1 holds it only as a double, so do not use bit operations on it.")
    lines.append('ns.FOREVER_QUESTS = "%s"' % ";".join(quest_rows))
    lines.append('-- IDs of items that only drop in raids, any phase, joined by "/"')
    lines.append('ns.FOREVER_RAID_ONLY = "%s"' % "/".join(map(str, raid_only)))
    return "\n".join(lines) + "\n"


def fetch_json(url):
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read().decode("utf-8"))


def load_json(path):
    return json.loads(pathlib.Path(path).read_text(encoding="utf-8"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("questie")
    ap.add_argument("target", nargs="?", default="Upgrades/ForeverItems.lua")
    ap.add_argument("--db")
    ap.add_argument("--leftover")
    args = ap.parse_args()
    db = load_json(args.db) if args.db else fetch_json(WOWSIMS + "db.json")
    leftover = load_json(args.leftover) if args.leftover else fetch_json(WOWSIMS + "leftover_db.json")
    quests, items, npcs = questiedb.load(args.questie)
    out = build(db, leftover, quests, items, npcs)
    with open(args.target, "w", encoding="utf-8", newline="\n") as f:
        f.write(out)
    print("%s: %d KB" % (args.target, len(out.encode("utf-8")) // 1024))


if __name__ == "__main__":
    main()
