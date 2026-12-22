Import-Module (Join-Path $PSScriptRoot "..\dotfiles\modules\PackageManager.psm1") -Force

Write-Host ""
Write-Host "Installing Python CLI tools with uv..." -ForegroundColor Green
Write-Host "------------------------------------" -ForegroundColor Green

# Shared with macOS: one tool per line, extra words are uv tool install arguments
$uvToolsFile = Join-Path $PSScriptRoot "..\..\common\uv\tools.txt"

if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
    Write-Host "uv is not installed. Skipping Python CLI tools." -ForegroundColor Yellow
}
elseif (-not (Test-Path $uvToolsFile)) {
    Write-Host "Shared uv tool list not found: $uvToolsFile" -ForegroundColor Red
}
else {
    $UvTools = @()
    $UvToolExtras = @{}
    foreach ($line in Get-Content $uvToolsFile) {
        $words = @(($line -replace '#.*$', '').Trim() -split '\s+' | Where-Object { $_ })
        if ($words.Count -eq 0) { continue }
        $UvTools += $words[0]
        if ($words.Count -gt 1) { $UvToolExtras[$words[0]] = $words[1..($words.Count - 1)] }
    }

    # Older setups installed these into the global Python with pip. Its Scripts folder comes
    # before the uv shims on PATH, so the old copies would keep running instead of the uv ones.
    $legacyPip = @($UvTools) + @('beancount', 'beanquery', 'beangulp')
    if (Get-Command python -ErrorAction SilentlyContinue) {
        & {
            # pip writes warnings to stderr, which must not stop setup
            $ErrorActionPreference = 'Continue'
            $installed = @(python -m pip list --format=json 2>$null | ConvertFrom-Json | ForEach-Object { $_.name.ToLower() })
            $stale = @($legacyPip | Where-Object { $_.ToLower() -in $installed })
            if ($stale) {
                Write-Host "Removing old global pip copies: $($stale -join ', ')" -ForegroundColor Yellow
                python -m pip uninstall -y @stale 2>&1 | Out-Null
            }
        }
    }

    $InstallSummaries += Install-Packages -PackageManager 'uv' -Packages $UvTools -ExtraArgs $UvToolExtras -Label "Python CLI tools (uv)"
}

# uv tool install git+https://github.com/beancount/beanprice.git
# uv tool install pricehist
