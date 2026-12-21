"""Tests for check_package_drift.py.

Run: python3 -m unittest discover -s common/scripts
"""

import contextlib
import io
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import check_package_drift as drift

GOOD_WINGET = '$WingetApps = @(\n  "Pkg.One"\n)\n'


def write_repo(root, winget=GOOD_WINGET, scoop='$CliTools = $(\n  "git"\n)\n', **overrides):
    """Write the smallest set of source files main() reads.

    `overrides` replaces a file by its path with dots and slashes written as
    underscores, for example mac_Brewfile="" blanks mac/Brewfile.
    """
    files = {
        "mac/Brewfile": 'brew "git"\ncask "some-app"\n',
        "win/apps/scoop.ps1": scoop,
        "win/apps/winget.ps1": winget,
        "win/setup.ps1": "foreach ($tool in @('aria2', 'gsudo')) { }\n",
        "mac/apps/pip.sh": 'PIPX_PACKAGES=(\n    "git-fame"\n)\n',
        "win/apps/pip.ps1": '$Packages = @(\n  "wheel"\n)\n',
    }
    for name in list(files):
        key = name.replace("/", "_").replace(".", "_")
        if key in overrides:
            files[name] = overrides[key]
    for name, text in files.items():
        path = Path(root) / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")


def run_main(root, argv=()):
    """Run main() against a repo root. Returns (exit code, stdout, stderr)."""
    out, err = io.StringIO(), io.StringIO()
    with mock.patch.object(drift, "REPO", Path(root)):
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = drift.main(list(argv))
    return code, out.getvalue(), err.getvalue()


class ParseTests(unittest.TestCase):
    def test_sections_accept_both_block_styles(self):
        text = '$A = $(\n  "one"\n)\n$B = @(\n  "two"  # note\n)\n'
        self.assertEqual(drift.parse_sections(text), {"A": ["one"], "B": ["two"]})

    def test_skipped_sections_are_ignored(self):
        text = '$Buckets = @(\n  "extras"\n)\n$Fonts = $(\n  "Hack"\n)\n$Real = $(\n  "git"\n)\n'
        self.assertEqual(drift.parse_sections(text), {"Real": ["git"]})

    def test_parse_array_reads_a_bash_array(self):
        text = 'PIPX_PACKAGES=(\n    "git-fame"\n    "fava"  # comment\n)\n'
        self.assertEqual(drift.parse_array(text, "PIPX_PACKAGES"), ["git-fame", "fava"])

    def test_parse_array_reads_a_powershell_block(self):
        self.assertEqual(drift.parse_array('$Packages = @(\n  "wheel"\n)\n', "$Packages"), ["wheel"])


class MainTests(unittest.TestCase):
    def test_complete_sources_exit_zero(self):
        with tempfile.TemporaryDirectory() as root:
            write_repo(root)
            code, _, err = run_main(root, ["--fail-on-overlap"])
        self.assertEqual((code, err), (0, ""))

    def test_missing_winget_section_exits_two(self):
        # Renaming $WingetApps used to leave an empty list and a green CI run.
        with tempfile.TemporaryDirectory() as root:
            write_repo(root, winget='$WingetAppz = @(\n  "Pkg.One"\n)\n')
            code, _, err = run_main(root, ["--fail-on-overlap"])
        self.assertEqual(code, 2)
        self.assertIn("winget", err)

    def test_every_empty_source_is_named(self):
        with tempfile.TemporaryDirectory() as root:
            write_repo(root, winget="", scoop="")
            code, _, err = run_main(root)
        self.assertEqual(code, 2)
        self.assertIn("winget", err)
        self.assertIn("scoop", err)

    def test_each_of_the_six_sources_is_guarded(self):
        # Dropping any entry from the guard in main() must fail a test.
        blanks = {
            "mac/Brewfile formulae": {"mac_Brewfile": 'cask "some-app"\n'},
            "win/apps/scoop.ps1 packages": {"scoop": ""},
            "win/apps/winget.ps1 $WingetApps": {"winget": ""},
            "win/setup.ps1 bootstrap tools": {"win_setup_ps1": "# no bootstrap loop\n"},
            "mac/apps/pip.sh PIPX_PACKAGES": {"mac_apps_pip_sh": "PIPX_PACKAGES=(\n)\n"},
            "win/apps/pip.ps1 $Packages": {"win_apps_pip_ps1": "$Packages = @(\n)\n"},
        }
        for label, blank in blanks.items():
            with self.subTest(source=label), tempfile.TemporaryDirectory() as root:
                write_repo(root, **blank)
                code, _, err = run_main(root)
                self.assertEqual(code, 2)
                self.assertEqual(err, f"error: parsed no packages from: {label}\n")

    def test_overlap_fails_only_when_asked(self):
        both = '$CliTools = $(\n  "Pkg.One"\n)\n'
        with tempfile.TemporaryDirectory() as root:
            write_repo(root, scoop=both)
            self.assertEqual(run_main(root)[0], 0)
            self.assertEqual(run_main(root, ["--fail-on-overlap"])[0], 1)

    def test_real_repo_parses_cleanly(self):
        code, _, err = run_main(drift.REPO, ["--fail-on-overlap"])
        self.assertEqual((code, err), (0, ""))


if __name__ == "__main__":
    unittest.main()
