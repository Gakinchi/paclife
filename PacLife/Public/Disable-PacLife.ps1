function Disable-PacLife {
    <#
    .SYNOPSIS
        Turns off the statusline and restores the terminal (alias: lifegoeson).
        By default also removes the activation block from your PowerShell profile.
    .PARAMETER Session
        Deactivate for the current session only — leave the profile untouched.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive setup command')]
    [CmdletBinding()]
    param(
        [switch]$Session
    )

    if ($script:StatusLineActive) {
        $script:StatusLineActive = $false

        # Only restore the saved prompt if the current one is still OUR wrapper —
        # another tool (oh-my-posh re-init, starship) may have replaced it after
        # Enable, and clobbering that with a stale snapshot would break their setup.
        $currentPrompt = $function:global:prompt
        if ($currentPrompt -and $currentPrompt.ToString().Contains('Get-PacLifePromptText')) {
            $function:global:prompt = $script:OriginalPrompt
        }

        Reset-PacLifeScrollRegion
        Stop-PacLifePane

        if ($null -ne $script:OriginalExtraPromptLines) {
            Set-PacLifeExtraPromptLines -Count $script:OriginalExtraPromptLines
            $script:OriginalExtraPromptLines = $null
        }
        if ($null -ne $script:OriginalTitle) {
            try { $Host.UI.RawUI.WindowTitle = $script:OriginalTitle } catch { Write-Verbose "PacLife: title restore failed: $_" }
            $script:OriginalTitle = $null
        }
    }

    if (-not $Session) {
        Remove-PacLifeProfileBlock -Path $PROFILE
        Write-Host 'PacLife disabled and removed from your profile. Life goes on.'
    }
}
