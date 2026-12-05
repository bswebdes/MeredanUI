"""Loader for the QuestieDB Forever data (github.com/Questie/QuestieDB), used as a fact reference only.

Same logic as tools/build_class_quests.py (that script runs everything at import, so it cannot be imported):
keys read from the data files, base data, then legacy fixes, the generated Forever delta and the authored
Forever fixes, in that order.
Download these files into one folder (raw.githubusercontent.com/Questie/QuestieDB/HEAD/<path>, slashes
replaced by underscores):
  data/Forever/foreverQuestDB.lua, data/Forever/foreverNpcDB.lua, data/Forever/foreverItemDB.lua,
  src/corrections/Forever/legacy/classicQuestFixes.lua, src/corrections/Forever/legacy/classicNPCFixes.lua,
  src/corrections/Forever/legacy/classicItemFixes.lua,
  src/corrections/Forever/generated/foreverBaseQuest.lua, src/corrections/Forever/generated/foreverBaseNpc.lua,
  src/corrections/Forever/generated/foreverBaseItem.lua,
  src/corrections/Forever/foreverQuestFixes.lua, src/corrections/Forever/foreverNPCFixes.lua,
  src/corrections/Forever/foreverItemFixes.lua, src/corrections/enum/zones.lua
"""
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from lualit import tokenize, P, parse_table_at, arr  # noqa: E402

FILES = {
    "quest": ("data_Forever_foreverQuestDB.lua", "QuestieDB.questKeys",
              ("src_corrections_Forever_legacy_classicQuestFixes.lua",
               "src_corrections_Forever_generated_foreverBaseQuest.lua",
               "src_corrections_Forever_foreverQuestFixes.lua")),
    "item": ("data_Forever_foreverItemDB.lua", "QuestieDB.itemKeys",
             ("src_corrections_Forever_legacy_classicItemFixes.lua",
              "src_corrections_Forever_generated_foreverBaseItem.lua",
              "src_corrections_Forever_foreverItemFixes.lua")),
    "npc": ("data_Forever_foreverNpcDB.lua", "QuestieDB.npcKeys",
            ("src_corrections_Forever_legacy_classicNPCFixes.lua",
             "src_corrections_Forever_generated_foreverBaseNpc.lua",
             "src_corrections_Forever_foreverNPCFixes.lua")),
}
ZONES_FILE = "src_corrections_enum_zones.lua"

RACES = dict(HUMAN=1, ORC=2, DWARF=4, NIGHT_ELF=8, UNDEAD=16, TAUREN=32, GNOME=64, TROLL=128, GOBLIN=256,
             SKYBORNE_ALLIANCE=1 << 32, SKYBORNE_HORDE=1 << 33, NONE=0)
RACES["ALL_ALLIANCE"] = 1 + 4 + 8 + 64 + (1 << 32)
RACES["ALL_HORDE"] = 2 + 16 + 32 + 128 + (1 << 33)
CLASSES = dict(WARRIOR=1, PALADIN=2, HUNTER=4, ROGUE=8, PRIEST=16, SHAMAN=64, MAGE=128, WARLOCK=256, DRUID=1024, NONE=0)
SORTS = dict(WARRIOR=-81, PALADIN=-141, HUNTER=-261, ROGUE=-162, PRIEST=-262, SHAMAN=-82, MAGE=-161,
             WARLOCK=-61, DRUID=-263)


def read_keys(src, name):
    body = re.search(name + r" = \{(.*?)\n\}", src, re.S).group(1)
    return {k: int(v) for k, v in re.findall(r"^\s+\['(\w+)'\] = (\d+)", body, re.M)}


def make_env(keys_by_table, zones_src):
    env = {}
    for table, keys in keys_by_table.items():
        for k in keys:
            # fixes write "vendors_add" / "npcDrops_remove" for the keys that exist
            for suffix in ("", "_add", "_remove"):
                env[table + "." + k + suffix] = k + suffix
    for k, v in RACES.items():
        env["raceIDs." + k] = env["raceKeys." + k] = v
    for k, v in CLASSES.items():
        env["classIDs." + k] = env["classKeys." + k] = v
    for k, v in SORTS.items():
        env["sortKeys." + k] = v
    for k, v in re.findall(r"^\s+([A-Z_0-9]+) = (\d+)", zones_src, re.M):
        env["zoneIDs." + k] = int(v)
    return env


def base(src, keymap, env):
    """Records of the `[[return {...}]]` data table by ID string, fields by name."""
    body = src[src.index("[[return {") + 9: src.rindex("]]")]
    p = P(tokenize(body), env)
    p.expect("{")
    tab = p.table()
    inv = {v: k for k, v in keymap.items()}
    return {str(i): {inv[j + 1]: val for j, val in enumerate(arr(rec)) if j + 1 in inv} for i, rec in tab.items()}


def _is_nested(t):
    return isinstance(t, dict) and any(isinstance(x, dict) for x in t.values())


def _merge(cur, v, add):
    """`_add` / `_remove` on one field. Nested fields ({{npcs}, {objects}}) merge per slot, flat ones as a list."""
    if _is_nested(v) or (_is_nested(cur) and not v):
        cur = dict(cur or {})
        for slot, lst in (v or {}).items():
            old = [x for x in (arr(cur.get(slot)) or []) if x is not None]
            new = [x for x in (arr(lst) or []) if x is not None]
            cur[slot] = old + [x for x in new if x not in old] if add else [x for x in old if x not in new]
        return cur
    old = [x for x in (arr(cur) or []) if x is not None]
    new = [x for x in (arr(v) or []) if x is not None]
    return old + [x for x in new if x not in old] if add else [x for x in old if x not in new]


def apply(src, store, env):
    m = re.search(r"function \w+:Load\(\)", src)
    for rid, fields in parse_table_at(src, src.index("return {", m.end()), env).items():
        if not (isinstance(fields, dict) and isinstance(rid, int)):
            continue
        rec = store.setdefault(str(rid), {})
        for k, v in fields.items():
            if not isinstance(k, str):
                continue
            if k.endswith("_add") or k.endswith("_remove"):
                rec[k.rsplit("_", 1)[0]] = _merge(rec.get(k.rsplit("_", 1)[0]), v, k.endswith("_add"))
            else:
                rec[k] = v


def load(folder):
    """(quests, items, npcs): dicts by ID string, fields by name, fixes applied."""
    folder = pathlib.Path(folder)

    def rd(name):
        return (folder / name).read_text(encoding="utf-8", errors="replace")

    sources = {kind: rd(spec[0]) for kind, spec in FILES.items()}
    keys = {kind: read_keys(sources[kind], FILES[kind][1]) for kind in FILES}
    env = make_env({"questKeys": keys["quest"], "itemKeys": keys["item"], "npcKeys": keys["npc"]}, rd(ZONES_FILE))
    out = {}
    for kind, (_, _, fixes) in FILES.items():
        store = base(sources[kind], keys[kind], env)
        for fname in fixes:
            apply(rd(fname), store, env)
        out[kind] = store
    return out["quest"], out["item"], out["npc"]
