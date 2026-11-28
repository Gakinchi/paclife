function Get-PacLifePromptText {
    <#
    .SYNOPSIS
        Called by the prompt wrapper on every prompt with the wrapped prompt's
        output; returns the prompt string the host should show. This is the one
        place that chooses between the statusline modes (inline, pinned, pane).
    .NOTES
        Budget < 10 ms — all context reads are mtime-cached, no network ever.
        Disable-PacLife recognises the prompt wrapper by this function's name.
    #>
    [CmdletBinding()]
    param(
        $PromptOutput
    )

    $text = @($PromptOutput) -join ''
    if (-not $script:StatusLineActive) { return $text }

    try {
        $context = Get-PacContext
        Set-PacLifeWindowTitle -Context $context
        $mode = Get-PacLifeMode -Config $context.Config

        # Give back what the other modes own (both are no-ops when nothing is held),
        # so changing "mode" in the config takes effect on the next prompt.
        if ($mode -ne 'pinned') { Reset-PacLifeScrollRegion }
        if ($mode -ne 'pane') { Stop-PacLifePane }

        if ($mode -eq 'pinned') {
            Update-PacLifePinnedRow -Context $context
        } elseif ($mode -eq 'pane' -and (Update-PacLifePane)) {
            # the pane draws the statusline; the prompt stays as it is
        } else {
            $text = Add-PacLifeInlineLine -Text $text -Context $context
        }
    } catch {
        Write-Verbose "PacLife: statusline update failed: $_"
    }
    return $text
}

function Add-PacLifeInlineLine {
    <#
    .SYNOPSIS
        Inline mode: returns the prompt text with the statusline as its first
        line. The statusline is then ordinary terminal output and scrolls into
        scrollback with everything else.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string]$Text,
        [Parameter(Mandatory)] $Context
    )

    $line = Format-PacLifeSegments -Context $Context -Width (Get-PacLifeConsoleWidth)
    if (-not $env:NO_COLOR) { $line += "$([char]27)[0m" }
    $Text = "$line`n$Text"

    # Set after the wrapped prompt ran: oh-my-posh sets its own count every prompt.
    Set-PacLifeExtraPromptLines -Count ($Text.Split("`n").Count - 1)
    return $Text
}

function Set-PacLifeExtraPromptLines {
    <#
    .SYNOPSIS
        Tells PSReadLine how many prompt lines precede the input line, so it
        redraws a multi-line prompt from the top (Ctrl+L, vi-mode, transient
        prompts). Does nothing when PSReadLine is not loaded — and never loads it.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Session-only PSReadLine option; restored by Disable-PacLife')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Named after the PSReadLine option it sets')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [int]$Count
    )

    if (-not (Get-Module -Name PSReadLine)) { return }
    try { Set-PSReadLineOption -ExtraPromptLineCount $Count } catch { Write-Verbose "PacLife: ExtraPromptLineCount not set: $_" }
}

function Get-PacLifeConsoleWidth {
    # 0 = unknown: Format-PacLifeSegments then renders without width fitting
    try { return [Console]::WindowWidth } catch { Write-Verbose 'PacLife: [Console]::WindowWidth unavailable.' }
    try { return $Host.UI.RawUI.WindowSize.Width } catch { Write-Verbose 'PacLife: host window size unavailable.' }
    return 0
}

function Set-PacLifeWindowTitle {
    <#
    .SYNOPSIS
        Keeps the terminal tab title in sync with the environment (both modes).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Sets the tab title only; restored by Disable-PacLife')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Context
    )

    if (-not $Context.Config.windowTitle) { return }
    try {
        $title = switch ($Context.State) {
            'Connected'     { "⚡ $($Context.EnvironmentName)" }
            'NoEnvironment' { '⚡ pac: no environment' }
            default         { $null }
        }
        if ($title) { $Host.UI.RawUI.WindowTitle = $title }
    } catch { Write-Verbose "PacLife: window title update failed: $_" }
}
