#!/usr/bin/env python3
"""Module safety check for the base + modules split (feature/modules).

Every Lua file belongs to one target addon (BASE or a MeredanUI_<Area> module, see MAP/FILE_MAP).
A module may use what the base defines, what it defines itself and what its declared dependencies
(DEPS) define. Any other `ns.X` it uses comes from a module that can be switched off, so the use
must be guarded (`if ns.X then`, `ns.X and ...`, `if not ns.X then return end`). Unguarded uses
are reported: they would be a Lua error for a player who disabled that module.

  python3 tools/modules.py            report (exit 1 when unguarded uses exist)
  python3 tools/modules.py --summary  counts per module pair only
  python3 tools/modules.py --unmapped files without a target
"""
import os
import re
import sys
from collections import defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = "MeredanUI"

# folder -> target addon (files not listed in FILE_MAP)
MAP = {
    "Core": BASE, "Config": BASE, "Locales": BASE, "Data": BASE,
    "UnitFrames": "MeredanUI_UnitFrames", "Auras": "MeredanUI_UnitFrames",
    "NamePlates": "MeredanUI_Nameplates",
    "ActionBars": "MeredanUI_ActionBars",
    "Bags": "MeredanUI_Bags",
    "Loot": "MeredanUI_Loot",
    "Map": "MeredanUI_Map",
    "Quests": "MeredanUI_Quests",
    "NPC": "MeredanUI_NPC",
    "Character": "MeredanUI_Character", "Collections": "MeredanUI_Character",
    "Talents": "MeredanUI_Spellbook",
    "Chat": "MeredanUI_Chat", "Social": "MeredanUI_Chat",
    "Minimap": "MeredanUI_Minimap", "InfoBars": "MeredanUI_Minimap",
    "Toasts": "MeredanUI_Toasts",
    "DamageMeter": "MeredanUI_Combat", "BossMods": "MeredanUI_Combat", "CombatText": "MeredanUI_Combat",
    "AuctionHouse": "MeredanUI_AuctionHouse",
    "Tooltip": "MeredanUI_Tooltip",
    "Upgrades": "MeredanUI_Upgrades",
    "Skins": "MeredanUI_Skins",
    "AFK": "MeredanUI_Extras",
}
# single files that go elsewhere than their folder
FILE_MAP = {
    "Core/Comfort.lua": "MeredanUI_Extras",
    "Core/Quiet.lua": "MeredanUI_Extras",
    "Config/WeightsEditor.lua": "MeredanUI_Upgrades",
    "NPC/Professions.lua": "MeredanUI_Professions",
    "NPC/CraftData.lua": "MeredanUI_CraftQueue",
    "NPC/CraftQueue.lua": "MeredanUI_CraftQueue",
    "NPC/AutoQuest.lua": "MeredanUI_Quests",
    "Character/Wishlist.lua": "MeredanUI_Map",
    "Skins/Kit.lua": BASE,
    "NPC/NpcWindow.lua": BASE,  # shared window kit (parchment, header, drag, fixed spot)
    "Skins/Immersion.lua": "MeredanUI_AddonSkins",
    "Toasts/RareScanner.lua": "MeredanUI_AddonSkins",
}
# module -> modules it needs (TOC Dependencies); their ns.X may be used unguarded
DEPS = {
    "MeredanUI_CraftQueue": {"MeredanUI_Professions"},
}
SKIP_DIRS = {"libs", "Libs", "tools", "Media", "docs", ".git", ".github"}

DEF_RE = re.compile(r"^\s*(?:function\s+ns[.:](\w+)|ns\.(\w+)\s*=(?!=))", re.M)
USE_RE = re.compile(r"ns[.:](\w+)")


def target(rel):
    if rel in FILE_MAP:
        return FILE_MAP[rel]
    return MAP.get(rel.split("/")[0])


def lua_files():
    for root, dirs, files in os.walk(ROOT):
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
        for f in files:
            if f.endswith(".lua"):
                yield os.path.relpath(os.path.join(root, f), ROOT).replace(os.sep, "/")


def strip_comment(line):
    i = line.find("--")
    return line if i < 0 else line[:i]


MODULE_GUARD_RE = re.compile(r'ModuleLoaded\(\s*"(\w+)"\s*\)|\bmodule\s*=\s*"(\w+)"')
PAGE_START_RE = re.compile(r'^\s*key\s*=\s*"\w+",\s*label\s*=')


def module_guarded(lines, i, defs):
    """True when the use sits under ns.ModuleLoaded("<Area>") of a module that defines it, or inside a
    settings page declared with module = "<Area>" (Config/Options.lua skips such pages)."""
    want = {d[len("MeredanUI_"):] for d in defs if d.startswith("MeredanUI_")}
    for j in range(i, max(-1, i - 400), -1):
        line = strip_comment(lines[j])
        for m in MODULE_GUARD_RE.finditer(line):
            if (m.group(1) or m.group(2)) in want:
                return True
        if j < i and PAGE_START_RE.match(line):
            return False  # start of this page reached without a matching module
    return False


def guarded(lines, i, name):
    """True when the use on line i is protected by a nil check on ns.name nearby."""
    pat = re.compile(r"(\bif\s+(not\s+)?ns[.:]%s\b|\bns[.:]%s\s+and\b|\band\s+ns[.:]%s\b|\bns[.:]%s\s*~=\s*nil)"
                     % ((re.escape(name),) * 4))
    line = strip_comment(lines[i])
    if pat.search(line):
        return True
    # enclosing `if ns.X then` block or an early `if not ns.X then return end` above (same function)
    depth = 0
    for j in range(i - 1, max(-1, i - 80), -1):
        prev = strip_comment(lines[j])
        if re.match(r"^\s*(local\s+)?function\b", prev) and depth == 0:
            return bool(pat.search(prev))
        if pat.search(prev):
            return True
    return False


def main():
    args = set(sys.argv[1:])
    files = sorted(lua_files())
    owner = {}
    unmapped = []
    texts = {}
    for rel in files:
        t = target(rel)
        if not t:
            unmapped.append(rel)
            continue
        with open(os.path.join(ROOT, rel), encoding="utf-8", errors="ignore") as fh:
            texts[rel] = fh.read()
        for m in DEF_RE.finditer(texts[rel]):
            owner.setdefault(m.group(1) or m.group(2), set()).add(t)
    if "--unmapped" in args:
        print("\n".join(unmapped) or "all files mapped")
        return 0
    problems = defaultdict(list)
    for rel, text in texts.items():
        mod = target(rel)
        allowed = {BASE, mod} | DEPS.get(mod, set())
        lines = text.split("\n")
        for i, raw in enumerate(lines):
            code = strip_comment(raw)
            for m in USE_RE.finditer(code):
                name = m.group(1)
                defs = owner.get(name)
                if not defs or defs & allowed:
                    continue
                if guarded(lines, i, name) or module_guarded(lines, i, defs):
                    continue
                problems[(mod, "/".join(sorted(defs)))].append((rel, i + 1, name))
    total = sum(len(v) for v in problems.values())
    for (mod, src), items in sorted(problems.items(), key=lambda kv: -len(kv[1])):
        print(f"{mod} uses {src}: {len(items)}")
        if "--summary" not in args:
            for rel, ln, name in items:
                print(f"    {rel}:{ln}  ns.{name}")
    if unmapped:
        print(f"\n{len(unmapped)} file(s) without a target (--unmapped lists them)")
    print(f"\nModule check: {total} unguarded use(s) of another module")
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main())
