#!/usr/bin/env python3
"""Boss and rare pins for the classic dungeon maps from creature spawn positions.

Bosses: matched by name (DungeonEncounter names from Quests/DungeonBosses.lua, enUS) to creature
templates; rares: creatures of rank 2/4 spawned in the instance. Position -> floor via the floor's world
region (Map/DungeonMapData.lua), x/y relative to the map art. Group encounters with no single creature
of that name (e.g. "The Seven") are left out and placed by hand (/mui pins, dev).
Output: Map/DungeonPinData.lua (ns.DUNGEON_PINS), keeps hand-placed pins for instances not generated here.
usage: python3 -I tools/build_dungeon_pins.py <spawns.sql.gz> [sd2_positions.tsv]"""
import json, gzip, re, sys, pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
DB = sys.argv[1]

def tuples(sql, table):
    """Yield value tuples of INSERT INTO `table` VALUES (...),(...);"""
    for m in re.finditer(r"INSERT INTO `%s` VALUES (.*?);\n" % table, sql, re.S):
        body = m.group(1); i = 0; n = len(body)
        while i < n:
            if body[i] != '(':
                i += 1; continue
            i += 1; row = []; cur = ''; q = False
            while i < n:
                c = body[i]
                if q:
                    if c == '\\': cur += body[i + 1]; i += 2; continue
                    if c == "'": q = False
                    else: cur += c
                elif c == "'": q = True
                elif c == ',': row.append(cur); cur = ''
                elif c == ')': row.append(cur); i += 1; break
                else: cur += c
                i += 1
            yield row

sql = gzip.open(DB, 'rt', encoding='utf-8', errors='replace').read()
cols = re.search(r"CREATE TABLE `creature_template` \((.*?)\n\)", sql, re.S).group(1)
names = re.findall(r"^\s+`(\w+)`", cols, re.M)
iE, iN, iM, iR = names.index('Entry'), names.index('Name'), names.index('ModelId1'), names.index('Rank')
templates = {}
for r in tuples(sql, 'creature_template'):
    templates[int(r[iE])] = (r[iN], int(r[iM]), int(r[iR]))
# random-entry spawns (id 0) carry their candidates in creature_spawn_entry
alt = {}
for r in tuples(sql, 'creature_spawn_entry'):
    alt.setdefault(int(r[0]), []).append(int(r[1]))
# spawn groups: guids of a group take one of the group's entries
gguids, gentries = {}, {}
for r in tuples(sql, 'spawn_group_spawn'):
    gguids.setdefault(int(r[0]), []).append(int(r[1]))
for r in tuples(sql, 'spawn_group_entry'):
    gentries.setdefault(int(r[0]), []).append(int(r[1]))
for gid, guids in gguids.items():
    for g in guids:
        alt.setdefault(g, []).extend(gentries.get(gid, []))
spawns = {}
for r in tuples(sql, 'creature'):
    pos = (float(r[4]), float(r[5]), float(r[6]))
    for entry in ([int(r[1])] if int(r[1]) else alt.get(int(r[0]), [])):
        spawns.setdefault(int(r[2]), []).append((entry,) + pos)
# objects that start a fight (gong, brazier, altar): stand-ins for summoned bosses, entry stored negative
gotemplates = {int(r[0]): r[3] for r in tuples(sql, 'gameobject_template')}
for r in tuples(sql, 'gameobject'):
    if int(r[1]) in gotemplates:
        spawns.setdefault(int(r[2]), []).append((-int(r[1]), float(r[4]), float(r[5]), float(r[6])))
# event bosses: summon positions from db scripts (command 10 = summon creature; no map, checked per floor)
summons = {}
for table in re.findall(r"CREATE TABLE `(dbscripts_on_\w+)`", sql):
    for r in tuples(sql, table):
        if r[3] == '10' and int(r[4]) in templates:
            summons.setdefault(int(r[4]), (float(r[15]), float(r[16]), float(r[17])))
# event bosses spawned by a trigger NPC's AI (action 32 = summon creature at a stored spot);
# last resort, only for bosses that neither a spawn, an alias nor a script summon places
aispots = {int(r[0]): (float(r[1]), float(r[2]), float(r[3])) for r in tuples(sql, 'creature_ai_summons')}
aisummons = {}
for r in tuples(sql, 'creature_ai_scripts'):
    for a in (12, 16, 20):
        if r[a] == '32' and int(r[a + 1]) in templates and int(r[a + 3]) in aispots:
            aisummons.setdefault(int(r[a + 1]), aispots[int(r[a + 3])])
# summon positions hard-coded in the server scripts (tools/sd2_positions.py output, optional 2nd arg)
if len(sys.argv) > 2:
    for line in open(sys.argv[2]):
        e, x, y, z = line.split()
        if int(e) in templates: summons.setdefault(int(e), (float(x), float(y), float(z)))

# floors per instance from the generated map data
maps = {}
text = (ROOT / "Map" / "DungeonMapData.lua").read_text(encoding="utf-8")
for m in re.finditer(r"\[(\d+)\] = \{(.*?)\n    \},", text, re.S):
    floors = []
    for f in re.finditer(r"region = \{ ([-\d., ]+) \}", m.group(2)):
        floors.append([float(v) for v in f.group(1).split(', ')])
    maps[int(m.group(1))] = floors
# mUI's own maps (tools/dungeonmaps/build_lua.py) replace Blizzard's floor regions where they exist
for m in re.finditer(r"ns\.DUNGEON_MAPS\[(\d+)\] = \{(.*?)\n\}", (ROOT / "Map" / "DungeonMapDataForever.lua").read_text(encoding="utf-8"), re.S):
    if int(m.group(1)) in maps:
        maps[int(m.group(1))] = [[float(v) for v in f.split(', ')] for f in re.findall(r"region = \{ ([-\d., ]+) \}", m.group(2))]
# WMO group boxes with their floors (tools/dungeonmaps/buildmap.py): a spawn stands in the smallest box around it
GROUPS = {}
for f in (ROOT / "tools" / "dungeonmaps" / "groups").glob("*.json"):
    GROUPS[int(f.stem)] = json.loads(f.read_text())
bosses = {}
for m in re.finditer(r"\[(\d+)\] = \{ (.*?) \},\n", (ROOT / "Quests" / "DungeonBosses.lua").read_text(encoding="utf-8")):
    bosses[int(m.group(1))] = re.findall(r'\{ (\d+), "((?:[^"\\]|\\.)*)", "(?:[^"\\]|\\.)*" \}', m.group(2))

def place(floors, x, y, z, slack=100, inst=None):
    """Best floor for a world position: the floor of the WMO group it stands in (when known), else
    inside the region (small slack, clamped), nearest Z first."""
    best = None
    inside = [g for g in GROUPS.get(inst, []) if g['box'][0] - 1 <= x <= g['box'][3] + 1 and g['box'][1] - 1 <= y <= g['box'][4] + 1
              and g['box'][2] - 3 <= z <= g['box'][5] + 1]
    if inside:
        g = min(inside, key=lambda g: (g['box'][3] - g['box'][0]) * (g['box'][4] - g['box'][1]) * (g['box'][5] - g['box'][2]))
        i = g['floors'][0] - 1; x1, y1, z1, x2, y2, z2 = floors[i]
        return ((0, 0), i, min(max((y2 - y) / (y2 - y1), 0.02), 0.98), min(max((x2 - x) / (x2 - x1), 0.02), 0.98))
    for i, (x1, y1, z1, x2, y2, z2) in enumerate(floors):
        off = max(x1 - x, x - x2, y1 - y, y - y2, 0)
        if off > slack: continue
        dz = 0 if z1 <= z <= z2 else min(abs(z - z1), abs(z - z2))
        u = min(max((y2 - y) / (y2 - y1), 0.02), 0.98)
        v = min(max((x2 - x) / (x2 - x1), 0.02), 0.98)
        if best is None or (off, dz) < best[0]: best = ((off, dz), i, u, v)
    return best

# encounters without a creature of that name: a member/stand-in at the fight's place
ALIAS = {
    "Sneed": ["Sneed's Shredder"], "The Lost Dwarves": ["Baelog"], "Weaver": ["Hazzas"],
    "Dreamscythe": ["Morphaz"], "Ring of Law": ["High Justice Grimstone", "Anub'shiah", "Gorosh the Dervish"],
    "The Vault": ["Watchman Doomgrip"], "The Seven": ["Doom'rel"], "Ras Frostwhisperer": ["Ras Frostwhisper"],
    "Edge of Madness": ["Gri'lek", "Hazza'rah", "Renataki", "Wushoolay"], "Balnazzar": ["Grand Crusader Dathrohan"],
    "Silithid Royalty": ["Lord Kri", "Princess Yauj", "Vem"], "Twin Emperors": ["Emperor Vek'lor", "Emperor Vek'nilash"],
    "The Four Horsemen": ["Thane Korth'azz", "Highlord Mograine", "Lady Blaumeux", "Sir Zeliek"],
    "Geilhast": ["Gelihast", "Shrine of Gelihast"], "Avatar of Hakkar": ["Shade of Hakkar", "Altar of Hakkar"],
    "Tuten'kash": ["Gong"], "Gizrul the Slavener": ["Halycon"], "Lord Valthalak": ["Brazier of Beckoning"],
    "Kirtonos": ["Brazier of the Herald"], "Kormok": ["Brazier of Invocation"], "Ouro": ["Ouro Spawner"],
    "Ezra Grimm": ["Fras Siabi"], "Lord Hel'nurath": ["Warlock Mount Ritual Circle"],
}
byDisplay = {}
for entry, (n, disp, rank) in templates.items():
    if disp: byDisplay.setdefault(n.lower(), disp)
out = {}
report = []
for inst, floors in sorted(maps.items()):
    pins = []
    here = spawns.get(inst, [])
    byname = {}
    for entry, x, y, z in here:
        n = templates[entry][0] if entry in templates else gotemplates.get(-entry) if entry < 0 else None
        if n: byname.setdefault(n.lower(), []).append((entry, x, y, z))
    bossNames = {n.lower() for _, n in bosses.get(inst, [])}
    for enc, name in bosses.get(inst, []):
        hit = None
        for want in [name] + ALIAS.get(name, []):
            hit = byname.get(want.lower())
            if not hit:
                for entry, pos in summons.items():
                    if templates[entry][0].lower() == want.lower() and place(floors, *pos, inst=inst):
                        hit = [(entry,) + pos]; break
            if hit: break
        if not hit:
            for entry, pos in aisummons.items():
                if templates[entry][0].lower() == name.lower() and place(floors, *pos, inst=inst):
                    hit = [(entry,) + pos]; break
        if not hit:
            # name drift between DungeonEncounter and the DB (e.g. "Frostwhisperer"/"Frostwhisper")
            first = name.lower().split()[0]
            for key, h in byname.items():
                if key.split()[0] == first and len(first) > 3 and h[0][0] > 0 and templates[h[0][0]][2] in (1, 3):
                    hit = h; break
        if not hit:
            report.append(f"{inst}: no spawn for boss '{name}'"); continue
        entry, x, y, z = hit[0]
        p = place(floors, x, y, z, inst=inst)
        if not p:
            report.append(f"{inst}: '{name}' outside all floors"); continue
        disp = byDisplay.get(name.lower()) or (templates[entry][1] if entry > 0 else 0)
        pins.append(('boss', int(enc), p[1] + 1, p[2], p[3], disp, None))
    seen = set()
    for entry, x, y, z in here:
        t = templates.get(entry)
        if entry < 0 or not t or t[2] not in (2, 4) or entry in seen or t[0].lower() in bossNames: continue
        seen.add(entry)
        p = place(floors, x, y, z, inst=inst)
        if p: pins.append(('rare', entry, p[1] + 1, p[2], p[3], t[1], t[0]))
    if pins: out[inst] = pins

def lua(s): return '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'
lines = ["-- GENERATED by tools/build_dungeon_pins.py - plus hand-placed",
         "-- pins from /mui pins (dev). [instanceMapID] = { { kind, id, floor, x, y, display, name }, ... }",
         "-- kind \"boss\" (id = DungeonEncounter ID) or \"rare\" (id = NPC ID); x/y relative to the map art;",
         "-- display = creature display ID for the round portrait.",
         "local _, ns = ...", "", "ns.DUNGEON_PINS = {"]
for inst, pins in out.items():
    rows = []
    for kind, pid, fl, x, y, disp, name in pins:
        rows.append('{ kind = "%s", id = %d, floor = %d, x = %.4f, y = %.4f, display = %d%s }' % (
            kind, pid, fl, x, y, disp, (', name = ' + lua(name)) if name else ''))
    lines.append("    [%d] = {\n        %s,\n    }," % (inst, ",\n        ".join(rows)))
lines.append("}")
(ROOT / "Map" / "DungeonPinData.lua").write_text("\n".join(lines) + "\n", encoding="utf-8")
print("instances:", len(out), "pins:", sum(len(p) for p in out.values()))
print("\n".join(report))
