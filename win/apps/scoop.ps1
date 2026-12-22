# Import PackageManager module
Import-Module "$PSScriptRoot\..\dotfiles\modules\PackageManager.psm1" -Force

Write-Host ""
Write-Host "Installing Applications from Scoop..." -ForegroundColor Green
Write-Host "------------------------------------" -ForegroundColor Green

$EnabledBuckets = $(scoop bucket list).Name
$Buckets = @(
  "extras"
  "nerd-fonts"
  "versions"
  "java"
)

foreach ($bucket in $Buckets) {
  if ($bucket -notin $EnabledBuckets) {
    scoop bucket add $bucket
  }
}

$GlobalApps = $(
  "vcredist2022"
)

# --- CLI Tools (modern replacements & terminal productivity) ---
$CliTools = $(
  "ast-grep"      # structural code search and rewrite (sg)
  "atuin"         # shell history in SQLite, searchable and syncable
  "bat"           # cat replacement with syntax highlighting
  "bottom"        # resource monitor (btop alternative)
  "broot"         # directory tree navigator
  "btop"          # resource monitor
  "coreutils"
  "dark"          # WiX installer decompiler
  "delta"         # git diff viewer
  "duf"           # df replacement
  "dust"          # du replacement
  "eza"           # ls replacement with git integration
  "fastfetch"     # system info
  "fd"            # find replacement
  "ffmpeg"        # video thumbnails
  "fx"            # interactive JSON viewer
  "fzf"           # fuzzy finder
  "gh"              # GitHub CLI
  "glow"          # markdown renderer
  "imagemagick"   # font, HEIC, JPEG XL preview
  "jid"           # JSON interactive digger
  "jq"            # JSON processor
  "lazygit"       # git TUI
  "less"
  "lsd"           # ls replacement
  "mise"          # runtime versions per project (node, python, java, ...)
  "nano"
  "neovim"        # Modern vim
  "poppler"       # PDF preview
  "procs"         # ps replacement
  "resvg"         # SVG preview
  "ripgrep"       # grep replacement (rg)
  "scoop-search"  # faster scoop search
  "sd"            # sed replacement
  "shellcheck"    # shell script linter (CI runs it too)
  "tldr"          # man replacement
  "typst"         # typesetting compiler
  "universal-ctags"
  "vim"
  "xh"            # curl/httpie replacement
  "yazi"          # terminal file manager
  "yt-dlp"        # Video downloader
  "z"             # jump between directories
  "zoxide"        # cd replacement
)

# --- Shell & PowerShell ---
$ShellTools = $(
  "oh-my-posh"        # prompt theme engine
  "openssh"
  "posh-git"          # PowerShell Git integration
  "psreadline"
  "pwsh"              # PowerShell 7
  "scoop-completion"
  "terminal-icons"    # file/folder icons in terminal
)

# --- Desktop Apps ---
$DesktopApps = $(
  "7zip"
  "bitwarden"
  "bulk-crap-uninstaller"
  "cherry-studio"     # AI Studio
  "crystaldiskinfo"
  "dismplusplus"
  "ditto"             # clipboard manager
  "gitahead"
  "imageglass"
  "joplin"
  "macast"
  "marktext"
  "musicbee"
  "nexusfont"
  "obsidian"
  "openlogi"          # Logitech device settings
  "picard"            # music tagger
  "quicklook"
  "screentogif"
  "snipaste"
  "spacesniffer"
  "sumatrapdf"
  "sysinternals"
  "treesize-free"
  "upscayl"           # AI image upscaler
  "vscode"
  "windirstat"
  # "eartrumpet"
  # "extras/balabolka"
  # "extras/easy-context-menu"
  # "extras/nilesoft-shell"
  # "googlechrome"
  # "onefetch"
  # "potplayer"
  # "powertoys"
  # "trafficmonitor"   # taskbar network/CPU monitor
  # "translucenttb"    # transparent taskbar
  # "twinkle-tray"
  # "winmerge"
  # "zed"              # Rust editor
)

# --- Dev Runtimes ---
$DevRuntimes = $(
  "bun"             # JS runtime
  # "nvm"           # Node version manager - official installer; scoop's package cannot unpack Inno Setup 6.7
  "openjdk"
  "pnpm"            # Node package manager
  "python314"
  "uv"              # fast Python package manager
)

# --- Dev Tools (optional, prompted during setup) --
$DevTools = $(
  "aws-iam-authenticator" # AWS K8s auth
  "azure-kubelogin" # Azure K8s auth
  "azurestorageexplorer" # Azure Storage browser
  "dbeaver"         # database GUI
  "dive"            # Docker image layer analysis
  "fork"            # Git GUI
  "github"          # GitHub Desktop
  "helm"            # Kubernetes package manager
  "hoppscotch"      # API testing
  "k9s"             # Kubernetes TUI
  "kubectl"         # Kubernetes CLI
  "mremoteng"       # remote connection manager
  "openssl"         # crypto toolkit
  "redis-tui"       # Redis TUI client
  "sbt"             # Scala build tool
  "sqlite"          # embedded database
  "terraform"       # Infrastructure as Code
  "tilt"            # K8s dev workflow
  "winscp"          # SFTP/FTP client
)

$Fonts = $(
  "AnonymousPro-NF-Mono"
  "CascadiaCode-NF-Mono"
  "FiraCode-NF-Mono"
  "Hack-NF-Mono"
  "UbuntuMono-NF-Mono"
  "Iosevka-NF-Mono"
  "IosevkaTerm-NF-Mono"
  "JetBrainsMono-NF-Mono"
  "SourceCodePro-NF-Mono"
  "Maple-Mono-NF"
  # "CascadiaCode-NF"
  # "FiraMono-NF"
  # "Hack-NF"
  # "JetBrainsMono-NF"
  # "SourceCodePro-NF"
  # "VictorMono-NF"
)

$InstallSummaries += Install-Packages -PackageManager 'scoop' -Packages $GlobalApps -GlobalInstall -Label "Global Dependencies"

# nerd-fonts
# Currently, on Windows 11 Version 22H2 (OS Build 22621) or later,
# Font installation only works when installing font for all users.
$InstallSummaries += Install-Packages -PackageManager 'scoop' -Packages $Fonts -GlobalInstall -Label "Nerd Fonts"

$InstallSummaries += Install-Packages -PackageManager 'scoop' -Packages $CliTools -Label "CLI Tools"
$InstallSummaries += Install-Packages -PackageManager 'scoop' -Packages $ShellTools -Label "Shell & PowerShell"
$InstallSummaries += Install-Packages -PackageManager 'scoop' -Packages $DesktopApps -Label "Desktop Apps"
$InstallSummaries += Install-Packages -PackageManager 'scoop' -Packages $DevRuntimes -Label "Dev Runtimes"

# Dev Tools - optional, prompt user
$installDevTools = Read-Host "`nInstall Dev Tools (K8s, Terraform, DB tools, etc.)? [y/N]"
if ($installDevTools -eq 'y' -or $installDevTools -eq 'Y') {
  $InstallSummaries += Install-Packages -PackageManager 'scoop' -Packages $DevTools -Label "Dev Tools"
}
else {
  Write-Host "Skipping Dev Tools." -ForegroundColor Yellow
}

# additional dev tools
# scoop install
#  helm
#  openlens
#  mremoteng
#  dbeaver
#  github
#  gh
#  zoom
#  nodejs
#  azure-cli
#  posh-docker # Import-Module posh-docker
#  main/ctop # Top-like interface for container metrics.
#  hadolint
#  hyperfine # A command-line benchmarking tool.
#  wixtoolset
#  extras/hoppscotch


# scoop bucket add dorado https://github.com/chawyehsu/dorado
# scoop install dorado/qqmusic
# scoop install dorado/qqplayer

$RegItems = @(
  #   "$Home\scoop\apps\eartrumpet\current\add-startup.reg"
  "$Home\scoop\apps\python314\current\install-pep-514.reg"
  "$Home\scoop\apps\vscode\current\install-associations.reg"
  "$Home\scoop\apps\7zip\current\install-context.reg"
)

Write-Host "Importing Reg Items..."
foreach ($item in $RegItems) {
  if (Test-Path $item -PathType Leaf) {
    Write-Host  -NoNewline "Importing ${item}..."
    $null = Start-Process reg.exe -ArgumentList "import `"$item`"" -Wait -NoNewWindow
    Write-Host "Done!"
  }
}
