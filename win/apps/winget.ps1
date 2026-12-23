# Import PackageManager module
Import-Module "$PSScriptRoot\..\dotfiles\modules\PackageManager.psm1" -Force

Write-Host ""
Write-Host "Installing Applications from WinGet..." -ForegroundColor Green
Write-Host "------------------------------------" -ForegroundColor Green

if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
  Write-Host "WinGet is not installed. Skipping." -ForegroundColor Yellow
  return
}

# GUI or service-based apps whose installer builds integrate with Windows better
# than Scoop's portable builds (services, shell integration, package identity,
# auto-update). CLI tools stay in scoop.ps1.
$WingetApps = @(
  "Anthropic.ClaudeCode"
  "Builtbybel.FluentCleaner"
  "Daum.PotPlayer"
  "Devolutions.UniGetUI"
  "DORON177.BatteryHub"
  "Google.Chrome"
  "Microsoft.PowerToys"
  "Microsoft.WindowsTerminal"
  "MPC-BE.MPC-BE"
  "Ollama.Ollama"
  "OpenAI.ChatGPT"
  "Ray-lea.Argus"
  "T3Tools.T3Code"
  "Tailscale.Tailscale"
  "Tencent.WeChat.Universal"
  "voidtools.Everything"
)

$InstallSummaries += Install-Packages -PackageManager 'winget' -Packages $WingetApps -Label "WinGet Apps"
