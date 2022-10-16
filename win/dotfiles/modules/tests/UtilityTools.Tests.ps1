BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\UtilityTools.psm1') -Force
}

AfterAll {
    Remove-Module UtilityTools -Force -ErrorAction SilentlyContinue
}

Describe 'UtilityTools' {
    It 'exports its public functions' {
        $expected = @(
            'Measure-Command2', 'Update-All', 'Open-PSHistory', 'Open-Hosts',
            'Get-EnvironmentVariables', 'Test-WebsiteStatus', 'Get-MyPublicIP',
            'Invoke-CleanScript', 'Test-Admin', 'Get-ScriptDirectory', 'Show-Path',
            'Test-CommandInstalled', 'Install-IfMissing'
        )
        foreach ($name in $expected) {
            Get-Command -Module UtilityTools -Name $name | Should -Not -BeNullOrEmpty
        }
    }

    Context 'Test-CommandInstalled' {
        It 'returns true for an existing command' {
            Test-CommandInstalled -Command 'Get-ChildItem' | Should -BeTrue
        }

        It 'returns false for a missing command' {
            Test-CommandInstalled -Command 'definitely-missing-command-xyz' | Should -BeFalse
        }
    }

    Context 'Show-Path' {
        It 'prints every PATH entry, one per line' {
            $expected = @($env:Path -split ';' | Where-Object { $_ })
            $actual = @(Show-Path 6>&1 | ForEach-Object { $_.ToString() })
            $actual | Should -Be $expected
        }
    }

    Context 'Test-Admin' {
        It 'returns a boolean' {
            Test-Admin | Should -BeOfType [bool]
        }
    }

    Context 'Get-ScriptDirectory' {
        It 'returns the module directory' {
            $expected = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
            Get-ScriptDirectory | Should -Be $expected
        }
    }
}
