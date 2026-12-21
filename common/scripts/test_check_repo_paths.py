"""Tests for check_repo_paths.py.

Run: python3 -m unittest discover -s common/scripts
"""

import contextlib
import io
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import check_repo_paths as paths


def write(root, name, text=""):
    path = Path(root) / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


class CheckTests(unittest.TestCase):
    def check(self, files):
        with tempfile.TemporaryDirectory() as root:
            for name, text in files.items():
                write(root, name, text)
            return paths.check(root)

    def test_missing_bash_path_is_reported_with_its_line(self):
        missing, counts = self.check({
            "mac/setup.sh": 'echo hi\npython3 "$SCRIPT_DIR/../common/vscode/gone.py" || true\n',
        })
        self.assertEqual(counts, {"bash": 1, "powershell": 0})
        self.assertEqual(missing, ["mac/setup.sh:2: ../common/vscode/gone.py"])

    def test_bash_paths_resolve_against_mac_for_every_script(self):
        missing, counts = self.check({
            "mac/vscode/vscode.sh": 'FILE="$SCRIPT_DIR/../common/vscode/extensions.txt"\n',
            "common/vscode/extensions.txt": "",
        })
        self.assertEqual((missing, counts["bash"]), ([], 1))

    def test_powershell_forms_resolve_against_the_script_folder(self):
        missing, counts = self.check({
            "win/apps/pip.ps1": 'Import-Module (Join-Path $PSScriptRoot "..\\dotfiles\\a.psm1")\n. $PSScriptRoot\\b.ps1\n',
            "win/dotfiles/a.psm1": "",
            "win/apps/b.ps1": "",
        })
        self.assertEqual((missing, counts["powershell"]), ([], 2))

    def test_missing_powershell_path_is_reported(self):
        missing, _ = self.check({"win/setup.ps1": '. "$PSScriptRoot\\apps\\gone.ps1"\n'})
        self.assertEqual(missing, ["win/setup.ps1:1: apps\\gone.ps1"])

    def test_variables_wildcards_and_the_runtime_log_folder_are_skipped(self):
        missing, counts = self.check({
            "mac/setup.sh": 'A="$SCRIPT_DIR/$name"\nB="$SCRIPT_DIR/mods/*.sh"\nLOG_DIR="$SCRIPT_DIR/log"\n',
        })
        self.assertEqual((missing, counts["bash"]), ([], 0))

    def test_punctuation_after_an_unquoted_path_is_not_part_of_it(self):
        # `$(cat $SCRIPT_DIR/real.txt)` and `"$PSScriptRoot\real.psm1:"` name files that exist.
        missing, counts = self.check({
            "mac/setup.sh": "x=$(cat $SCRIPT_DIR/real.txt)\ny=$SCRIPT_DIR/real.txt;\n",
            "mac/real.txt": "",
            "win/setup.ps1": 'Write-Host "$PSScriptRoot\\real.psm1:"\n. $PSScriptRoot\\real.psm1; foo\n',
            "win/real.psm1": "",
        })
        self.assertEqual(missing, [])
        self.assertEqual(counts, {"bash": 2, "powershell": 2})

    def test_powershell_variable_names_are_case_insensitive(self):
        missing, counts = self.check({"win/setup.ps1": '. $psscriptroot\\gone.ps1\n'})
        self.assertEqual(counts["powershell"], 1)
        self.assertEqual(missing, ["win/setup.ps1:1: gone.ps1"])


class MainTests(unittest.TestCase):
    MINIMUMS = {"bash": 1, "powershell": 1}

    def run_main(self, repo, minimums=None):
        out, err = io.StringIO(), io.StringIO()
        with mock.patch.object(paths, "REPO", Path(repo)):
            with mock.patch.object(paths, "MIN_REFERENCES", minimums or self.MINIMUMS):
                with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                    code = paths.main()
        return code, err.getvalue()

    def test_one_language_finding_nothing_exits_two_even_when_the_other_is_fine(self):
        # A dead bash pattern must not hide behind a healthy PowerShell count, or the reverse.
        with tempfile.TemporaryDirectory() as root:
            write(root, "mac/setup.sh", '"$SCRIPT_DIR/real.txt"\n')
            write(root, "mac/real.txt")
            code, err = self.run_main(root)
        self.assertEqual(code, 2)
        self.assertIn("powershell scan", err)
        self.assertNotIn("bash scan", err)

        with tempfile.TemporaryDirectory() as root:
            write(root, "win/setup.ps1", '. "$PSScriptRoot\\real.ps1"\n')
            write(root, "win/real.ps1")
            code, err = self.run_main(root)
        self.assertEqual(code, 2)
        self.assertIn("bash scan", err)
        self.assertNotIn("powershell scan", err)

    def test_missing_path_exits_one(self):
        with tempfile.TemporaryDirectory() as root:
            write(root, "mac/setup.sh", '"$SCRIPT_DIR/gone.txt"\n')
            code, err = self.run_main(root)
        self.assertEqual(code, 1)
        self.assertIn("mac/setup.sh:1", err)

    def test_real_repo_has_no_missing_paths(self):
        code, err = self.run_main(paths.REPO, minimums=paths.MIN_REFERENCES)
        self.assertEqual((code, err), (0, ""))


if __name__ == "__main__":
    unittest.main()
