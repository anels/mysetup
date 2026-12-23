# Apps with no package in WinGet or in the Scoop buckets this repo uses, installed from their
# GitHub releases. Most of them are not code signed, so each version is pinned with its SHA-256.
# All of them can update themselves, so a pin only decides the first version a new machine gets.
# To move a pin, change Tag, File and Sha256 together.
#
# Exe is where the app lands. DisplayName also finds copies installed in another folder.
$GitHubApps = @(
    @{
        # Last signed Windows build: v0.110.0 to v0.112.0 have no Authenticode signature
        DisplayName = "Token Monitor"
        Repo        = "Javis603/token-monitor"
        Tag         = "v0.109.0"
        File        = "Token-Monitor-Setup-0.109.0.exe"
        Sha256      = "a45f259e0819adaacabc350799458477347d0e315e82fca2e2cd63246adff731"
        Arguments   = @("/S")
        Exe         = "$env:LOCALAPPDATA\Programs\Token Monitor\Token Monitor.exe"
    }
    @{
        # A zip with one top-level Atrium folder. The app registers itself on first start.
        DisplayName = "Atrium"
        Repo        = "wynter-yaxley/atrium-desktop"
        Tag         = "v3.3.0"
        File        = "Atrium-3.3.0-win-x64.zip"
        Sha256      = "b89a58c724a6b21a13fa034a786eebd0c6ccf3c57e4bb21f6ee9a4bb31ca0492"
        Exe         = "$env:LOCALAPPDATA\Programs\Atrium\Atrium.exe"
    }
    @{
        DisplayName = "rustyfiles"
        Repo        = "gelenmedya/rustyfiles"
        Tag         = "v1.3.3"
        File        = "rustyfiles-win-Setup.exe"
        Sha256      = "279d9c10f6d67260a65a08278aeaa7f40d5b1c6c4d64533f6c7a62192feb8a05"
        Arguments   = @("--silent")
        Exe         = "$env:LOCALAPPDATA\rustyfiles\current\rustyfiles.exe"
    }
    @{
        DisplayName = "NodeLane Island"
        Repo        = "Wy2926/nodelane-island"
        Tag         = "v0.4.11"
        File        = "Island-0.4.11-windows-x64-setup.exe"
        Sha256      = "2cfc37e108f6e6eec2af5cf446d7a8a6bbd1a47c6e074ffeaac12f94aa74f9ec"
        Arguments   = @("/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART")
        Exe         = "$env:LOCALAPPDATA\Programs\NodeLane Island\island.exe"
    }
)

function Install-GitHubApp {
    param([hashtable]$App)

    $tempDir = Join-Path ([IO.Path]::GetTempPath()) "github-app-$([guid]::NewGuid())"
    # The progress bar makes large downloads very slow in Windows PowerShell 5.1
    $ProgressPreference = 'SilentlyContinue'
    try {
        New-Item -ItemType Directory -Path $tempDir | Out-Null
        $file = Join-Path $tempDir $App.File
        Invoke-WebRequest "https://github.com/$($App.Repo)/releases/download/$($App.Tag)/$($App.File)" -OutFile $file -UseBasicParsing

        $hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
        if ($hash -ne $App.Sha256) { throw "SHA-256 mismatch, got $hash" }

        if ($App.File -like '*.zip') {
            $appDir = Split-Path $App.Exe
            # Without Stop, a file it cannot replace is skipped and the install looks fine
            Expand-Archive -LiteralPath $file -DestinationPath (Split-Path $appDir) -Force -ErrorAction Stop
            $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut(
                (Join-Path ([Environment]::GetFolderPath('Programs')) "$($App.DisplayName).lnk"))
            $shortcut.TargetPath = $App.Exe
            $shortcut.WorkingDirectory = $appDir
            $shortcut.Save()
        }
        else {
            $process = Start-Process $file -ArgumentList $App.Arguments -Wait -PassThru
            if ($process.ExitCode -ne 0) { throw "installer exited with code $($process.ExitCode)" }
        }
        if (-not (Test-Path -LiteralPath $App.Exe)) { throw "$($App.Exe) is missing after the install" }
    }
    finally {
        Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ""
Write-Host "Installing Applications from GitHub releases..." -ForegroundColor Green
Write-Host "------------------------------------" -ForegroundColor Green

$githubSummary = [PSCustomObject]@{
    PackageManager = 'github'
    Total          = $GitHubApps.Count
    Installed      = 0
    Failed         = 0
    Skipped        = 0
}
$uninstallKeys = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
# Get-ItemProperty throws on a malformed value under any key, so read only DisplayName
$registeredNames = @(Get-ChildItem $uninstallKeys -ErrorAction SilentlyContinue | ForEach-Object { $_.GetValue('DisplayName') })

foreach ($app in $GitHubApps) {
    # Some display names end with the version, for example "Token Monitor 0.109.0"
    $registered = $registeredNames | Where-Object { $_ -eq $app.DisplayName -or $_ -like "$($app.DisplayName) *" }
    if ($registered -or (Test-Path -LiteralPath $app.Exe)) {
        $githubSummary.Skipped++
        Write-Host "$($app.DisplayName) (already installed)" -ForegroundColor DarkGray
        continue
    }

    Write-Host "Installing $($app.DisplayName) $($app.Tag)..."
    try {
        Install-GitHubApp -App $app
        $githubSummary.Installed++
    }
    catch {
        # One failed app must not stop setup. The end of setup reports the failure count.
        $githubSummary.Failed++
        Write-Host "$($app.DisplayName) FAILED: $($_.Exception.Message)" -ForegroundColor Red
    }
}

$InstallSummaries += $githubSummary
