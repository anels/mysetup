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

    It 'normalizes pip names to lowercase with dashes' {
        InModuleScope PackageManager {
            $normalize = Get-NormalizeFunction -PackageManager 'pip'
            & $normalize 'Django_Rest_Framework' | Should -Be 'django-rest-framework'
        }
    }

    It 'throws when the package manager command is missing' {
        InModuleScope PackageManager {
            Mock Get-Command { $null }
            { Install-Packages -PackageManager 'scoop' -Packages @('x') -WhatIf } | Should -Throw '*is not available*'
        }
    }
}
