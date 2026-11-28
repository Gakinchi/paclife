# Pinned mode: the statusline owns the top row of the terminal.
#
# A scroll region (rows 2..bottom) is what keeps the row in place, and it is also
# why pinned mode costs scrollback: terminals discard lines that scroll out of a
# region that does not start on row 1. Everything that touches the region lives
# in this file; inline mode (the default) only ever calls the reset.

function Update-PacLifePinnedRow {
    <#
    .SYNOPSIS
        Repaints the pinned top row. Runs on every prompt, so it also re-asserts
        the scroll region (heals after vim/less/Clear-Host/resize).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Redraws the screen; changes no persistent state')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Raw VT output must bypass the pipeline')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Context
    )

    $esc = [char]27
    try {
        $height = [Console]::WindowHeight
        $width = [Console]::WindowWidth
        $cursorTop = [Console]::CursorTop
    } catch {
        # Redirected/odd console handle — fall back to the host, or skip the redraw
        try {
            $size = $Host.UI.RawUI.WindowSize
            $height = $size.Height
            $width = $size.Width
            $cursorTop = $Host.UI.RawUI.CursorPosition.Y
        } catch {
            Write-Verbose 'PacLife: console dimensions unavailable — redraw skipped.'
            return
        }
    }
    if ($height -lt 3 -or $width -lt 10) { return }

    $line = Format-PacLifeSegments -Context $Context -Width $width

    $out = "${esc}7"                                  # save cursor (DECSC)
    $out += "${esc}[2;${height}r"                     # scroll region: rows 2..bottom (row 1 pinned)
    $out += "${esc}[1;1H${line}${esc}[0m${esc}[K"     # repaint row 1, clear remainder
    $out += "${esc}8"                                 # restore cursor (DECRC)
    # After Clear-Host the cursor sits on row 1 — nudge it below the statusline
    # so the prompt doesn't render on top of it.
    if ($cursorTop -le 0) { $out += "${esc}[2;1H" }

    $script:ScrollRegionSet = $true
    # $Host.UI.Write goes through WriteConsoleW (full Unicode). [Console]::Write
    # would re-encode via the console codepage and turn ⚡/⚠/powerline glyphs
    # into '?' on Windows PowerShell 5.1.
    try { $Host.UI.Write($out) } catch { [Console]::Write($out) }
}

function Reset-PacLifeScrollRegion {
    <#
    .SYNOPSIS
        Gives the terminal back: resets the scroll region and wipes the pinned
        row. A no-op unless PacLife itself set the region — in inline mode row 1
        holds the user's own output and must not be touched.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Restores terminal state PacLife itself changed')]
    [CmdletBinding()]
    param()

    if (-not $script:ScrollRegionSet) { return }
    $script:ScrollRegionSet = $false
    $esc = [char]27
    try { $Host.UI.Write("${esc}7${esc}[r${esc}[1;1H${esc}[0m${esc}[K${esc}8") } catch { Write-Verbose "PacLife: terminal reset failed: $_" }
}
