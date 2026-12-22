BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\PackageManager.psm1') -Force
}

AfterAll {
    Remove-Module PackageManager -Force -ErrorAction SilentlyContinue
}

Describe 'PackageManager' {
    It 'exports Install-Packages' {
        Get-Command -Module PackageManager -Name 'Install-Packages' | Should -Not -BeNullOrEmpty
    }

    It 'rejects an unsupported package manager' {
        { Install-Packages -PackageManager 'choco' -Packages @('x') -WhatIf } | Should -Throw
    }

    It 'keeps scoop package names as-is' {
        InModuleScope PackageManager {
            $normalize = Get-NormalizeFunction -PackageManager 'scoop'
            & $normalize 'Some-Package' | Should -Be 'Some-Package'
        }
    }

    It 'lowercases winget ids' {
        InModuleScope PackageManager {
            $normalize = Get-NormalizeFunction -PackageManager 'winget'
            & $normalize 'Google.Chrome' | Should -Be 'google.chrome'
        }
    }

    It 'normalizes uv tool names to lowercase with dashes' {
        InModuleScope PackageManager {
            $normalize = Get-NormalizeFunction -PackageManager 'uv'
            & $normalize 'Git_Fame' | Should -Be 'git-fame'
        }
    }

    Context 'with a fake uv command' {
        BeforeAll {
            # The CI runner may lack uv, and Mock needs an existing command to replace
            function global:uv { }
        }

        AfterAll {
            Remove-Item Function:\uv -ErrorAction SilentlyContinue
        }

        It 'reads tool names from uv tool list, skipping executable lines' {
            InModuleScope PackageManager {
                Mock uv { 'git-fame v3.1.1'; '- git-fame'; 'fava v1.30'; '- fava' }
                Get-InstalledPackages -PackageManager 'uv' | Should -Be @('git-fame', 'fava')
            }
        }

        It 'passes extra arguments to uv tool install' {
            InModuleScope PackageManager {
                Mock uv { $global:LASTEXITCODE = 0 }
                $result = Invoke-PackageInstall -PackageManager 'uv' -PackageName 'fava' -ExtraArgs @('--with', 'beanquery')
                $result.Success | Should -BeTrue
                Should -Invoke uv -Times 1 -ParameterFilter {
                    ($args -join ' ') -eq 'tool install fava --with beanquery'
                }
            }
        }

        It 'returns the last output line as the reason when an install fails' {
            InModuleScope PackageManager {
                Mock uv { $global:LASTEXITCODE = 2; 'Resolving...'; 'error: no such package'; '' }
                $result = Invoke-PackageInstall -PackageManager 'uv' -PackageName 'nope'
                $result.Success | Should -BeFalse
                $result.Message | Should -Be 'error: no such package'
            }
        }

        It 'passes per-package extra arguments from Install-Packages' {
            InModuleScope PackageManager {
                Mock uv { $global:LASTEXITCODE = 0 } -ParameterFilter { $args[1] -eq 'install' }
                Mock uv { } -ParameterFilter { $args[1] -eq 'list' }
                $null = Install-Packages -PackageManager 'uv' -Packages @('fava', 'git-fame') -ExtraArgs @{ 'fava' = @('--with', 'beanquery') } 6>$null
                Should -Invoke uv -Times 1 -ParameterFilter { ($args -join ' ') -eq 'tool install fava --with beanquery' }
                Should -Invoke uv -Times 1 -ParameterFilter { ($args -join ' ') -eq 'tool install git-fame' }
            }
        }

        It 'counts a failed install in the summary' {
            InModuleScope PackageManager {
                Mock uv { $global:LASTEXITCODE = 2; 'error: no such package' } -ParameterFilter { $args[1] -eq 'install' }
                Mock uv { } -ParameterFilter { $args[1] -eq 'list' }
                $summary = Install-Packages -PackageManager 'uv' -Packages @('nope') 6>$null
                $summary.Failed | Should -Be 1
            }
        }
    }

    # setup.ps1 runs in Windows PowerShell 5.1 with ErrorActionPreference Stop, where 2>&1 turns any
    # native stderr line into a terminating error. uv prints its progress on stderr even on success.
    It 'treats stderr progress from a successful install as success in Windows PowerShell 5.1' -Skip:(-not (Get-Command powershell.exe -ErrorAction SilentlyContinue)) {
        $dir = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $dir | Out-Null
        try {
            Set-Content -Path (Join-Path $dir 'uv.cmd') -Value "@echo Resolved 1 package 1>&2`r`n@exit /b 0" -Encoding ASCII
            $modulePath = Join-Path $PSScriptRoot '..\PackageManager.psm1'
            $script = @"
`$ErrorActionPreference = 'Stop'
`$env:Path = '$dir;' + `$env:Path
Import-Module '$modulePath' -Force
`$result = & (Get-Module PackageManager) { Invoke-PackageInstall -PackageManager uv -PackageName demo }
"success=`$(`$result.Success)"
"@
            $scriptPath = Join-Path $dir 'run.ps1'
            Set-Content -Path $scriptPath -Value $script -Encoding ASCII
            $output = powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath
            $output | Should -Contain 'success=True'
        }
        finally {
            Remove-Item -LiteralPath $dir -Recurse -Force
        }
    }

    It 'throws when the package manager command is missing' {
        InModuleScope PackageManager {
            Mock Get-Command { $null }
            { Install-Packages -PackageManager 'scoop' -Packages @('x') -WhatIf } | Should -Throw '*is not available*'
        }
    }
}
