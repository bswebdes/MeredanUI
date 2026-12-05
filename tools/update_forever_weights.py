#!/usr/bin/env python3
"""Forever Pawn: write stat weights per class and talent tree to Upgrades/ForeverWeights.lua.

Sources:
  * WoWSims Forever (github.com/wowsims/forever, MIT): EP presets in ui/specs/<class>/<spec>/presets.ts
  * Forever Codex (gevil.github.io/forever-codex): "weights" of each simulated build (Mage, Warlock),
    median per talent tree

Specs without their own simulation get the values of a similar role (see FALLBACK_NOTES).

Next step (not done): rank and rate items with the same depth as Forever Leveling BiS - proc and on-use
effects, set bonuses and the hit cap measured in WoWSims, and weights per level bracket. WoWSims only has
level-60 presets, so per-bracket weights need a model of their own.

Usage (in the MeredanUI folder):  python3 tools/update_forever_weights.py [target]
"""
import json
import re
import statistics
import sys
import urllib.request

WOWSIMS = "https://raw.githubusercontent.com/wowsims/forever/master/ui/specs/"
CODEX = "https://raw.githubusercontent.com/Gevil/forever-codex/HEAD/{}/index.html"
USER_AGENT = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
              "(KHTML, like Gecko) Chrome/131.0 Safari/537.36")

# WoWSims key -> MUI key (ratings stay ratings; *_pct = per 1 %)
WOWSIMS_KEYS = {
    "StatStrength": "str", "StatAgility": "agi", "StatStamina": "sta", "StatIntellect": "int",
    "StatSpirit": "spi", "StatAttackPower": "ap", "StatRangedAttackPower": "rap",
    "StatSpellDamage": "sp", "StatHealingPower": "heal", "StatMP5": "mp5",
    "StatHitRating": "hit", "StatCritRating": "crit", "StatHasteRating": "haste",
    "StatExpertiseRating": "exp", "StatArmorPenetration": "arp", "StatSpellPiercing": "spellpen",
    "StatDefenseRating": "def", "StatDodgeRating": "dodge", "StatParryRating": "parry",
    "StatBlockValue": "blockvalue", "StatArmor": "armor", "StatBonusArmor": "armor",
    "StatFireDamage": "fire", "StatFrostDamage": "frost", "StatShadowDamage": "shadow",
    "StatArcaneDamage": "arcane", "StatNatureDamage": "nature", "StatHolyDamage": "holy",
    "PseudoStatMainHandDps": "mhdps", "PseudoStatOffHandDps": "ohdps", "PseudoStatRangedDps": "rangeddps",
    "PseudoStatMeleeHitPercent": "hit_pct", "PseudoStatMeleeCritPercent": "crit_pct",
    "PseudoStatSpellHitPercent": "spellhit_pct", "PseudoStatSpellCritPercent": "spellcrit_pct",
    "PseudoStatMeleeHastePercent": "haste_pct", "PseudoStatSpellHastePercent": "spellhaste_pct",
    "PseudoStatExpertisePercent": "exp_pct", "StatBlockRating": "block",
    "PseudoStatFeralCombatSkill": "feral",
}
CODEX_KEYS = {
    "Strength": "str", "Agility": "agi", "Stamina": "sta", "Intellect": "int", "Spirit": "spi",
    "AttackPower": "ap", "RangedAttackPower": "rap", "HitRating": "hit", "CritRating": "crit",
    "HasteRating": "haste", "ArmorPenetration": "arp", "ExpertiseRating": "exp", "MP5": "mp5",
    "SpellDamage": "sp", "FireDamage": "fire", "FrostDamage": "frost", "ShadowDamage": "shadow",
    "ArcaneDamage": "arcane", "NatureDamage": "nature", "HolyDamage": "holy", "SpellPiercing": "spellpen",
}

# Class -> talent tree (1-3, Classic order) -> (file, constant), or "codex:<page>"
SPECS = {
    "WARRIOR": {1: ("warrior/dps/presets.ts", "PreBiSArmsEpWeights"),
                2: ("warrior/dps/presets.ts", "PreBiSFuryEpWeights"),
                3: ("warrior/protection/presets.ts", "PreBiSBalancedEpWeights")},
    "ROGUE": {1: ("rogue/dps/presets.ts", "EP_PRESET_ASSASSINATION"),
              2: ("rogue/dps/presets.ts", "EP_PRESET_COMBAT_SINISTER"),
              3: ("rogue/dps/presets.ts", "EP_PRESET_SUBTLETY")},
    "PRIEST": {1: ("priest/healer/presets.ts", "DiscRaidHealingEpWeights"),
               2: ("priest/healer/presets.ts", "HolyRaidHealingEpWeights"),
               3: ("priest/dps/presets.ts", "ShadowEpWeights")},
    "DRUID": {1: ("druid/balance/presets.ts", "DefaultEpWeights"),
              2: ("druid/feral_ep.ts", "CatEp"),
              "bear": ("druid/feral_ep.ts", "BearEp"),  # Feral in bear form (last form used)
              3: ("priest/healer/presets.ts", "HolyRaidHealingEpWeights")},
    "SHAMAN": {1: ("shaman/elemental/presets.ts", "DefaultEpWeights"),
               2: ("shaman/enhancement/presets.ts", "PreBiSEpWeights"),
               3: ("priest/healer/presets.ts", "HolyRaidHealingEpWeights")},
    "PALADIN": {1: ("priest/healer/presets.ts", "HolyRaidHealingEpWeights"),
                2: ("warrior/protection/presets.ts", "PreBiSBalancedEpWeights"),
                3: ("paladin/retribution/presets.ts", "UnsealedWrathEpWeights")},
    # BM and MM shoot from range (WoWSims runs both builds on the turret set); the WoWSims
    # default and only weave build is Survival.
    "HUNTER": {1: ("hunter/dps/presets.ts", "TurretEpWeights"),
               2: ("hunter/dps/presets.ts", "TurretEpWeights"),
               3: ("hunter/dps/presets.ts", "WeaveEpWeights")},
    "MAGE": "codex:mage", "WARLOCK": "codex:warlock",
}
# Healers like Holy Priest, tank like Prot Warrior
FALLBACK_NOTES = {("DRUID", 3), ("SHAMAN", 3), ("PALADIN", 1), ("PALADIN", 2)}
TREE_NAMES = {"MAGE": ("Arcane", "Fire", "Frost"), "WARLOCK": ("Affliction", "Demonology", "Destruction")}

_cache = {}


def fetch(url):
    if url not in _cache:
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=30) as r:
            _cache[url] = r.read().decode("utf-8", "replace")
    return _cache[url]


def balanced(text, start):
    """Text from the first '(' at start up to the matching ')'."""
    i = text.index("(", start)
    depth = 0
    for j in range(i, len(text)):
        if text[j] == "(":
            depth += 1
        elif text[j] == ")":
            depth -= 1
            if depth == 0:
                return text[i:j + 1]
    raise ValueError("unbalanced")


def wowsims_weights(path, const):
    text = fetch(WOWSIMS + path)
    m = re.search(r"export const " + re.escape(const) + r"\s*=", text)
    if not m:
        raise SystemExit(f"{const} not found in {path}")
    body = balanced(text, m.end())
    weights = {}
    for name, value in re.findall(r"\[(?:Pseudo)?Stat\.(\w+)\]\s*:\s*(-?[\d.]+)", body):
        key = WOWSIMS_KEYS.get(name)
        if key:
            # StatArmor + StatBonusArmor both map to "armor": same weight listed twice, not additive
            weights[key] = max(weights.get(key, 0), float(value))
    if not weights:
        raise SystemExit(f"{const} in {path}: no weights read")
    if "rap" in weights:
        # In WoWSims "+N Attack Power" on gear is melee AND ranged attack power; MUI reads it as "ap" only
        weights["ap"] = weights.get("ap", 0) + weights["rap"]
        if "rangeddps" in weights:
            # Ranged spec: no melee DPS weight means the melee weapon is never swung (0 stops the AP*14 fallback)
            weights.setdefault("mhdps", 0.0)
    return weights


def codex_builds(cls):
    """(tree 1-3, weights) per simulated build; tree = most points, as the addon decides."""
    text = fetch(CODEX.format(cls))
    i = text.index("const D=") + len("const D=")
    data, _ = json.JSONDecoder().raw_decode(text[i:])
    builds = []
    for entry in data["entries"]:
        weights, points = entry.get("weights"), (entry.get("spec") or {}).get("points")
        if weights and points and len(points) == 3:
            builds.append((points.index(max(points)) + 1, weights))
    if not builds:
        raise SystemExit(f"Codex {cls}: no builds")
    return builds


def codex_median(builds):
    keys = {CODEX_KEYS[k] for b in builds for k in b if k in CODEX_KEYS}
    out = {}
    for key in keys:
        values = [sum(v for k, v in b.items() if CODEX_KEYS.get(k) == key) for b in builds]
        out[key] = statistics.median(values)
    return out


def lua_table(weights):
    # Keep an explicit mhdps = 0 (switches off the weapon DPS fallback)
    parts = [f"{k} = {round(v, 4)}" for k, v in sorted(weights.items()) if abs(v) > 1e-9 or k == "mhdps"]
    return "{ " + ", ".join(parts) + " }"


def main():
    lines = [
        "-- GENERATED by tools/update_forever_weights.py - do not edit by hand.",
        "-- Forever Pawn: stat weights per class and talent tree (1-3).",
        "-- Sources: WoWSims Forever (MIT) EP presets, Forever Codex (median of simulated builds per tree).",
        "-- Units: ratings per rating point, *_pct per 1 %, *dps per 1 weapon DPS.",
        "local _, ns = ...",
        "",
        "ns.FOREVER_WEIGHTS = {",
    ]
    for cls, spec in SPECS.items():
        lines.append(f"    {cls} = {{")
        if isinstance(spec, str):
            builds = codex_builds(spec.split(":")[1])
            for tree in (1, 2, 3):
                own = [w for t, w in builds if t == tree]
                name = TREE_NAMES[cls][tree - 1]
                if own:
                    note = f"Codex, median of {len(own)} {name} builds"
                else:
                    own, note = [w for _, w in builds], f"Codex, median of all {len(builds)} builds (no {name} build)"
                lines.append(f"        [{tree}] = {lua_table(codex_median(own))}, -- {note}")
        else:
            for tree, (path, const) in spec.items():
                if (cls, tree) in FALLBACK_NOTES:
                    note = " -- FALLBACK (no own simulation)"
                else:
                    note = f" -- WoWSims {const}" if cls == "HUNTER" else ""
                label = f"[{tree}]" if isinstance(tree, int) else tree
                lines.append(f"        {label} = {lua_table(wowsims_weights(path, const))},{note}")
        lines.append("    },")
    lines.append("}")
    out = "\n".join(lines) + "\n"
    target = sys.argv[1] if len(sys.argv) > 1 else "Upgrades/ForeverWeights.lua"
    with open(target, "w", encoding="utf-8") as f:
        f.write(out)
    print(out)


if __name__ == "__main__":
    main()
