# Pane mode: the statusline lives in its own small Windows Terminal pane above
# the shell. Two programs, two surfaces: the pane stays in view while the shell
# below is an ordinary terminal with no scroll region, so scrollback works.
#
# The shell and the pane talk through one small file: the shell writes its
# working directory there (the solution segment depends on it), and the pane
# lives exactly as long as that file and the shell do.

function Test-PacLifePaneSupport {
    # WT_SESSION is inherited by terminals started from Windows Terminal; the
    # VS Code terminal is the common one, and `wt -w 0` from there would split
    # some unrelated Windows Terminal window.
    [CmdletBinding()]
    param()

    [bool]$env:WT_SESSION -and $env:TERM_PROGRAM -ne 'vscode'
}

function Get-PacLifePaneRowCandidates {
    <#
    .SYNOPSIS
        Pane heights to try, in rows, smallest first. Windows Terminal silently
        refuses a split that leaves a pane under its minimum size, and that
        minimum depends on font, padding and display scaling — so the smallest
        height that works is found by trying, and remembered for next time.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the list of candidates')]
    [CmdletBinding()]
    param(
        [double]$Remembered = 0
    )

    $candidates = 1.5, 2, 2.5, 3, 3.5, 4, 5
    if ($Remembered -gt 0) { $candidates = @($Remembered) + @($candidates | Where-Object { $_ -gt $Remembered }) }
    $candidates
}

function Start-PacLifePane {
    <#
    .SYNOPSIS
        Splits the current Windows Terminal pane and puts the statusline pane on
        top. Returns $true when the pane is up.
    .NOTES
        wt can only split downwards, and swap-pane swaps contents but not sizes.
        So the NEW pane gets almost all the height (it lands in the big bottom
        slot), is then swapped up into the small top slot, and focus goes back
        to the shell.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Opens a pane that Stop-PacLifePane closes')]
    [CmdletBinding()]
    param()

    $height = [Console]::WindowHeight
    $cwdFile = Join-Path ([IO.Path]::GetTempPath()) "paclife-pane-$PID.txt"
    $rowsFile = Join-Path ([IO.Path]::GetTempPath()) 'paclife-pane-rows.txt'
    $remembered = 0.0
    if (Test-Path -LiteralPath $rowsFile) {
        $null = [double]::TryParse((Get-Content -LiteralPath $rowsFile -Raw), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$remembered)
    }

    Set-Content -LiteralPath $cwdFile -Value (Get-Location -PSProvider FileSystem).ProviderPath -NoNewline

    # -EncodedCommand: wt treats every ';' in its arguments as a command separator
    $manifest = (Join-Path $ExecutionContext.SessionState.Module.ModuleBase 'PacLife.psd1').Replace("'", "''")
    $command = "Import-Module '$manifest'; & (Get-Module PacLife) { Watch-PacLifePane -ParentPid $PID -CwdFile '$($cwdFile.Replace("'", "''"))' }"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    $shell = (Get-Process -Id $PID).Path

    foreach ($rows in (Get-PacLifePaneRowCandidates -Remembered $remembered)) {
        if ($rows -ge $height - 2) { break }
        $size = (1 - $rows / $height).ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)
        & wt.exe -w 0 split-pane --horizontal --size $size --title PacLife $shell -NoProfile -NoLogo -EncodedCommand $encoded

        # An accepted split shrinks this shell's pane at once; a refused one changes nothing.
        if (-not (Wait-PacLifeHeightChange -From $height)) { continue }

        $squeezed = [Console]::WindowHeight
        & wt.exe -w 0 swap-pane up ';' move-focus down
        $null = Wait-PacLifeHeightChange -From $squeezed   # back to (almost) full height before the prompt draws
        Set-Content -LiteralPath $rowsFile -Value $rows.ToString([Globalization.CultureInfo]::InvariantCulture) -NoNewline
        $script:PaneCwdFile = $cwdFile
        return $true
    }

    Remove-Item -LiteralPath $cwdFile -ErrorAction SilentlyContinue
    Write-Verbose 'PacLife: Windows Terminal refused every pane size — falling back to inline.'
    return $false
}

function Wait-PacLifeHeightChange {
    # $true as soon as this shell's pane height differs from -From, $false after a second
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [int]$From
    )

    $deadline = [DateTime]::UtcNow.AddSeconds(1)
    while ([DateTime]::UtcNow -lt $deadline) {
        if ([Console]::WindowHeight -ne $From) { return $true }
        Start-Sleep -Milliseconds 20
    }
    return $false
}

function Update-PacLifePane {
    <#
    .SYNOPSIS
        Called on every prompt in pane mode: starts the pane the first time and
        reports the shell's working directory when it changed. Returns $false
        when there is no pane, so the caller can fall back to inline.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes the one-line state file the pane reads')]
    [CmdletBinding()]
    param()

    if (-not $script:PaneCwdFile) {
        if ($script:PaneUnavailable) { return $false }
        if (-not (Start-PacLifePane)) { $script:PaneUnavailable = $true; return $false }
        $script:PaneCwd = $null
    }

    $cwd = (Get-Location -PSProvider FileSystem).ProviderPath
    if ($cwd -ne $script:PaneCwd) {
        $script:PaneCwd = $cwd
        Set-Content -LiteralPath $script:PaneCwdFile -Value $cwd -NoNewline
    }
    return $true
}

function Stop-PacLifePane {
    # Removing the file is the signal: the pane notices within a tick and closes.
    # A no-op when this shell has no pane.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Closes the pane PacLife itself opened')]
    [CmdletBinding()]
    param()

    $script:PaneUnavailable = $false
    if (-not $script:PaneCwdFile) { return }
    Remove-Item -LiteralPath $script:PaneCwdFile -ErrorAction SilentlyContinue
    $script:PaneCwdFile = $null
}

function Watch-PacLifePane {
    <#
    .SYNOPSIS
        Runs INSIDE the statusline pane: draws the statusline and redraws it when
        it changes (pac's auth store, the config, the shell's directory, the pane
        size). Returns — which closes the pane — when the shell is gone or has
        removed the state file.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [int]$ParentPid,
        [Parameter(Mandatory)] [string]$CwdFile
    )

    $esc = [char]27
    $Host.UI.RawUI.WindowTitle = 'PacLife'
    $Host.UI.Write("$esc[?25l")   # hide the cursor: nothing is typed here

    $shown = $null
    while ((Test-Path -LiteralPath $CwdFile) -and (Get-Process -Id $ParentPid -ErrorAction SilentlyContinue)) {
        # follow the shell's directory so the solution segment is right
        $cwd = Get-Content -LiteralPath $CwdFile -Raw -ErrorAction SilentlyContinue
        if ($cwd -and $cwd -ne $PWD.ProviderPath -and (Test-Path -LiteralPath $cwd -PathType Container)) {
            Set-Location -LiteralPath $cwd
        }

        $size = $Host.UI.RawUI.WindowSize
        $line = Format-PacLifeSegments -Context (Get-PacContext) -Width $size.Width
        $frame = "$($size.Width)x$($size.Height)|$line"
        if ($frame -ne $shown) {
            # On the LAST row, so the text sits right above the divider. Windows
            # Terminal will not make the pane a single row high; the spare space
            # is better spent under the tab bar than between text and divider.
            $Host.UI.Write("$esc[2J$esc[$($size.Height);1H$line$esc[0m")
            $shown = $frame
        }
        Start-Sleep -Milliseconds 500
    }

    # The pane is the last one alive when the shell just exits, so it cleans up.
    Remove-Item -LiteralPath $CwdFile -ErrorAction SilentlyContinue
}
