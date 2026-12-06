#!/usr/bin/env python3
"""Keeps the measurement names in mUI's code up to date: every ns:On / ns.After / ns.SetScript /
ns.Hook ... call carries a name like "OnShow Bags.lua:120" (Core/Core.lua). Lines move when code
changes; this rewrites the number to the line the call is on now. Run by deploy.sh; --check only
reports (exit 1 when something is stale)."""
import os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKIP = {"libs", "Libs", "tests", "tools", "docs", ".git"}

def main():
    check = "--check" in sys.argv
    stale = 0
    for folder, dirs, files in os.walk(ROOT):
        dirs[:] = [d for d in dirs if d not in SKIP]
        for name in files:
            if not name.endswith(".lua"):
                continue
            path = os.path.join(folder, name)
            label = re.compile(r'"((?:[A-Za-z]+ )?)' + re.escape(name) + r':(\d+)"')
            lines = open(path, encoding="utf-8").read().split("\n")
            changed = False
            for i, line in enumerate(lines):
                def fix(m):
                    nonlocal changed, stale
                    if m.group(2) == str(i + 1):
                        return m.group(0)
                    changed, stale = True, stale + 1
                    return f'"{m.group(1)}{name}:{i + 1}"'
                lines[i] = label.sub(fix, line)
            if changed and not check:
                open(path, "w", encoding="utf-8").write("\n".join(lines))
    if check:
        print(f"perf labels: {stale} stale")
        sys.exit(1 if stale else 0)
    print(f"perf labels: {stale} updated")

main()
