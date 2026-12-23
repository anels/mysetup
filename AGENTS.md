# AGENTS.md

Cross-platform dev environment toolkit. `mac/setup.sh` and `win/setup.ps1` install apps and symlink dotfiles. Shared configs live in `common/`.

The repo is public. Never commit tokens, real names, company or project details.

## Commands

```bash
cd mac && ./setup.sh                                     # full macOS setup, idempotent
SETUP_SKIP_INSTALLS=1 ./setup.sh                         # skips brew bundle, uv tools and Python (CI uses this); Homebrew and VS Code extensions still install
brew bundle --file=mac/Brewfile                          # apps and fonts only
zsh -n mac/dotfiles/.zshrc mac/dotfiles/modules/*.sh     # zsh syntax check
shellcheck -x -S warning mac/setup.sh mac/apps/*.sh mac/vscode/*.sh common/git/bin/*
python3 -m unittest discover -s common/scripts           # tests for the CI check scripts
python3 common/scripts/check_repo_paths.py               # every path a setup script references exists
```

```powershell
powershell -ExecutionPolicy bypass win\setup.ps1         # run as NON-admin
$env:SETUP_SKIP_INSTALLS = '1'; powershell -ExecutionPolicy bypass win\setup.ps1   # skips Scoop, WinGet, GitHub apps, uv tools and Python; may run elevated (CI uses this); VS Code extensions still install
```

CI (`.github/workflows/lint.yml`) runs shellcheck, `zsh -n`, the drift and path checks, Pester, a PowerShell parse check and PSScriptAnalyzer (Error severity only), plus a macOS job that runs `mac/setup.sh` with `SETUP_SKIP_INSTALLS=1` and a no-op `code`, and a Windows job that runs `win/setup.ps1` the same way in Windows PowerShell 5.1. On a Mac, `pwsh` can run the same parse check with `[System.Management.Automation.Language.Parser]::ParseFile(...)`. Windows setup behavior cannot be run on macOS.

## Gotchas

- `~/.zshrc` must stay a symlink to `mac/dotfiles/.zshrc`. Docker Desktop, pnpm and oMLX append blocks to it and can replace the link with a real file. Put such lines in `~/.zshrc.local` instead.
- Machine-specific values and secrets go in `~/.zshrc.local` (mac) or `~/profile.local.ps1` (win). Setup creates them from `*.template` once. They are never tracked.
- VS Code `settings.json` is a symlink to `common/vscode/settings.json`. Edits made in the VS Code UI therefore land in the tracked file, so review `git diff` after changing settings there.
- In `.zshrc`, `zsh-syntax-highlighting` must be sourced last, and `fpath` changes must come before `compinit`.
- A `.ps1` or `.psm1` file with non-ASCII text needs a UTF-8 BOM. Windows PowerShell 5.1 reads a BOM-less file as ANSI, so that text turns into mojibake. Today only `PackageManager.psm1` and `UtilityTools.psm1` qualify. Measured on `PackageManager.psm1`: without the BOM the module still imports and only the `Get-Help` text is garbled. `.editorconfig` sets `utf-8-bom` for every `.ps1` and `.psm1`, so an editor may add a harmless BOM to an ASCII-only file on save. When a tool cannot add the BOM, build emoji from code points, for example `[char]::ConvertFromUtf32(0x1F352)`. Other scripts are plain UTF-8.
- `setup.ps1` refuses admin, because Scoop does, unless `SETUP_SKIP_INSTALLS=1`. It uses `gsudo` for elevation. `New-SoftLink` skips `gsudo` when Developer Mode is on or the shell is elevated. VS Code is Scoop portable, so its settings live at `$HOME\scoop\apps\vscode\current\data\user-data\User\settings.json`.
- `.wslconfig` is copied once from the template, not linked, because the limits are per machine.
- `mac/setup.sh` runs with `set -euo pipefail`. A failed `brew bundle` only warns, so the symlink steps still run. Keep it that way.
- Symlink helpers move an existing real file to `<target>.backup_YYYYMMDD_HHMMSS` before linking.
- `.gitattributes` forces LF. Only `*.bat` and `*.cmd` stay CRLF.

## Conventions

- Shared by both platforms: `common/vscode/settings.json`, `common/vscode/extensions.txt`, `common/git/.gitconfig`. Per-OS files include or link them and add only platform-specific entries.
- Claude Code global rules live in `common/claude/shared.md` and are linked to `~/.claude/shared.md` by both setups. `~/.claude/CLAUDE.md` is machine-specific (never tracked) and imports the shared file with `@shared.md`. Setup adds that import when it is missing, because the link alone is never loaded.
- Python is declared only as 3.14 (`python314` on Scoop, `python@3.14` on Homebrew), and both setups run `uv python install 3.14 --default`. Do not reintroduce older Python versions.
- Mac modules `mac/dotfiles/modules/*.sh` use snake_case. They load only when `LOAD_GIT_TOOLS` or `LOAD_UTILITY_TOOLS` is `true` in `~/.zshrc.local`. Windows modules are `win/dotfiles/modules/*.psm1`, enabled by `$importModules` in `~/profile.local.ps1`.
- Packages come from Homebrew (`mac/Brewfile`) on mac and Scoop (`win/apps/scoop.ps1`) plus WinGet (`win/apps/winget.ps1`) on Windows. Scoop holds portable CLI tools; WinGet holds GUI or service-based apps whose installers integrate with Windows. Python CLI tools come from `uv tool install` on both platforms, never global pip, and are listed once in `common/uv/tools.txt`. Words after a tool name are `uv tool install` arguments, so fava's beancount plugins go into fava's own environment with `--with`. Both scripts remove old pipx or global pip copies of a listed tool before installing it. `win/apps/github-apps.ps1` is the fallback for Windows apps that neither WinGet nor the enabled Scoop buckets have. It pins a GitHub release and its SHA-256 per app. `uwp.ps1` and `disable-services.ps1` in `win/apps/` are manual only.
- Removing a tool means editing every place it appears. That is the Brewfile or `scoop.ps1`, `win/terminal-tools-cheatsheet.md`, and any fallback branch in `.zshrc` or the PowerShell profile.
- Git helpers (`cherry_pick_pr`, `clear_git_branch`, `New-CherryPickPR`, `Clear-GitBranch`) are thin wrappers. The logic is one bash script each in `common/git/bin/` (`git-cherry-pick-pr`, `git-clear-branches`). Setup registers them as global git aliases `cherry-pick-pr` and `clear-branches` through `common/git/bin/git-setup-config` (also shared by both platforms), so re-run setup after moving the repo. Fix behavior there, not in the wrappers.
- With two or more gh accounts, `git clear-branches` pulls each `https://github.com` repo with the account named like the repo owner, or else the first account that can read the repo. The token goes to that one pull through `GH_TOKEN` and `gh auth git-credential`, so gh's active account never changes. ssh and other remotes pull as before.
- Cherry-pick PRs (`git cherry-pick-pr`) open non-draft with the title `🍒 <subject> -> <target branch>`.
