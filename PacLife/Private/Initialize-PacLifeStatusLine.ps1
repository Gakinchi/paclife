function Test-PacLifeVtSupport {
    <#
    .SYNOPSIS
        Capability check, not version check: any VT-capable terminal qualifies
        (Windows Terminal, VS Code terminal, ConEmu, iTerm2, ...) on both
        powershell.exe 5.1 and pwsh 7+. Legacy conhost without VT → $false.
    #>
    [CmdletBinding()]
    param()

    if ($env:PACLIFE_FORCE_VT -eq '1') { return $true }
    try {
        if ([Console]::IsOutputRedirected) { return $false }
    } catch { return $false }

    if ($env:WT_SESSION) { return $true }
    if ($env:TERM_PROGRAM) { return $true }
    if ($env:ConEmuANSI -eq 'ON') { return $true }
    if ($env:TERM -and $env:TERM -ne 'dumb') { return $true }

    $supportsVt = $Host.UI.PSObject.Properties['SupportsVirtualTerminal']
    if ($supportsVt -and $supportsVt.Value) { return $true }
    return $false
}

function Initialize-PacLifeStatusLine {
    <#
    .SYNOPSIS
        Activates the statusline: wraps the existing prompt function (composing
        with oh-my-posh/starship — the original prompt still runs) so every
        prompt carries the statusline. Returns $true when active.
    #>
    [CmdletBinding()]
    param()

    if ($script:StatusLineActive) { return $true }
    if (-not (Test-PacLifeVtSupport)) {
        Write-Verbose 'PacLife: terminal has no VT support — statusline skipped.'
        return $false
    }

    # Snapshots that Disable-PacLife hands back
    $script:OriginalPrompt = $function:global:prompt
    if (-not $script:OriginalPrompt) {
        $script:OriginalPrompt = {
            "PS $($ExecutionContext.SessionState.Path.CurrentLocation)$('>' * ($nestedPromptLevel + 1)) "
        }
    }
    try { $script:OriginalTitle = $Host.UI.RawUI.WindowTitle } catch { $script:OriginalTitle = $null }
    if (Get-Module -Name PSReadLine) {
        try { $script:OriginalExtraPromptLines = (Get-PSReadLineOption).ExtraPromptLineCount } catch { Write-Verbose "PacLife: PSReadLine options unavailable: $_" }
    }
    $script:StatusLineActive = $true

    # The wrapper is created in module scope, so it can call private functions.
    # The wrapped prompt MUST be the first statement: oh-my-posh and starship read
    # $? on entry to show the last command's status, and any statement run before
    # them resets it to $true.
    $function:global:prompt = {
        $paclifeWrapped = & $script:OriginalPrompt
        Get-PacLifePromptText -PromptOutput $paclifeWrapped
    }

    # First draw now rather than at the first prompt: pinned paints its row and
    # pane opens its pane while the screen is still empty. Inline has nothing to
    # draw yet — its line arrives with the prompt.
    $null = Get-PacLifePromptText -PromptOutput ''
    return $true
}
