#!/usr/bin/env python3
"""Fail when a setup script points at a repo path that does not exist.

`mac/setup.sh` once called `common/vscode/merge_settings.py`, a file that was never
committed. The call only warned, so nothing noticed. This reads the setup scripts and
checks every literal path built from their own location:

    bash        $SCRIPT_DIR/<path>        resolved against mac/
    PowerShell  $PSScriptRoot\\<path>      resolved against the script's own folder
                Join-Path $PSScriptRoot "<path>"

Paths that contain a variable or a wildcard are skipped, and so is the `log` folder,
which the scripts create at run time. `win/dotfiles/Microsoft.PowerShell_profile.ps1`
is not scanned because it runs from its link target, not from the repo.

Exit codes:
    0  every referenced path exists
    1  a referenced path is missing (printed as file:line)
    2  a language scan found fewer references than MIN_REFERENCES requires, so its
       patterns may have stopped matching and the check would pass without checking
       that platform. The minimum is per language so a healthy bash scan cannot
       hide a dead PowerShell scan, or the reverse.

Usage:
    python3 common/scripts/check_repo_paths.py
"""

import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
# The repo has 12 bash and 23 PowerShell references. Keep the floor well below that.
MIN_REFERENCES = {"bash": 5, "powershell": 10}

BASH_FILES = ("mac/setup.sh", "mac/apps/*.sh", "mac/vscode/*.sh")
POWERSHELL_FILES = ("win/setup.ps1", "win/apps/*.ps1", "win/vscode/*.ps1", "win/dotfiles/modules/tests/*.ps1")

# A path ends at whitespace, a quote, or punctuation that cannot be part of a repo path
# here: `)` `;` `,` `:` and a backtick.
STOP = r"\s\"'`),;:"
BASH_REF = re.compile(rf"\$\{{?SCRIPT_DIR\}}?/([^{STOP}]+)")
POWERSHELL_REFS = (
    re.compile(rf"\$PSScriptRoot[\\/]([^{STOP}]+)", re.IGNORECASE),
    re.compile(r"Join-Path\s+\$PSScriptRoot\s+[\"']([^\"']+)[\"']", re.IGNORECASE),
)
RUNTIME_PATHS = {"log"}


def references(path, patterns):
    """Yield (line number, relative path) for each literal path in a script."""
    for number, line in enumerate(path.read_text(encoding="utf-8-sig").splitlines(), start=1):
        for pattern in patterns:
            for match in pattern.finditer(line):
                relative = match.group(1)
                if any(char in relative for char in "$*<") or relative.rstrip("/\\") in RUNTIME_PATHS:
                    continue
                yield number, relative


def check(repo):
    """Return (missing, counts): missing is a list of 'file:line: path' strings, counts is per language."""
    repo = Path(repo)
    missing, counts = [], {}
    scans = (
        ("bash", BASH_FILES, (BASH_REF,), repo / "mac"),
        ("powershell", POWERSHELL_FILES, POWERSHELL_REFS, None),
    )
    for language, globs, patterns, fixed_base in scans:
        counts[language] = 0
        for pattern in globs:
            for script in sorted(repo.glob(pattern)):
                base = fixed_base or script.parent
                for number, relative in references(script, patterns):
                    counts[language] += 1
                    if not (base / relative.replace("\\", "/")).exists():
                        missing.append(f"{script.relative_to(repo).as_posix()}:{number}: {relative}")
    return missing, counts


def main():
    missing, counts = check(REPO)
    if missing:
        print("error: referenced path does not exist:", file=sys.stderr)
        for entry in missing:
            print(f"  {entry}", file=sys.stderr)
        return 1
    short = [
        f"{language} scan found {counts[language]} path references, expected at least {minimum}"
        for language, minimum in MIN_REFERENCES.items()
        if counts[language] < minimum
    ]
    if short:
        print("error: " + "; ".join(short) + ". The patterns may no longer match.", file=sys.stderr)
        return 2
    detail = ", ".join(f"{counts[language]} {language}" for language in MIN_REFERENCES)
    print(f"ok: {sum(counts.values())} path references resolve ({detail})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
