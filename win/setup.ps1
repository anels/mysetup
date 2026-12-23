# Check for admin privileges at start
[bool]$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

# SETUP_SKIP_INSTALLS=1 skips Scoop, WinGet, GitHub apps, uv tools and Python. CI uses it to test the
# linking steps. Admin is refused only because Scoop refuses it, so a run without installs may be
# elevated, which GitHub's Windows runners always are.
$skipInstalls = $env:SETUP_SKIP_INSTALLS -eq '1'

if ($isAdmin -and -not $skipInstalls) {
    Write-Host "Please run this script in non-admin" -ForegroundColor Yellow
    exit 1
}

# Helper Functions
class SetupHelper {
    static [bool] TestCommand([string]$cmdname) {
        return [bool](Get-Command -Name $cmdname -ErrorAction SilentlyContinue)
    }

    static [void] WriteInfo([string]$msg) {
        Write-Host "`n$msg`n------------------------------------" -ForegroundColor Green
    }

    static [void] SyncEnvVariables() {
        $Env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
                    [System.Environment]::GetEnvironmentVariable("Path", "User")
    }
}

# Improved symlink creation with error handling and validation
Function New-SoftLink {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$Source,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$Target
    )

    try {
        if (!(Test-Path $Source)) {
            throw "Source path does not exist: $Source"
        }

        # Developer Mode or an elevated token can create symlinks without gsudo
        $canLinkDirectly = $isAdmin
        try {
            $regKey = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock" -Name "AllowDevelopmentWithoutDevLicense" -ErrorAction SilentlyContinue
            if ($regKey -and $regKey.AllowDevelopmentWithoutDevLicense -eq 1) {
                $canLinkDirectly = $true
            }
        } catch {
            # Key is absent on systems that never enabled Developer Mode
        }
        # A SETUP_SKIP_INSTALLS=1 run on a fresh machine has not installed gsudo
        if (-not $canLinkDirectly -and -not [SetupHelper]::TestCommand('gsudo')) {
            throw "Creating $Target needs Developer Mode, an elevated shell, or gsudo. Enable Developer Mode or run a full setup first."
        }

        # Test-Path is false for a dangling symlink, which would then make mklink fail
        $item = Get-Item -LiteralPath $Target -Force -ErrorAction SilentlyContinue
        if ($item) {
            if ($item.LinkType -eq 'SymbolicLink') {
                if ($canLinkDirectly) { Remove-Item -LiteralPath $Target -Force } else { gsudo Remove-Item -LiteralPath $Target -Force }
            } else {
                $backupPath = "$Target.backup_$(Get-Date -f yyyyMMdd_HHmmss)"
                if ($canLinkDirectly) { Rename-Item -LiteralPath $Target -NewName (Split-Path $backupPath -Leaf) -Force } else { gsudo Rename-Item -LiteralPath $Target -NewName (Split-Path $backupPath -Leaf) -Force }
                Write-Host "Backed up existing file to $backupPath" -ForegroundColor Yellow
            }
        }

        $targetDir = Split-Path -Parent $Target
        if (!(Test-Path $targetDir)) {
            New-Item -Path $targetDir -ItemType Directory -Force | Out-Null
        }

        $isDir = Test-Path -PathType Container $Source
        $mklinkArgs = if ($isDir) { "mklink /D `"$Target`" `"$Source`"" } else { "mklink `"$Target`" `"$Source`"" }
        # Keep mklink's own message so a failure says why
        if ($canLinkDirectly) {
            $mklinkOutput = cmd.exe /c "$mklinkArgs 2>&1"
        } else {
            $mklinkOutput = gsudo cmd.exe /c "$mklinkArgs 2>&1"
        }
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $Target)) {
            throw "mklink failed for $Target (exit code $LASTEXITCODE): $($mklinkOutput -join ' ')"
        }
        Write-Host "Created Soft link: $Target -> $Source" -ForegroundColor Green
    }
    catch {
        # The caller's catch prints the message, so rethrow without printing it twice
        throw "Failed to create symlink: $_"
    }
}

# Optimized package manager installation functions
Function Install-ToolIfMissing {
    param (
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][scriptblock]$InstallScript
    )

    if (-Not ([SetupHelper]::TestCommand($Name))) {
        [SetupHelper]::WriteInfo("Installing $Name...")
        & $InstallScript
        [SetupHelper]::SyncEnvVariables()
    }
}

# Setup logging
$logDir = Join-Path $PSScriptRoot "log"
if (!(Test-Path $logDir)) { New-Item -Path $logDir -ItemType Directory | Out-Null }
Start-Transcript -Path (Join-Path $logDir "setup_$(Get-Date -f yyyyMMddHHmmss).log")

# Main setup execution with error handling
try {
    $ErrorActionPreference = "Stop"

    [SetupHelper]::WriteInfo("Starting Windows Setup Script v1.0")

    # Each Install-Packages call appends its summary here, so the end of setup can report failures
    $InstallSummaries = @()

    if ($skipInstalls) {
        Write-Host "SETUP_SKIP_INSTALLS=1: skipping Scoop, WinGet, GitHub apps, uv tools and Python installs." -ForegroundColor Yellow
    } else {
        # Any other value would silently run the full install, so say so
        if ($env:SETUP_SKIP_INSTALLS) {
            Write-Host "SETUP_SKIP_INSTALLS=$env:SETUP_SKIP_INSTALLS is ignored. Set it to 1 to skip installs." -ForegroundColor Yellow
        }

        # Install package managers
        Install-ToolIfMissing -Name "scoop" -InstallScript {
            Invoke-RestMethod get.scoop.sh | Invoke-Expression

            # Configure scoop
            $scoopConfig = @{
                'show_update_log' = $false
                'aria2-enabled' = $true
                'aria2-split' = 32
                'aria2-max-connection-per-server' = 16
                'aria2-min-split-size' = '1M'
                'aria2-warning-enabled' = $false
                'aria2-options' = '-q'
            }

            foreach ($key in $scoopConfig.Keys) {
                scoop config $key $scoopConfig[$key]
            }
        }

        # Scoop's own dependencies, ensured separately so a partial setup self-heals
        foreach ($tool in @('aria2', 'gsudo', 'git')) {
            Install-ToolIfMissing -Name $tool -InstallScript ([scriptblock]::Create("scoop install $tool"))
        }

        # Configure gsudo. The cache mode is a persistent setting, so finally restores it even when setup fails.
        $gsudoConfigChanged = $true
        gsudo config LogLevel "Error" | Out-Null
        gsudo config CacheMode Auto

        # Install applications and configure system
        . $PSScriptRoot\apps\scoop.ps1
        [SetupHelper]::SyncEnvVariables()
        . $PSScriptRoot\apps\winget.ps1
        . $PSScriptRoot\apps\github-apps.ps1

        # One Python for every uv project: install 3.14 and make it the global default
        if (Get-Command uv -ErrorAction SilentlyContinue) {
            uv python install 3.14 --default
            uv python pin --global 3.14
        }

        # Python CLI tools, after the Python they run on
        . $PSScriptRoot\apps\uv-tools.ps1
    }

    # Setup VS Code if installed
    if ([SetupHelper]::TestCommand('code')) {
        [SetupHelper]::WriteInfo("Setting up VS Code...")
        . $PSScriptRoot\vscode\vscode.ps1
        # VS Code has no include directive, so the shared settings file is linked directly
        New-SoftLink -Source "$PSScriptRoot\..\common\vscode\settings.json" -Target "$HOME\scoop\apps\vscode\current\data\user-data\User\settings.json"
    }

    # Setup Windows Terminal
    [SetupHelper]::WriteInfo("Setting up Windows Terminal...")
    New-SoftLink -Source "$PSScriptRoot\windows-terminal\settings.json" -Target "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"

    # Git configuration
    [SetupHelper]::WriteInfo("Setting up Git...")

    # git refuses to work in repositories whose files look owned by another account
    # (OneDrive-synced folders, files written by elevated tools). This machine trusts
    # every directory; narrow it to specific paths if that trade-off is not wanted.
    if ("*" -notin @(git config --global --get-all safe.directory)) {
        git config --global --add safe.directory "*"
    }

    # Includes and shared aliases are registered by one script for both platforms.
    # Forward slashes keep the paths intact when git hands them to sh.
    $gitBinDir = (Resolve-Path (Join-Path $PSScriptRoot "..\common\git\bin")).Path -replace '\\', '/'
    $dotfilesDir = (Join-Path $PSScriptRoot "dotfiles") -replace '\\', '/'
    bash "$gitBinDir/git-setup-config" $dotfilesDir ($HOME -replace '\\', '/') $gitBinDir
    if ($LASTEXITCODE -ne 0) {
        throw "git-setup-config failed with exit code $LASTEXITCODE"
    }

    # Dotfiles setup
    [SetupHelper]::WriteInfo("Setting up dotfiles...")

    # Create PowerShell profile directory if it doesn't exist
    $profileDir = Split-Path -Parent $PROFILE
    if (-not (Test-Path $profileDir)) {
        New-Item -ItemType Directory -Path $profileDir -Force | Out-Null
    }

    # Create profile.local.ps1 if it doesn't exist
    $localProfilePath = Join-Path $Home "profile.local.ps1"
    if (-not (Test-Path $localProfilePath)) {
        Write-Host "Creating profile.local.ps1..."
        $dotfilesModulesPath = Join-Path $PSScriptRoot "dotfiles\modules"
        $templatePath = Join-Path $PSScriptRoot "dotfiles\profile.local.template.ps1"
        if (Test-Path $templatePath) {
            $templateContent = Get-Content -Path $templatePath -Raw
            $templateContent = $templateContent -replace '\[DOTFILES_MODULES_PATH\]', $dotfilesModulesPath
            $templateContent | Out-File -FilePath $localProfilePath -Encoding UTF8
            Write-Host "Created profile.local.ps1 at: $localProfilePath from template" -ForegroundColor Green
        }
    } else {
        Write-Host "profile.local.ps1 already exists at: $localProfilePath" -ForegroundColor Yellow
    }

    # WSL limits are machine specific, so copy the template once instead of linking it
    $wslConfigPath = Join-Path $Home ".wslconfig"
    $wslTemplatePath = Join-Path $PSScriptRoot "dotfiles\wslconfig.template"
    if (-not (Test-Path $wslConfigPath) -and (Test-Path $wslTemplatePath)) {
        Copy-Item -Path $wslTemplatePath -Destination $wslConfigPath
        Write-Host "Created .wslconfig at: $wslConfigPath from template" -ForegroundColor Green
    }

    # Claude Code global rules, shared between machines. ~\.claude\CLAUDE.md imports it with @shared.md
    New-SoftLink -Source "$PSScriptRoot\..\common\claude\shared.md" -Target "$HOME\.claude\shared.md"

    # Claude Code loads only CLAUDE.md, so the link above does nothing without this import.
    # WriteAllText writes UTF-8 without a BOM, so line 1 starts with @shared.md exactly.
    # Errors here only warn. Under ErrorActionPreference Stop, a broken CLAUDE.md symlink would end the whole setup.
    $claudeMdPath = Join-Path $HOME ".claude\CLAUDE.md"
    try {
        if (-not (Test-Path $claudeMdPath)) {
            [System.IO.File]::WriteAllText($claudeMdPath, "@shared.md`n")
            Write-Host "Created CLAUDE.md at: $claudeMdPath importing @shared.md" -ForegroundColor Green
        } elseif (-not (Select-String -LiteralPath $claudeMdPath -Pattern '^@shared\.md\s*$' -Quiet)) {
            $claudeMdContent = [System.IO.File]::ReadAllText($claudeMdPath)
            [System.IO.File]::WriteAllText($claudeMdPath, "@shared.md`n`n$claudeMdContent")
            Write-Host "Added @shared.md import to existing $claudeMdPath. Remove rules there that shared.md now covers." -ForegroundColor Yellow
        }
    } catch {
        Write-Host "Could not add the @shared.md import to ${claudeMdPath}: $_" -ForegroundColor Yellow
    }

    # Create symbolic link for terminal tools cheatsheet (next to profile so $PSScriptRoot resolves it)
    $sourceCheatsheet = Join-Path $PSScriptRoot "terminal-tools-cheatsheet.md"
    if (Test-Path $sourceCheatsheet) {
        New-SoftLink -Source $sourceCheatsheet -Target (Join-Path $profileDir "terminal-tools-cheatsheet.md")
    }

    # Create symbolic link for PowerShell profile
    $sourceProfile = Join-Path "$PSScriptRoot\dotfiles" "Microsoft.PowerShell_profile.ps1"
    if (Test-Path $sourceProfile) {
        # Create symlink for Windows PowerShell 5.1
        New-SoftLink -Source $sourceProfile -Target $PROFILE

        # Create symlink for PowerShell 7+ (pwsh) if installed
        if ([SetupHelper]::TestCommand('pwsh')) {
            # Single quotes so pwsh reports its own $PROFILE instead of expanding ours
            $pwshProfilePath = pwsh -NoProfile -Command '$PROFILE'

            if ($pwshProfilePath -and $pwshProfilePath -ne $PROFILE) {
                New-SoftLink -Source $sourceProfile -Target $pwshProfilePath
            }
        }
    }

    $failedPackages = ($InstallSummaries | Measure-Object -Property Failed -Sum).Sum
    if ($failedPackages) {
        [SetupHelper]::WriteInfo("Setup completed, but $failedPackages package(s) failed to install. See FAILED lines above.")
    } else {
        [SetupHelper]::WriteInfo("Setup completed successfully!")
    }
    Write-Host "Tip: Run 'cheat' in PowerShell to view the terminal tools cheatsheet." -ForegroundColor Cyan
}
catch {
    Write-Host "Setup failed: $_" -ForegroundColor Red
    exit 1
}
finally {
    # gsudo may be missing when its install failed, and a second throw here would skip Stop-Transcript
    if ($gsudoConfigChanged -and [SetupHelper]::TestCommand('gsudo')) {
        gsudo config CacheMode Explicit
        gsudo config LogLevel "Info" | Out-Null
    }
    Stop-Transcript
}
