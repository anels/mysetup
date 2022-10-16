# GitTools Module - PowerShell entry points for the shared git scripts.
# The logic lives in common/git/bin and is registered as git aliases by setup.ps1.

# Renamed from Create-CherryPickPR to New-CherryPickPR to use an approved PowerShell verb
function New-CherryPickPR {
    param(
        [Parameter(Mandatory=$true)][string]$commitToCherryPick,
        [Parameter(Mandatory=$true)][string]$destinationBranch
    )

    git cherry-pick-pr $commitToCherryPick $destinationBranch
}

# Keep Create-CherryPickPR as an alias for backward compatibility
New-Alias -Name Create-CherryPickPR -Value New-CherryPickPR

# Renamed from Cleanup-GitBranch to Clear-GitBranch to use an approved PowerShell verb
function Clear-GitBranch {
    git clear-branches
}

# Keep Cleanup-GitBranch as an alias for backward compatibility
New-Alias -Name Cleanup-GitBranch -Value Clear-GitBranch

# Make sure to explicitly export the functions so they're available when imported
Export-ModuleMember -Function New-CherryPickPR, Clear-GitBranch -Alias Create-CherryPickPR, Cleanup-GitBranch
