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
    "DamageMeter": "MeredanUI_Combat", "CombatText": "MeredanUI_Combat",
    "AuctionHouse": "MeredanUI_AuctionHouse",
    "Tooltip": "MeredanUI_Tooltip",
    "Upgrades": "MeredanUI_Upgrades",
    "Skins": "MeredanUI_Skins",
    "AFK": "MeredanUI_Extras",
    "Themes": "MeredanUI_Themes",
}
# single files that go elsewhere than their folder
FILE_MAP = {
    "Core/Comfort.lua": "MeredanUI_Extras",
    "Core/Quiet.lua": "MeredanUI_Extras",
    "Config/WeightsEditor.lua": "MeredanUI_Upgrades",
    "NPC/Professions.lua": "MeredanUI_Professions",
    "NPC/CraftData.lua": "MeredanUI_Professions",
    "NPC/CraftQueue.lua": "MeredanUI_Professions",
    "NPC/AutoQuest.lua": "MeredanUI_Quests",
    "Character/Wishlist.lua": "MeredanUI_Character",  # a character window tab; the map's loot list stars ask for it
    "Skins/Kit.lua": BASE,
    "Tooltip/Section.lua": BASE,
    "Core/Test.lua": "MeredanUI_UnitFrames",  # unit frame test mode (preview of frames, group, threat)  # tooltip section helper used by many modules
    "NPC/NpcWindow.lua": BASE,  # shared window kit (parchment, header, drag, fixed spot)
    "Skins/Immersion.lua": "MeredanUI_Immersion",
}
# module -> other addons it needs (TOC Dependencies): it only loads with them
EXTERNAL_DEPS = {}  # none: a hard dependency on a missing addon makes WoW warn at every login
# module -> other addons that load first when installed (TOC OptionalDeps)
EXTERNAL_OPTIONAL = {
    "MeredanUI_BossMods": ["DBM-Core", "BigWigs"],
    # integrations: load after their addon; the module itself sleeps when the addon isn't loaded
    "MeredanUI_Questie": ["Questie"],
    "MeredanUI_RareScanner": ["RareScanner"],
    "MeredanUI_Bagnon": ["Bagnon"],
    "MeredanUI_Details": ["Details"],
    "MeredanUI_Plater": ["Plater"],
    "MeredanUI_Immersion": ["Immersion"],
    "MeredanUI_RestedXP": ["RXPGuides"],
}
# module -> modules it needs (TOC Dependencies); their ns.X may be used unguarded
DEPS = {
}
# Load order of the modules = the order their files had in the single addon's TOC (before the split).
# Each module lists every module before it as OptionalDeps, so login handlers keep running in the same
# order as before (WoW otherwise loads them alphabetically). A hard dependency (DEPS) wins: no cycles.
ORDER = [
    "MeredanUI_Themes", "MeredanUI_Extras", "MeredanUI_UnitFrames", "MeredanUI_Minimap", "MeredanUI_ActionBars",
    "MeredanUI_Bags", "MeredanUI_Bagnon", "MeredanUI_Loot", "MeredanUI_Skins", "MeredanUI_Immersion", "MeredanUI_NPC",
    "MeredanUI_Spellbook", "MeredanUI_Questie", "MeredanUI_Quests", "MeredanUI_Professions",
    "MeredanUI_Map", "MeredanUI_RestedXP", "MeredanUI_Chat", "MeredanUI_Character", "MeredanUI_AuctionHouse", "MeredanUI_Upgrades",
    "MeredanUI_Tooltip", "MeredanUI_Nameplates", "MeredanUI_Plater", "MeredanUI_Toasts", "MeredanUI_RareScanner",
    "MeredanUI_BossMods", "MeredanUI_Combat", "MeredanUI_Details", "MeredanUI_Dev",
]


def _optional_deps():
    result = {}
    for i, mod in enumerate(ORDER):
        earlier = set(ORDER[:i])
        # no cycle: skip modules that (directly) need this one
        earlier -= {other for other, needs in DEPS.items() if mod in needs}
        earlier -= DEPS.get(mod, set())  # already a hard dependency
        result[mod] = earlier
    return result
OPTIONAL_DEPS = _optional_deps()

SKIP_DIRS = {"libs", "Libs", "tools", "Media", "docs", ".git", ".github"}

DEF_RE = re.compile(r"^\s*(?:function\s+ns[.:](\w+)|ns\.(\w+)\s*=(?!=))", re.M)
USE_RE = re.compile(r"ns[.:](\w+)")


def target(rel):
    first = rel.split("/")[0]
    if first.startswith(BASE + "_"):
        return first  # already its own addon folder (MeredanUI_<Area>/...)
    if rel in FILE_MAP:
        return FILE_MAP[rel]
    return MAP.get(first)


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
NEEDS_RE = re.compile(r"mui:needs\s+(\w+)")
PAGE_START_RE = re.compile(r'^\s*key\s*=\s*"\w+",\s*label\s*=')


def module_guarded(lines, i, defs):
    """True when the use sits under ns.ModuleLoaded("<Area>") of a module that defines it, or inside a
    settings page declared with module = "<Area>" (Config/Options.lua skips such pages)."""
    want = {d[len("MeredanUI_"):] for d in defs if d.startswith("MeredanUI_")}
    # helper only called from guarded code: "-- mui:needs <Area>" on its top-level function line
    for j in range(i, max(-1, i - 200), -1):
        raw = lines[j]
        m = NEEDS_RE.search(raw)
        if m and m.group(1) in want:
            return True
        if re.match(r"^(local\s+)?function\b", raw):
            break
    for j in range(i, max(-1, i - 400), -1):
        line = strip_comment(lines[j])
        for m in MODULE_GUARD_RE.finditer(line):
            if (m.group(1) or m.group(2)) in want:
                return True
        if j < i and PAGE_START_RE.match(line):
            return False  # start of this page reached without a matching module
    return False


# local helpers that already check ns.<name> (e.g. Tracker's QuestieOn(key): ns.Questie and ...)
HELPER_GUARDS = {"Questie": ["QuestieOn"]}


def guarded(lines, i, name):
    """True when the use on line i is protected by a nil check on ns.name nearby."""
    helpers = HELPER_GUARDS.get(name)
    if helpers:
        hpat = re.compile(r"\b(%s)\(" % "|".join(helpers))
        for j in range(i, max(-1, i - 6), -1):
            if hpat.search(strip_comment(lines[j])) and re.search(r"\bif\b|\band\b", strip_comment(lines[j])):
                return True
    n = re.escape(name)
    v = n + r"\b(?!\s*[.:(\[])"  # the value itself, not ns.X.y / ns.X() (those break when ns.X is nil)
    pat = re.compile(r"(\b(else)?if\s+(not\s+)?\(?\s*ns[.:]%s|\bnot\s+ns[.:]%s|\bns[.:]%s\s+and\b|\band\s+ns[.:]%s"
                     r"|\bns[.:]%s\s*~=\s*nil)" % (v, v, n, v, n))
    line = strip_comment(lines[i])
    if pat.search(line):
        return True
    # enclosing `if ns.X then` block or an early `if not ns.X then return end` above (same function)
    depth = 0
    for j in range(i - 1, max(-1, i - 80), -1):
        prev = strip_comment(lines[j])
        # closures inherit the guards around the code that creates them: only a top-level function ends
        if re.match(r"^(local\s+)?function\b", prev) and depth == 0:
            return bool(pat.search(prev))
        if pat.search(prev):
            return True
    return False


def risky(code, m):
    """A missing ns.X only breaks when it is called, indexed, iterated or kept in a local for later.
    Passing the (nil) value on, e.g. Setter("key", ns.Update), is harmless."""
    after = code[m.end():].lstrip()
    if after.startswith("or ") or after.startswith("or("):
        return False  # ns.X or default
    if after[:1] in ("(", ".", "[", ":", '"', "{"):
        return True
    before = code[:m.start()].rstrip()
    if before.endswith(("ipairs(", "pairs(", "#", "unpack(")):
        return True
    if re.match(r"^\s*local\s+[\w, ]+=\s*$", code[:m.start()]) or re.search(r"\blocal\s+\w+\s*=\s*$", before):
        return True
    if re.match(r"^\s*local\s+[\w, ]+=", code):  # local a, b = x, ns.X
        return True
    return False


def alias_checked(lines, i, code):
    """`local q = ns.X` followed within 3 lines by a nil check on q (if not q / q and / if q), or marked
    "-- mui:optional" when every use of q is checked (e.g. a module tab added only `if q then`)."""
    if "mui:optional" in lines[i]:
        return True
    m = re.search(r"\blocal\s+(\w+)\s*=\s*ns[.:]\w+\s*$", code)
    if not m:
        return False
    alias = re.escape(m.group(1))
    check = re.compile(r"\bif\s+not\s*\(?\s*%s\b|\b%s\s+and\b|\bif\s+%s\b|\band\s+%s\b" % (alias, alias, alias, alias))
    return any(check.search(strip_comment(l)) for l in lines[i + 1:i + 4])


STRING_RE = re.compile(r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'')
TOKEN_RE = re.compile(r"\b(function|if|do|repeat|end|until)\b")
HOOK_RE = re.compile(r'hooksecurefunc\(\s*ns\s*,\s*"(\w+)"')


def load_time_uses(lines):
    """(line index, name) of ns.X uses and hooks that run while the file loads, i.e. outside every
    function body (inline functions on the same line count as function bodies)."""
    stack, found = [], []
    for i, raw in enumerate(lines):
        code = STRING_RE.sub(lambda m: '"' + "_" * (len(m.group(0)) - 2) + '"', strip_comment(raw))
        hooks = {m.start(): m.group(1) for m in HOOK_RE.finditer(strip_comment(raw))}
        events = [(m.start(), "tok", m.group(1)) for m in TOKEN_RE.finditer(code)]
        events += [(m.start(), "use", m.group(1)) for m in USE_RE.finditer(code)]
        events += [(pos, "use", name) for pos, name in hooks.items()]
        for _, kind, val in sorted(events, key=lambda e: e[0]):
            if kind == "tok":
                if val in ("end", "until"):
                    if stack:
                        stack.pop()
                else:
                    stack.append(val)
            elif "function" not in stack:
                found.append((i, val))
    return found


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
                if not risky(code, m):
                    continue
                if alias_checked(lines, i, code):
                    continue
                defs = owner.get(name)
                if not defs or defs & allowed:
                    continue
                if guarded(lines, i, name) or module_guarded(lines, i, defs):
                    continue
                problems[(mod, "/".join(sorted(defs)))].append((rel, i + 1, name))
    # load order: code that runs while a file loads only sees modules that loaded before it. A module
    # loads after the base and after its TOC (Optional)Dependencies - anything else is luck.
    loadorder = []
    for rel, text in texts.items():
        mod = target(rel)
        if mod == BASE:
            continue
        before = {BASE, mod} | DEPS.get(mod, set()) | OPTIONAL_DEPS.get(mod, set())
        lines = text.split("\n")
        for i, name in load_time_uses(lines):
            defs = owner.get(name)
            if defs and not defs & before:
                loadorder.append((rel, i + 1, name, "/".join(sorted(defs))))
    # hooks by name: hooksecurefunc(ns, "X") errors when ns.X does not exist
    for rel, text in texts.items():
        mod = target(rel)
        allowed = {BASE, mod} | DEPS.get(mod, set())
        lines = text.split("\n")
        for i, raw in enumerate(lines):
            for name in HOOK_RE.findall(strip_comment(raw)):
                defs = owner.get(name)
                if defs and not defs & allowed and not guarded(lines, i, name) and not module_guarded(lines, i, defs):
                    problems[(mod, "/".join(sorted(defs)))].append((rel, i + 1, name + " (hook)"))
    # global frame names (CreateFrame(type, "MeredanUIxyz")) used by another module: nil when its owner is off
    gdefs = {}
    for rel, text in texts.items():
        for m in re.finditer(r'CreateFrame\(\s*"\w+"\s*,\s*"(MeredanUI\w+)"', text):
            gdefs.setdefault(m.group(1), set()).add(target(rel))
    for rel, text in texts.items():
        mod = target(rel)
        allowed = {BASE, mod} | DEPS.get(mod, set())
        lines = text.split("\n")
        for i, raw in enumerate(lines):
            code = STRING_RE.sub('""', strip_comment(raw))  # names inside strings are text, not frames
            for m in re.finditer(r'(?<![\w"])(MeredanUI\w+)\b', code):
                name = m.group(1)
                defs = gdefs.get(name)
                if not defs or defs & allowed or not risky(code, m):
                    continue
                pat = re.compile(r"\b(else)?if\s+(not\s+)?\(?\s*%s\b(?!\s*[.:(\[])|\b%s\s+and\b|\band\s+%s\b(?!\s*[.:(\[])" % (name, name, name))
                ok = pat.search(code) or any(pat.search(strip_comment(l)) for l in lines[max(0, i - 15):i])
                if not ok and not module_guarded(lines, i, defs):
                    problems[(mod, "/".join(sorted(defs)))].append((rel, i + 1, name + " (global frame)"))
    # files in a module folder must use the base's namespace, not their own `...`
    wrong_ns = [rel for rel, text in texts.items()
                if rel.split("/")[0].startswith(BASE + "_") and re.search(r"^local\s+\w+\s*,\s*ns\s*=\s*\.\.\.", text, re.M)]
    total = sum(len(v) for v in problems.values()) + len(wrong_ns)
    for rel in wrong_ns:
        print(f"    {rel}: uses its own namespace (local _, ns = ...) instead of MeredanUI_NS")
    if loadorder:
        print("Load order (runs while the file loads, other module may not be there yet):")
        for rel, ln, name, src in loadorder:
            print(f"    {rel}:{ln}  ns.{name}  ({src})")
        print()
    total += len(loadorder)
    for (mod, src), items in sorted(problems.items(), key=lambda kv: -len(kv[1])):
        print(f"{mod} uses {src}: {len(items)}")
        if "--summary" not in args:
            for rel, ln, name in items:
                print(f"    {rel}:{ln}  ns.{name}")
    if unmapped:
        print(f"\n{len(unmapped)} file(s) without a target (--unmapped lists them)")
    # every module folder must be moved to its own addon folder by the packager (.pkgmeta), else it
    # ships nested inside the base and WoW never loads it (MeredanUI_Dev was missing, 07.12.2026)
    pkgmeta = open(os.path.join(ROOT, ".pkgmeta"), encoding="utf-8").read()
    for folder in sorted(os.listdir(ROOT)):
        if folder.startswith(BASE + "_") and os.path.isdir(os.path.join(ROOT, folder)) \
                and f"{BASE}/{folder}: {folder}" not in pkgmeta:
            print(f"    .pkgmeta: move-folders lacks {BASE}/{folder}: {folder}")
            total += 1
    print(f"\nModule check: {total} unguarded use(s) of another module")
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main())
