#!/usr/bin/env python3
"""Report drift between the platform package lists.

Reads only the declarative sources:

    mac/Brewfile            brew formulae (casks are only counted)
    win/apps/scoop.ps1      $CliTools, $ShellTools, $DesktopApps, $DevRuntimes, ...
    win/apps/winget.ps1     $WingetApps
    win/setup.ps1           bootstrap tools installed before Scoop runs
    mac/apps/pip.sh         pipx packages
    win/apps/pip.ps1        pip packages

It prints the tools both platforms share, the tools found on one platform
only, and any package listed in both Scoop and WinGet. Formulae, casks and
fonts are not compared with each other: a cask is a GUI app or font, and
those follow different rules on each platform.

Exit codes:
    0  report printed (drift alone is not an error)
    1  a package is listed in both Scoop and WinGet, and --fail-on-overlap
       was given
    2  a source above parsed to no packages (a renamed variable or a changed
       block style), so the report cannot be trusted

Usage:
    python3 common/scripts/check_package_drift.py [--fail-on-overlap]
"""

import argparse
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]

# The same tool has a different package name per manager.
ALIASES = {
    "sevenzip": "7zip",       # brew formula vs scoop package
    "python@3.14": "python314",
    "tlrc": "tldr",
}

# Sections of the PowerShell scripts that hold package names.
# Fonts are skipped: the macOS side lists them as casks, which are not compared.
SKIP_SECTIONS = {"Buckets", "RegItems", "Fonts"}
SECTION_START = re.compile(r"^\$(\w+)\s*=\s*[@$]?\($")  # matches $( and @(
SECTION_END = re.compile(r"^\)\s*$")
QUOTED_ITEM = re.compile(r'^\s*"([^"]+)"')
BREWFILE_FORMULA = re.compile(r'^\s*brew\s+"([^"]+)"', re.MULTILINE)
BREWFILE_CASK = re.compile(r'^\s*cask\s+"([^"]+)"', re.MULTILINE)


def read(path):
    return (REPO / path).read_text(encoding="utf-8-sig")


def parse_sections(text):
    """Return {section_name: [items]} for `$Name = $( "item" ... )` blocks."""
    sections = {}
    current = None
    for line in text.splitlines():
        if current is None:
            match = SECTION_START.match(line)
            if match and match.group(1) not in SKIP_SECTIONS:
                current = match.group(1)
                sections[current] = []
        elif SECTION_END.match(line):
            current = None
        else:
            match = QUOTED_ITEM.match(line)
            if match:
                sections[current].append(match.group(1))
    return sections


def parse_bootstrap(text):
    """Tools installed in setup.ps1 before Scoop runs, e.g. foreach ($tool in @('git'))"""
    match = re.search(r"foreach \(\$tool in @\(([^)]*)\)\)", text)
    if not match:
        return []
    return re.findall(r"'([^']+)'", match.group(1))


def parse_array(text, name):
    """Items of a bash array (`NAME=( "a" "b" )`) or a PowerShell `$Name = $(` block."""
    bash = re.search(rf"^{re.escape(name)}=\((.*?)^\)", text, re.MULTILINE | re.DOTALL)
    if bash:
        return re.findall(r'"([^"]+)"', bash.group(1))
    return parse_sections(text).get(name.lstrip("$"), [])


def canonical(name):
    name = name.lower()
    return ALIASES.get(name, name)


def print_group(title, items):
    print(f"\n== {title} ({len(items)}) ==")
    for item in sorted(items):
        print(f"  {item}")
    if not items:
        print("  (none)")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--fail-on-overlap", action="store_true", help="exit 1 when Scoop and WinGet list the same package")
    args = parser.parse_args(argv)

    brewfile = read("mac/Brewfile")
    formulae = BREWFILE_FORMULA.findall(brewfile)
    casks = BREWFILE_CASK.findall(brewfile)

    scoop_sections = parse_sections(read("win/apps/scoop.ps1"))
    scoop = [item for items in scoop_sections.values() for item in items]
    winget = parse_sections(read("win/apps/winget.ps1")).get("WingetApps", [])
    bootstrap = parse_bootstrap(read("win/setup.ps1"))
    windows = scoop + winget + bootstrap

    pip_mac = parse_array(read("mac/apps/pip.sh"), "PIPX_PACKAGES")
    pip_win = parse_array(read("win/apps/pip.ps1"), "$Packages")

    # A renamed variable or a changed block style parses to nothing. Fail instead of
    # reporting an empty list as "no overlap".
    empty = [
        label
        for label, items in (
            ("mac/Brewfile formulae", formulae),
            ("win/apps/scoop.ps1 packages", scoop),
            ("win/apps/winget.ps1 $WingetApps", winget),
            ("win/setup.ps1 bootstrap tools", bootstrap),
            ("mac/apps/pip.sh PIPX_PACKAGES", pip_mac),
            ("win/apps/pip.ps1 $Packages", pip_win),
        )
        if not items
    ]
    if empty:
        print("error: parsed no packages from: " + ", ".join(empty), file=sys.stderr)
        return 2

    print(f"macOS: {len(formulae)} formulae, {len(casks)} casks (casks not compared), {len(pip_mac)} pipx packages")
    print(f"Windows: {len(scoop)} scoop, {len(winget)} winget, {len(bootstrap)} bootstrap, {len(pip_win)} pip packages")

    brew_names = {name.lower() for name in formulae}
    win_names = {name.lower() for name in windows}

    shared = brew_names & win_names
    matched_brew = set(shared)
    matched_win = set(shared)

    aliased = []
    for brew_name in sorted(brew_names - shared):
        for win_name in sorted(win_names - shared):
            if canonical(brew_name) == canonical(win_name):
                aliased.append(f"{brew_name} (brew) <-> {win_name} (windows)")
                matched_brew.add(brew_name)
                matched_win.add(win_name)

    print_group("shared by name", shared)
    print_group("shared through an alias", aliased)
    print_group("macOS only", brew_names - matched_brew)
    print_group("Windows only", win_names - matched_win)

    overlap = {name.lower() for name in scoop} & {name.lower() for name in winget}
    print_group("listed in both Scoop and WinGet (should be empty)", overlap)

    pip_shared = {name.lower() for name in pip_mac} & {name.lower() for name in pip_win}
    print_group("pip packages on both platforms", pip_shared)
    print_group("pip macOS only", {name.lower() for name in pip_mac} - pip_shared)
    print_group("pip Windows only", {name.lower() for name in pip_win} - pip_shared)

    if overlap and args.fail_on_overlap:
        print("\nerror: the same package is listed in Scoop and WinGet", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
