#!/usr/bin/env python3
"""Move files of one area out of the base into its own module addon MeredanUI_<Area>.

  python3 tools/new_module.py <Area> [--dry-run]

Which files: every base-TOC file whose target in tools/modules.py is MeredanUI_<Area>. For each:
  - git mv <path> MeredanUI_<Area>/<path>        (sub-path kept, e.g. MeredanUI_Bags/Bags/Bags.lua)
  - the line leaves MeredanUI.toc and goes into MeredanUI_<Area>/MeredanUI_<Area>.toc, same order
  - .pkgmeta move-folders gets "MeredanUI/MeredanUI_<Area>: MeredanUI_<Area>" (packager makes it a
    sibling folder in the zip; deploy.sh does the same locally)
The module TOC: Dependencies MeredanUI (+ DEPS), OptionalDeps (OPTIONAL_DEPS), Group MeredanUI (our
addon list and Blizzard's group it under mUI), no SavedVariables (all settings stay in MeredanUIDB).
"""
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import modules as M  # noqa: E402

ROOT = M.ROOT
BASE = M.BASE
TOC = os.path.join(ROOT, BASE + ".toc")
PKGMETA = os.path.join(ROOT, ".pkgmeta")

# area -> extra TOC fields (title suffix shown in the addon list, default state)
EXTRA = {
    "CraftQueue": {"DefaultState": "disabled"},
}
TITLES = {
    "UnitFrames": "Unit frames", "Nameplates": "Nameplates", "ActionBars": "Action bars", "Bags": "Bags & bank",
    "Loot": "Loot", "Map": "Map", "Quests": "Quests", "NPC": "NPC windows", "Professions": "Professions",
    "CraftQueue": "Crafting queue", "Character": "Character", "Spellbook": "Spellbook & talents", "Chat": "Chat",
    "Minimap": "Minimap & info bar", "Toasts": "Notifications", "Combat": "Combat", "AuctionHouse": "Auction house",
    "Tooltip": "Tooltip", "Upgrades": "Upgrades", "Skins": "Skins", "AddonSkins": "Addon skins",
    "Extras": "Extras", "Themes": "Themes",
}


NS_LINE = re.compile(r"^local\s+(\w+)\s*,\s*ns\s*=\s*\.\.\.[ \t]*$", re.M)


def ns_line(m):
    first = m.group(1)
    line = ("local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)\n"
            "if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep")
    if first != "_":
        line = f"local {first} = ...\n" + line
    return line


def run(cmd, dry):
    print("  $ " + " ".join(cmd))
    if not dry:
        subprocess.run(cmd, cwd=ROOT, check=True)


def header_value(lines, key):
    for line in lines:
        m = re.match(r"^##\s*%s:\s*(.*)$" % re.escape(key), line)
        if m:
            return m.group(1).strip()
    return None


def sync_tocs():
    """Rewrite Dependencies / OptionalDeps of every module TOC from tools/modules.py (ORDER, DEPS,
    EXTERNAL_DEPS, EXTERNAL_OPTIONAL)."""
    for mod in M.ORDER:
        path = os.path.join(ROOT, mod, mod + ".toc")
        if not os.path.exists(path):
            print("missing " + path)
            continue
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        text = re.sub(r"^## OptionalDeps:.*\n", "", text, flags=re.M)
        deps = ", ".join([BASE] + sorted(M.DEPS.get(mod, [])) + M.EXTERNAL_DEPS.get(mod, []))
        text = re.sub(r"^## Dependencies:.*$", "## Dependencies: " + deps, text, flags=re.M)
        optional = [m for m in M.ORDER if m in M.OPTIONAL_DEPS[mod]] + M.EXTERNAL_OPTIONAL.get(mod, [])
        if optional:
            text = text.replace("## Dependencies: " + deps + "\n",
                                "## Dependencies: " + deps + "\n## OptionalDeps: " + ", ".join(optional) + "\n", 1)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(text)
    print("module TOCs synced")


def main():
    if "--sync" in sys.argv:
        sync_tocs()
        return 0
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    dry = "--dry-run" in sys.argv
    if len(args) != 1:
        print(__doc__)
        return 1
    area = args[0]
    module = BASE + "_" + area
    mdir = os.path.join(ROOT, module)
    with open(TOC, encoding="utf-8") as fh:
        toc = fh.read().split("\n")

    moving, keep = [], []
    for line in toc:
        path = line.strip().replace("\\", "/")
        if path and not path.startswith("#") and path.endswith((".lua", ".xml")) and M.target(path) == module:
            moving.append(path)
        else:
            keep.append(line)
    if not moving:
        print(f"No base TOC files map to {module} (tools/modules.py MAP/FILE_MAP).")
        return 1
    print(f"{module}: {len(moving)} file(s)")
    for p in moving:
        print("   " + p)

    interface = header_value(toc, "Interface")
    deps = ", ".join([BASE] + sorted(M.DEPS.get(module, [])))
    optional = ", ".join(sorted(M.OPTIONAL_DEPS.get(module, [])))
    title = TITLES.get(area, area)
    lines = [
        f"## Interface: {interface}",
        f"## Title: MeredanUI |cff8a918e{title}|r",
        f"## Notes: mUI module: {title}. Needs MeredanUI.",
        "## Author: Koratal",
        "## Version: @project-version@",
        "## Category: User Interface",
        f"## Group: {BASE}",
        "## AllowLoadGameType: camelot",
        f"## Dependencies: {deps}",
    ]
    if optional:
        lines.append(f"## OptionalDeps: {optional}")
    for key, value in EXTRA.get(area, {}).items():
        lines.append(f"## {key}: {value}")
    lines.append(f"## IconTexture: Interface\\AddOns\\{BASE}\\Media\\Logo")
    lines.append("")
    lines += moving
    module_toc = "\n".join(lines) + "\n"

    if dry:
        print("\n--- " + module + ".toc ---\n" + module_toc)
    os.makedirs(mdir, exist_ok=True) if not dry else None
    for path in moving:
        dest = os.path.join(module, path)
        if not dry:
            os.makedirs(os.path.join(ROOT, os.path.dirname(dest)), exist_ok=True)
        run(["git", "mv", path, dest], dry)
    # In its own folder a file's `...` is the module addon's own (empty) namespace: switch to the base's
    for path in moving:
        if not path.endswith(".lua"):
            continue
        full = os.path.join(ROOT, module, path) if not dry else os.path.join(ROOT, path)
        with open(full, encoding="utf-8") as fh:
            text = fh.read()
        new, n = NS_LINE.subn(ns_line, text, count=1)
        print(f"  ns: {path} ({'switched' if n else 'NO namespace line'})")
        if n == 0:
            raise SystemExit(f"{path}: no `local _, ns = ...` line - fix by hand first")
        if not dry:
            with open(full, "w", encoding="utf-8") as fh:
                fh.write(new)
            subprocess.run(["git", "add", os.path.join(module, path)], cwd=ROOT, check=True)
    if not dry:
        with open(os.path.join(mdir, module + ".toc"), "w", encoding="utf-8") as fh:
            fh.write(module_toc)
        with open(TOC, "w", encoding="utf-8") as fh:
            fh.write("\n".join(keep))
        # empty source folders go away
        for path in moving:
            d = os.path.join(ROOT, os.path.dirname(path))
            while d != ROOT and os.path.isdir(d) and not os.listdir(d):
                os.rmdir(d)
                d = os.path.dirname(d)
        with open(PKGMETA, encoding="utf-8") as fh:
            pkg = fh.read()
        entry = f"  {BASE}/{module}: {module}"
        if entry not in pkg:
            if "move-folders:" not in pkg:
                pkg = pkg.replace(f"package-as: {BASE}\n", f"package-as: {BASE}\n\n# Modules: own addon folders next to the base in the zip\nmove-folders:\n", 1)
            pkg = pkg.replace("move-folders:\n", "move-folders:\n" + entry + "\n", 1)
            with open(PKGMETA, "w", encoding="utf-8") as fh:
                fh.write(pkg)
        subprocess.run(["git", "add", module + "/" + module + ".toc", BASE + ".toc", ".pkgmeta"], cwd=ROOT, check=True)
    print("\nNext: python3 tools/modules.py, luacheck, deploy, test with the module on and off.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
