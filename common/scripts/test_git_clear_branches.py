"""Tests for common/git/bin/git-clear-branches: which gh account pulls each repo.

Run: python3 -m unittest discover -s common/scripts

Each test builds a bare repo, clones it, points origin at a github.com URL and
redirects that URL back to the bare repo with url.<file>.insteadOf. A stub gh on
PATH logs its calls and lists accounts from STUB_ACCOUNTS. `gh api` succeeds when
STUB_READABLE holds the token's account, either bare (every repo) or as
account@owner/repo. A git shim runs `git credential fill` with the pull's own -c
options, so the tests see which password git would send to each host.
"""

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / "common" / "git" / "bin" / "git-clear-branches"

STUB_GH = """#!/usr/bin/env bash
echo "$*" >> "$STUB_LOG"
[ -n "${STUB_GH_BROKEN:-}" ] && exit 127
case "$1 $2" in
  "auth status") for a in $STUB_ACCOUNTS; do echo "$a"; done ;;
  "auth token")
    for a in ${STUB_NO_TOKEN:-}; do [ "$a" = "$4" ] && exit 1; done
    echo "tok-$4" ;;
  "auth git-credential")
    host=""
    while IFS= read -r line && [ -n "$line" ]; do
      case "$line" in host=*) host="${line#host=}" ;; esac
    done
    [ "$host" = github.com ] && [ -n "${GH_TOKEN:-}" ] || exit 1
    echo "username=x-access-token"; echo "password=$GH_TOKEN" ;;
  "api "*)
    # Real gh falls back to the active account when GH_TOKEN is empty
    [ -z "${GH_TOKEN:-}" ] && exit 0
    me="${GH_TOKEN#tok-}"
    for a in $STUB_READABLE; do
      case "$a" in "$me"|"$me@${2#repos/}") exit 0 ;; esac
    done
    exit 1 ;;
  *) exit 1 ;;
esac
"""

# Before each pull, ask git which password it would send to github.com and to another host,
# with the same -c options as the pull. Then run the real command.
STUB_GIT = """#!/usr/bin/env bash
if [ "${!#}" = pull ]; then
  for host in github.com other.example; do
    printf 'protocol=https\\nhost=%s\\n\\n' "$host" \\
      | GIT_TERMINAL_PROMPT=0 "$REAL_GIT" "${@:1:$#-1}" credential fill 2>/dev/null \\
      | sed -n "s/^password=/$host /p" >> "$STUB_CRED_LOG"
  done
fi
exec "$REAL_GIT" "$@"
"""

# Put the stubs first on PATH from inside bash. Git for Windows' bin/bash.exe, which Scoop's bash
# shim starts, prepends its own folders to PATH, so the real git would hide a stub set earlier.
RUN_WITH_STUBS = 'PATH="$(cd "$STUB_DIR" && pwd):$PATH" exec bash "$0"'


def git(*args, cwd):
    subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True, text=True)


class ClearBranchesAccountTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        self.home = self.root / "home"
        self.home.mkdir()
        self.stub_dir = self.root / "stub"
        self.stub_dir.mkdir()
        for name, text in (("gh", STUB_GH), ("git", STUB_GIT)):
            (self.stub_dir / name).write_text(text, encoding="utf-8", newline="\n")
            (self.stub_dir / name).chmod(0o755)
        self.log = self.root / "gh.log"
        self.log.write_text("", encoding="utf-8")
        self.cred_log = self.root / "cred.log"
        self.cred_log.write_text("", encoding="utf-8")
        self.repos = self.root / "repos"
        self.repos.mkdir()
        self.env = dict(
            os.environ,
            HOME=str(self.home),
            XDG_CONFIG_HOME=str(self.home / ".config"),
            GIT_CONFIG_NOSYSTEM="1",
            STUB_DIR=str(self.stub_dir),
            REAL_GIT=shutil.which("git").replace("\\", "/"),
            STUB_LOG=str(self.log),
            STUB_CRED_LOG=str(self.cred_log),
        )
        for name in ("GH_TOKEN", "GITHUB_TOKEN", "GIT_CONFIG_GLOBAL"):
            self.env.pop(name, None)
        # Stands in for Git Credential Manager or osxkeychain
        global_config = self.home / ".gitconfig"
        global_config.write_text(
            '[credential]\n\thelper = "!f() { echo username=u; echo password=global; }; f"\n',
            encoding="utf-8",
        )

        self.bare = self.root / "remote.git"
        git("init", "--bare", "-b", "main", str(self.bare), cwd=self.root)
        seed = self.root / "seed"
        git("init", "-b", "main", str(seed), cwd=self.root)
        git("-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "--allow-empty", "-m", "init", cwd=seed)
        git("push", str(self.bare), "main", cwd=seed)

    def tearDown(self):
        self._tmp.cleanup()

    def clone(self, name, origin):
        """Clone the bare repo as repos/<name>, with origin set to `origin` and a merged branch `done`."""
        path = self.repos / name
        git("clone", "-q", str(self.bare), str(path), cwd=self.root)
        git("remote", "set-url", "origin", origin, cwd=path)
        git("config", f"url.{self.bare.as_uri()}.insteadOf", origin, cwd=path)
        git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main", cwd=path)
        git("branch", "done", cwd=path)
        return path

    def run_script(self, cwd, accounts="", readable="", **extra):
        env = dict(self.env, STUB_ACCOUNTS=accounts, STUB_READABLE=readable, **extra)
        result = subprocess.run(["bash", "-c", RUN_WITH_STUBS, str(SCRIPT)], cwd=cwd, env=env, capture_output=True, text=True)
        return result, self.log.read_text(encoding="utf-8").splitlines()

    def creds(self):
        return self.cred_log.read_text(encoding="utf-8").splitlines()

    def api_calls(self, calls):
        return [c for c in calls if c.startswith("api ")]

    def assert_cleaned(self, path, result):
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        branches = subprocess.run(["git", "branch", "--list", "done"], cwd=path, capture_output=True, text=True).stdout
        self.assertEqual(branches.strip(), "", "the merged branch should be deleted")

    def test_owner_matching_an_account_is_used(self):
        path = self.clone("demo", "https://github.com/ACME/demo.git")
        result, calls = self.run_script(path, accounts="acme other")
        self.assert_cleaned(path, result)
        self.assertIn("account: acme", result.stdout)
        self.assertEqual(self.api_calls(calls), [], "no probe when the owner is an account")
        self.assertFalse([c for c in calls if "switch" in c], "the active account must not change")
        # git sends the chosen account's token to GitHub and keeps the user's helper elsewhere
        self.assertEqual(self.creds(), ["github.com tok-acme", "other.example global"])

    def test_other_account_that_can_read_is_used(self):
        path = self.clone("demo", "https://github.com/acme/demo")
        result, calls = self.run_script(path, accounts="me other", readable="other")
        self.assert_cleaned(path, result)
        self.assertIn("account: other", result.stdout)
        self.assertIn("api repos/acme/demo --silent", calls)
        self.assertEqual(self.creds(), ["github.com tok-other", "other.example global"])

    def test_single_account_pulls_plainly(self):
        path = self.clone("demo", "https://github.com/acme/demo.git")
        result, calls = self.run_script(path, accounts="me", readable="me")
        self.assert_cleaned(path, result)
        self.assertNotIn("account:", result.stdout)
        self.assertFalse([c for c in calls if c.startswith("auth token")])
        self.assertEqual(self.creds(), ["github.com global", "other.example global"])

    def test_gh_unavailable_pulls_plainly(self):
        path = self.clone("demo", "https://github.com/acme/demo.git")
        result, _ = self.run_script(path, STUB_GH_BROKEN="1")
        self.assert_cleaned(path, result)
        self.assertNotIn("account:", result.stdout)

    def test_unreadable_repo_pulls_plainly(self):
        path = self.clone("demo", "https://github.com/acme/demo.git")
        result, _ = self.run_script(path, accounts="me other")
        self.assert_cleaned(path, result)
        self.assertNotIn("account:", result.stdout)
        self.assertEqual(self.creds(), ["github.com global", "other.example global"])

    def test_account_without_token_is_skipped(self):
        # With an empty GH_TOKEN, gh would probe as the active account and seem to succeed
        path = self.clone("demo", "https://github.com/acme/demo.git")
        result, calls = self.run_script(path, accounts="me other", STUB_NO_TOKEN="other")
        self.assert_cleaned(path, result)
        self.assertNotIn("account:", result.stdout)
        self.assertEqual(len(self.api_calls(calls)), 1, "only me has a token to probe with")

    def test_ssh_origin_skips_gh(self):
        path = self.clone("demo", "git@github.com:acme/demo.git")
        result, calls = self.run_script(path, accounts="acme other")
        self.assert_cleaned(path, result)
        self.assertEqual(calls, [])

    def test_https_rewritten_to_ssh_skips_gh(self):
        path = self.clone("demo", "https://github.com/acme/demo.git")
        git("config", "--unset", f"url.{self.bare.as_uri()}.insteadOf", cwd=path)
        git("config", "url.git@github.com:.insteadOf", "https://github.com/", cwd=path)
        # The pull itself fails, because ssh is stubbed out; only the gh calls matter here
        _, calls = self.run_script(path, accounts="acme other", GIT_SSH_COMMAND="false")
        self.assertEqual(calls, [])

    def test_each_repo_of_an_owner_is_probed(self):
        # A public repo is readable by every account; the private one only by other
        public = self.clone("a-public", "https://github.com/acme/a-public.git")
        private = self.clone("b-private", "https://github.com/acme/b-private.git")
        readable = "me@acme/a-public other@acme/a-public other@acme/b-private"
        result, _ = self.run_script(self.repos, accounts="me other", readable=readable)
        self.assert_cleaned(public, result)
        self.assert_cleaned(private, result)
        sections = {s.split("\n", 1)[0].rsplit("/", 1)[-1]: s for s in result.stdout.split("==> ")[1:]}
        self.assertIn("account: me", sections["a-public"])
        self.assertIn("account: other", sections["b-private"])

    def test_last_working_account_is_tried_first(self):
        first = self.clone("one", "https://github.com/acme/one.git")
        second = self.clone("two", "https://github.com/acme/two.git")
        result, calls = self.run_script(self.repos, accounts="me other", readable="other")
        self.assert_cleaned(first, result)
        self.assert_cleaned(second, result)
        self.assertEqual(result.stdout.count("account: other"), 2)
        self.assertEqual(result.stdout.count("==> "), 2)
        # one: me fails, other works; two: other is tried first and works
        self.assertEqual(len(self.api_calls(calls)), 3)


if __name__ == "__main__":
    unittest.main()
