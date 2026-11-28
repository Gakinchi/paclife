#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0' }

BeforeAll {
    $script:ModulePath = Join-Path $PSScriptRoot '../PacLife/PacLife.psd1'
    $script:FixtureDir = Join-Path $PSScriptRoot 'fixtures'
    Import-Module $script:ModulePath -Force

    # Keep the developer's real store/config/oh-my-posh theme out of the tests
    $script:SavedStore = $env:PACLIFE_STORE
    $script:SavedConfig = $env:PACLIFE_CONFIG
    $script:SavedPoshTheme = $env:POSH_THEME
    $script:NoConfigPath = Join-Path ([IO.Path]::GetTempPath()) 'paclife-test-config-does-not-exist.json'
    $env:PACLIFE_CONFIG = $script:NoConfigPath
    $env:POSH_THEME = $null

    function New-ThemeConfig {
        param([string]$ThemePath, [string]$Name = [guid]::NewGuid().ToString('N'))
        $path = Join-Path $TestDrive "config-$Name.json"
        @{ theme = $ThemePath } | ConvertTo-Json | Set-Content $path
        return $path
    }

    function New-StoreDir {
        param([string]$Fixture, [string]$Name = [guid]::NewGuid().ToString('N'))
        $dir = Join-Path $TestDrive "store-$Name"
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        if ($Fixture) {
            Copy-Item (Join-Path $script:FixtureDir $Fixture) (Join-Path $dir 'authprofiles_v2.json')
        }
        return $dir
    }
}

AfterAll {
    $env:PACLIFE_STORE = $script:SavedStore
    $env:PACLIFE_CONFIG = $script:SavedConfig
    $env:POSH_THEME = $script:SavedPoshTheme
    Remove-Module PacLife -Force -ErrorAction SilentlyContinue
}

Describe 'Get-PacContext' {

    It 'classifies a Production environment as Protected (Connected)' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'connected.json'
        $ctx = Get-PacContext
        $ctx.State | Should -Be 'Connected'
        $ctx.Identity | Should -Be 'maker@contoso.com'
        $ctx.IsServicePrincipal | Should -BeFalse
        $ctx.EnvironmentName | Should -Be 'Contoso Prod'
        $ctx.EnvironmentState | Should -Be 'Protected'
        $ctx.ProfileCount | Should -Be 2
        $ctx.ActiveProfileIndex | Should -Be 2
        $ctx.CloudName | Should -Be 'Public'
        $ctx.AuthKind | Should -Be 'UNIVERSAL'
    }

    It 'classifies a Sandbox environment as Safe' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'sandbox.json'
        (Get-PacContext).EnvironmentState | Should -Be 'Safe'
    }

    It 'lets protectedUrls patterns override the environment type' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'sandbox.json'
        $config = Join-Path $TestDrive 'protected-config.json'
        '{ "protectedUrls": ["*contoso-dev*"] }' | Set-Content $config
        $env:PACLIFE_CONFIG = $config
        try {
            (Get-PacContext).EnvironmentState | Should -Be 'Protected'
        } finally {
            $env:PACLIFE_CONFIG = $script:NoConfigPath
        }
    }

    It 'lets safeUrls patterns mute a type-based Protected' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'connected.json'
        $config = Join-Path $TestDrive 'safe-config.json'
        '{ "safeUrls": ["*contoso-prod*"] }' | Set-Content $config
        $env:PACLIFE_CONFIG = $config
        try {
            (Get-PacContext).EnvironmentState | Should -Be 'Safe'
        } finally {
            $env:PACLIFE_CONFIG = $script:NoConfigPath
        }
    }

    It 'reports NoEnvironment when authenticated without an org (logged in ≠ connected)' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'noenv.json'
        $ctx = Get-PacContext
        $ctx.State | Should -Be 'NoEnvironment'
        $ctx.Identity | Should -Be 'maker@contoso.com'
    }

    It 'reports NotLoggedIn when the store has no current profile' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'notloggedin.json'
        (Get-PacContext).State | Should -Be 'NotLoggedIn'
    }

    It 'reports NotInstalled when there is no auth store at all' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture $null
        (Get-PacContext).State | Should -Be 'NotInstalled'
    }

    It 'detects a service principal and maps sovereign clouds' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'spn-gcchigh.json'
        $ctx = Get-PacContext
        $ctx.IsServicePrincipal | Should -BeTrue
        $ctx.Identity | Should -Be '4f2a8c11-7b3d-4e6f-9a20-5c8e1b34d91c'
        $ctx.CloudName | Should -Be 'GCC High'
        $ctx.AuthKind | Should -Be 'ADMIN'
    }

    It 'derives context freshness as ExpiresOn minus ~1h' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'connected.json'
        $ctx = Get-PacContext
        $ctx.RefreshedAt | Should -Be ([datetimeoffset]'2026-06-10T12:00:00+00:00').AddHours(-1)
    }

    It 'invalidates the cache when the store file changes (mtime)' {
        $dir = New-StoreDir -Fixture 'connected.json'
        $env:PACLIFE_STORE = $dir
        (Get-PacContext).EnvironmentState | Should -Be 'Protected'

        $file = Join-Path $dir 'authprofiles_v2.json'
        Copy-Item (Join-Path $script:FixtureDir 'sandbox.json') $file -Force
        (Get-Item $file).LastWriteTimeUtc = (Get-Date).ToUniversalTime().AddMinutes(5)
        (Get-PacContext).EnvironmentState | Should -Be 'Safe'
    }

    It 'reads the pac CLI version from the newest version folder' {
        $dir = New-StoreDir -Fixture 'connected.json'
        New-Item -ItemType Directory -Path (Join-Path $dir 'Microsoft.PowerApps.CLI.1.2.3') | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $dir 'Microsoft.PowerApps.CLI.1.10.0') | Out-Null
        $env:PACLIFE_STORE = $dir
        (Get-PacContext).PacVersion | Should -Be ([version]'1.10.0')
    }
}

Describe 'Get-PacSolutionContext' {

    It 'finds a cdsproj by searching upward and reads the version from its manifest' {
        $root = Join-Path $TestDrive "sln-$([guid]::NewGuid().ToString('N'))"
        $child = Join-Path $root 'src/components'
        New-Item -ItemType Directory -Path $child -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $root 'src/Other') -Force | Out-Null
        Set-Content (Join-Path $root 'ContosoCore.cdsproj') '<Project />'
        Set-Content (Join-Path $root 'src/Other/Solution.xml') @'
<ImportExportXml><SolutionManifest><UniqueName>ContosoCore</UniqueName><Version>1.2.0.3</Version></SolutionManifest></ImportExportXml>
'@

        InModuleScope PacLife -Parameters @{ Path = $child } {
            $result = Get-PacSolutionContext -Path $Path
            $result.Name | Should -Be 'ContosoCore'
            $result.Version | Should -Be '1.2.0.3'
            $result.Kind | Should -Be 'Solution'
        }
    }

    It 'reads the UniqueName and Version from src/Other/Solution.xml' {
        $root = Join-Path $TestDrive "xml-$([guid]::NewGuid().ToString('N'))"
        New-Item -ItemType Directory -Path (Join-Path $root 'src/Other') -Force | Out-Null
        Set-Content (Join-Path $root 'src/Other/Solution.xml') @'
<ImportExportXml><SolutionManifest><UniqueName>FancySolution</UniqueName><Version>2.0.0.1</Version></SolutionManifest></ImportExportXml>
'@

        InModuleScope PacLife -Parameters @{ Path = $root } {
            $result = Get-PacSolutionContext -Path $Path
            $result.Name | Should -Be 'FancySolution'
            $result.Version | Should -Be '2.0.0.1'
        }
    }

    It 'returns $null when nothing solution-like is found' {
        $root = Join-Path $TestDrive "empty-$([guid]::NewGuid().ToString('N'))"
        New-Item -ItemType Directory -Path $root -Force | Out-Null

        InModuleScope PacLife -Parameters @{ Path = $root } {
            Get-PacSolutionContext -Path $Path | Should -BeNullOrEmpty
        }
    }
}

Describe 'Format-PacLifeSegments' {

    BeforeEach {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'connected.json'
    }

    It 'states the cause in plain words for a Production environment' {
        $ctx = Get-PacContext
        InModuleScope PacLife -Parameters @{ Ctx = $ctx } {
            Format-PacLifeSegments -Context $Ctx -Width 200 | Should -Match '⚠ Production'
        }
    }

    It 'hides the auth kind segment for modern UNIVERSAL profiles' {
        $ctx = Get-PacContext
        InModuleScope PacLife -Parameters @{ Ctx = $ctx } {
            Format-PacLifeSegments -Context $Ctx -Width 200 | Should -Not -Match 'UNIVERSAL'
        }
    }

    It 'hides the constant Public cloud but keeps the geo' {
        $ctx = Get-PacContext
        InModuleScope PacLife -Parameters @{ Ctx = $ctx } {
            $line = Format-PacLifeSegments -Context $Ctx -Width 200
            $line | Should -Not -Match 'Public'
            $line | Should -Match 'EMEA'
        }
    }

    It 'renders the solution segment with its version' {
        $root = Join-Path $TestDrive "fmt-sln-$([guid]::NewGuid().ToString('N'))"
        New-Item -ItemType Directory -Path (Join-Path $root 'src/Other') -Force | Out-Null
        Set-Content (Join-Path $root 'src/Other/Solution.xml') @'
<ImportExportXml><SolutionManifest><UniqueName>ContosoCore</UniqueName><Version>1.2.0.3</Version></SolutionManifest></ImportExportXml>
'@
        InModuleScope PacLife -Parameters @{ Root = $root } {
            $ctx = Get-PacContext
            $ctx.Solution = Get-PacSolutionContext -Path $Root
            $line = Format-PacLifeSegments -Context $ctx -Width 200
            $line | Should -Match 'sln ContosoCore 1\.2\.0\.3'
        }
    }

    It 'trims wide (CJK) text by cells, neither overflowing nor over-trimming' {
        # Width 30 forces the lone surviving env segment (42 cells) through the
        # trimmer — char-based trimming would over-cut to ~13 cells.
        $ctx = Get-PacContext
        $ctx.EnvironmentName = '環境環境環境環境環境環境環境環境環境環境'   # 20 chars = 40 cells
        InModuleScope PacLife -Parameters @{ Ctx = $ctx } {
            $line = Format-PacLifeSegments -Context $Ctx -Width 30
            $visible = $line -replace "`e\[[0-9;]*m", ''
            $width = Get-PacLifeVisibleWidth $visible
            $width | Should -BeLessOrEqual 30
            $width | Should -BeGreaterThan 24   # cell-correct trim: close to budget
        }
    }

    It 'states the profile count in plain words, without the cryptic index' {
        $ctx = Get-PacContext
        InModuleScope PacLife -Parameters @{ Ctx = $ctx } {
            $line = Format-PacLifeSegments -Context $Ctx -Width 200
            $line | Should -Match '2 profiles'
            $line | Should -Not -Match '#\d'
        }
    }

    It 'shows the auth kind segment for legacy non-UNIVERSAL profiles' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'spn-gcchigh.json'
        $ctx = Get-PacContext
        InModuleScope PacLife -Parameters @{ Ctx = $ctx } {
            Format-PacLifeSegments -Context $Ctx -Width 200 | Should -Match 'ADMIN'
        }
    }

    It 'says Default Environment for a protected default-type environment' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'default-env.json'
        $ctx = Get-PacContext
        InModuleScope PacLife -Parameters @{ Ctx = $ctx } {
            Format-PacLifeSegments -Context $Ctx -Width 200 | Should -Match '⚠ Default Environment'
        }
    }

    It 'says Protected when a protectedUrls rule (not the type) triggered the warning' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'sandbox.json'
        $config = Join-Path $TestDrive 'reason-config.json'
        '{ "protectedUrls": ["*contoso-dev*"] }' | Set-Content $config
        $env:PACLIFE_CONFIG = $config
        try {
            $ctx = Get-PacContext
            InModuleScope PacLife -Parameters @{ Ctx = $ctx } {
                Format-PacLifeSegments -Context $Ctx -Width 200 | Should -Match '⚠ Protected'
            }
        } finally {
            $env:PACLIFE_CONFIG = $script:NoConfigPath
        }
    }

    It 'emits no escape sequences when NO_COLOR is set' {
        $ctx = Get-PacContext
        $env:NO_COLOR = '1'
        try {
            InModuleScope PacLife -Parameters @{ Ctx = $ctx } {
                Format-PacLifeSegments -Context $Ctx -Width 200 | Should -Not -Match "`e"
            }
        } finally {
            Remove-Item Env:NO_COLOR -ErrorAction SilentlyContinue
        }
    }

    It 'fits within a narrow terminal by dropping low-priority segments' {
        $ctx = Get-PacContext
        InModuleScope PacLife -Parameters @{ Ctx = $ctx } {
            $line = Format-PacLifeSegments -Context $Ctx -Width 60
            $visible = $line -replace "`e\[[0-9;]*m", ''
            (Get-PacLifeVisibleWidth $visible) | Should -BeLessOrEqual 60
            $line | Should -Not -Match '⚠ Production'   # swapped to the short ⚠ form
        }
    }

    It 'renders the SPN identity distinctly' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'spn-gcchigh.json'
        $ctx = Get-PacContext
        InModuleScope PacLife -Parameters @{ Ctx = $ctx } {
            $line = Format-PacLifeSegments -Context $Ctx -Width 200
            $line | Should -Match 'SPN'
            $line | Should -Match 'GCC HIGH'
        }
    }
}

Describe 'Get-PacLifeStatusLine' {

    It 'emits a single colored line for a connected context' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'connected.json'
        $line = Get-PacLifeStatusLine -Width 200
        $line | Should -BeOfType [string]
        $line | Should -Match '⚡'
        $line | Should -Match 'Contoso Prod'
        $line | Should -Not -Match "`n"   # one line only — it rides the agent's statusline
    }

    It 'fits the requested width by dropping low-priority segments' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'connected.json'
        $line = Get-PacLifeStatusLine -Width 60
        $visible = $line -replace "`e\[[0-9;]*m", ''
        InModuleScope PacLife -Parameters @{ Visible = $visible } {
            (Get-PacLifeVisibleWidth $Visible) | Should -BeLessOrEqual 60
        }
    }

    It 'falls back to $env:COLUMNS when no width is given' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'connected.json'
        $env:COLUMNS = '60'
        try {
            $line = Get-PacLifeStatusLine
            $visible = $line -replace "`e\[[0-9;]*m", ''
            InModuleScope PacLife -Parameters @{ Visible = $visible } {
                (Get-PacLifeVisibleWidth $Visible) | Should -BeLessOrEqual 60
            }
        } finally {
            Remove-Item Env:COLUMNS -ErrorAction SilentlyContinue
        }
    }

    It 'emits no escape sequences when NO_COLOR is set' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'connected.json'
        $env:NO_COLOR = '1'
        try {
            Get-PacLifeStatusLine -Width 200 | Should -Not -Match "`e"
        } finally {
            Remove-Item Env:NO_COLOR -ErrorAction SilentlyContinue
        }
    }

    It 'never throws when pac is not installed' {
        $env:PACLIFE_STORE = New-StoreDir -Fixture $null
        Get-PacLifeStatusLine -Width 200 | Should -Match 'pac CLI not found'
    }
}

Describe 'Theme matching (oh-my-posh)' {

    BeforeEach {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'connected.json'
    }

    AfterEach {
        $env:PACLIFE_CONFIG = $script:NoConfigPath
        $env:POSH_THEME = $null
    }

    It 'adopts colors, diamond shape and hue-harvested semantics from a diamond theme' {
        $env:PACLIFE_CONFIG = New-ThemeConfig -ThemePath (Join-Path $script:FixtureDir 'atomic-like.omp.json')
        InModuleScope PacLife {
            $theme = Get-PacLifeTheme
            $theme.JoinStyle | Should -Be 'diamond'
            $theme.Roles.EnvProtected.Bg | Should -Be '#ef5350'   # the theme's own red
            $theme.Roles.EnvUnknown.Bg | Should -Be '#fffb38'     # the theme's own yellow
            $theme.Roles.EnvSafe.Bg | Should -Be '#008700'        # no green in theme → builtin fallback
            $theme.Roles.Brand.Bg | Should -Be '#0077c2'          # first saturated pair
        }
    }

    It 'renders truecolor SGR with the theme red on a protected environment' {
        $env:PACLIFE_CONFIG = New-ThemeConfig -ThemePath (Join-Path $script:FixtureDir 'atomic-like.omp.json')
        $ctx = Get-PacContext
        InModuleScope PacLife -Parameters @{ Ctx = $ctx } {
            $line = Format-PacLifeSegments -Context $Ctx -Width 200
            $line | Should -Match '48;2;239;83;80'   # #ef5350 as 24-bit background
        }
    }

    It 'adopts the powerline symbol and resolves p: palette references' {
        $env:PACLIFE_CONFIG = New-ThemeConfig -ThemePath (Join-Path $script:FixtureDir 'powerline-like.omp.json')
        InModuleScope PacLife {
            $theme = Get-PacLifeTheme
            $theme.JoinStyle | Should -Be 'powerline'
            $theme.Separator | Should -Be ([string][char]0xE0B4)
            $theme.Roles.EnvSafe.Bg | Should -Be '#15803d'        # p:green resolved + hue-harvested
            $theme.Roles.Brand.Bg | Should -Be '#1e3a8a'          # p:blue resolved
        }
    }

    It 'ignores POSH_THEME when theme is builtin' {
        $env:POSH_THEME = Join-Path $script:FixtureDir 'atomic-like.omp.json'
        $config = Join-Path $TestDrive 'builtin-config.json'
        '{ "theme": "builtin" }' | Set-Content $config
        $env:PACLIFE_CONFIG = $config
        InModuleScope PacLife {
            (Get-PacLifeTheme).Source | Should -Be 'builtin'
        }
    }

    It 'falls back to builtin for a broken or non-JSON theme file' {
        $broken = Join-Path $TestDrive 'broken.omp.json'
        'this is not json {{{' | Set-Content $broken
        $env:PACLIFE_CONFIG = New-ThemeConfig -ThemePath $broken
        InModuleScope PacLife {
            (Get-PacLifeTheme).Source | Should -Be 'builtin'
        }
    }

    It 'honors the legacy icons=ascii setting as plain style' {
        $config = Join-Path $TestDrive 'legacy-config.json'
        '{ "theme": "builtin", "icons": "ascii" }' | Set-Content $config
        $env:PACLIFE_CONFIG = $config
        InModuleScope PacLife {
            (Get-PacLifeTheme).JoinStyle | Should -Be 'plain'
        }
    }
}

Describe 'Statusline modes' {

    BeforeAll {
        # DECSTBM (ESC [ top ; bottom r): the scroll region that pins a row and,
        # as its price, makes the terminal discard scrollback
        $script:ScrollRegionPattern = "`e\[\d*;?\d*r"
        $script:SavedPrompt = $function:global:prompt
        $script:SavedForceVt = $env:PACLIFE_FORCE_VT
    }

    BeforeEach {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'connected.json'
        $env:PACLIFE_FORCE_VT = '1'   # CI has redirected output
        $function:global:prompt = { 'ORIG> ' }
    }

    AfterEach {
        Disable-PacLife -Session
        $function:global:prompt = $script:SavedPrompt
        $env:PACLIFE_FORCE_VT = $script:SavedForceVt
        $env:PACLIFE_CONFIG = $script:NoConfigPath
    }

    It 'defaults to inline, and treats unknown mode values as inline' {
        InModuleScope PacLife { Get-PacLifeMode | Should -Be 'inline' }

        $config = Join-Path $TestDrive 'mode-typo.json'
        '{ "mode": "pined" }' | Set-Content $config
        $env:PACLIFE_CONFIG = $config
        InModuleScope PacLife { Get-PacLifeMode | Should -Be 'inline' }
    }

    It 'reads mode = pinned from the config' {
        $config = Join-Path $TestDrive 'mode-pinned.json'
        '{ "mode": "pinned" }' | Set-Content $config
        $env:PACLIFE_CONFIG = $config
        InModuleScope PacLife { Get-PacLifeMode | Should -Be 'pinned' }
    }

    It 'inline: puts the statusline on its own line above the wrapped prompt' {
        Enable-PacLife -Session
        $text = prompt
        $lines = $text -split "`n"
        $lines.Count | Should -Be 2
        $lines[0] | Should -Match 'Contoso Prod'
        $lines[1] | Should -Be 'ORIG> '
    }

    It 'inline: never sets a scroll region, so scrollback survives' {
        Enable-PacLife -Session
        prompt | Should -Not -Match $script:ScrollRegionPattern
        InModuleScope PacLife { $script:ScrollRegionSet | Should -BeFalse }
    }

    It 'inline: keeps a multi-line wrapped prompt intact below the statusline' {
        $function:global:prompt = { "line one`nline two> " }
        Enable-PacLife -Session
        $lines = (prompt) -split "`n"
        $lines.Count | Should -Be 3
        $lines[1] | Should -Be 'line one'
        $lines[2] | Should -Be 'line two> '
    }

    It 'lets the wrapped prompt see the last command status ($?)' {
        # oh-my-posh/starship read $? on entry; a wrapper that runs anything
        # before them would always report success
        $function:global:prompt = { "status=$?> " }
        Enable-PacLife -Session
        $failed = & {
            Get-Item -LiteralPath (Join-Path $TestDrive 'does-not-exist') -ErrorAction SilentlyContinue
            prompt
        }
        $failed | Should -Match 'status=False> $'
    }

    It 'restores the original prompt on disable' {
        Enable-PacLife -Session
        Disable-PacLife -Session
        prompt | Should -Be 'ORIG> '
    }

    It 'leaves a prompt that replaced the wrapper alone on disable' {
        Enable-PacLife -Session
        $function:global:prompt = { 'NEWER> ' }
        Disable-PacLife -Session
        prompt | Should -Be 'NEWER> '
    }
}

Describe 'Pane mode' {

    BeforeAll {
        $script:SavedPrompt = $function:global:prompt
        $script:SavedForceVt = $env:PACLIFE_FORCE_VT
        $script:SavedWtSession = $env:WT_SESSION
        $script:SavedTermProgram = $env:TERM_PROGRAM
        $script:PaneConfig = Join-Path $TestDrive 'mode-pane.json'
        '{ "mode": "pane" }' | Set-Content $script:PaneConfig
    }

    BeforeEach {
        $env:PACLIFE_STORE = New-StoreDir -Fixture 'connected.json'
        $env:PACLIFE_CONFIG = $script:PaneConfig
        $env:PACLIFE_FORCE_VT = '1'
        $env:WT_SESSION = 'test-session'
        $env:TERM_PROGRAM = $null
        $function:global:prompt = { 'ORIG> ' }
        # never open a real pane from the test run
        Mock -ModuleName PacLife Start-PacLifePane { $false }
    }

    AfterEach {
        Disable-PacLife -Session
        $function:global:prompt = $script:SavedPrompt
        $env:PACLIFE_FORCE_VT = $script:SavedForceVt
        $env:WT_SESSION = $script:SavedWtSession
        $env:TERM_PROGRAM = $script:SavedTermProgram
        $env:PACLIFE_CONFIG = $script:NoConfigPath
    }

    It 'is pane inside Windows Terminal' {
        InModuleScope PacLife { Get-PacLifeMode | Should -Be 'pane' }
    }

    It 'falls back to inline outside Windows Terminal' {
        $env:WT_SESSION = $null
        InModuleScope PacLife { Get-PacLifeMode | Should -Be 'inline' }
    }

    It 'falls back to inline in the VS Code terminal, which inherits WT_SESSION' {
        $env:TERM_PROGRAM = 'vscode'
        InModuleScope PacLife { Get-PacLifeMode | Should -Be 'inline' }
    }

    It 'tries the smallest pane first, and the remembered height before anything larger' {
        InModuleScope PacLife {
            $fresh = @(Get-PacLifePaneRowCandidates)
            $fresh[0] | Should -Be 1.5
            ($fresh | Sort-Object) | Should -Be $fresh

            $again = @(Get-PacLifePaneRowCandidates -Remembered 3)
            $again[0] | Should -Be 3
            $again | Should -Not -Contain 2.5
            $again | Should -Contain 3.5
        }
    }

    It 'shows the inline line when Windows Terminal refuses the pane, and asks only once' {
        Enable-PacLife -Session
        $lines = (prompt) -split "`n"
        $null = prompt
        $lines.Count | Should -Be 2
        $lines[0] | Should -Match 'Contoso Prod'
        Should -Invoke -ModuleName PacLife Start-PacLifePane -Times 1 -Exactly
    }
}

Describe 'Profile block' {

    It 'is idempotent: enabling twice leaves a single block' {
        $profilePath = Join-Path $TestDrive 'profile.ps1'
        Set-Content $profilePath '# my existing profile'

        # platform-neutral fake module path (a literal 'C:\...' makes Join-Path
        # throw DriveNotFoundException on Linux CI)
        $moduleBase = Join-Path $TestDrive 'fake-module'
        InModuleScope PacLife -Parameters @{ Path = $profilePath; ModuleBase = $moduleBase } {
            Add-PacLifeProfileBlock -Path $Path -ModuleBase $ModuleBase
            Add-PacLifeProfileBlock -Path $Path -ModuleBase $ModuleBase
        }
        $content = Get-Content $profilePath -Raw
        ([regex]::Matches($content, '# >>> PacLife >>>')).Count | Should -Be 1
        $content | Should -Match '# my existing profile'
    }

    It 'does not join surrounding lines when removing a block in the middle of the profile' {
        $profilePath = Join-Path $TestDrive 'profile3.ps1'

        InModuleScope PacLife -Parameters @{ Path = $profilePath } {
            Set-Content $Path "function Foo { 1 }`r`n# >>> PacLife >>>`r`nImport-Module x`r`n# <<< PacLife <<<`r`nWrite-Host 'after'"
            Remove-PacLifeProfileBlock -Path $Path
        }
        $lines = @(Get-Content $profilePath)
        $lines | Should -Contain "function Foo { 1 }"
        $lines | Should -Contain "Write-Host 'after'"
        $lines | Should -Not -Contain "function Foo { 1 }Write-Host 'after'"
    }

    It 'removes the block and preserves the rest of the profile' {
        $profilePath = Join-Path $TestDrive 'profile2.ps1'
        Set-Content $profilePath '# keep me'

        $moduleBase = Join-Path $TestDrive 'fake-module'
        InModuleScope PacLife -Parameters @{ Path = $profilePath; ModuleBase = $moduleBase } {
            Add-PacLifeProfileBlock -Path $Path -ModuleBase $ModuleBase
            Remove-PacLifeProfileBlock -Path $Path
        }
        $content = Get-Content $profilePath -Raw
        $content | Should -Not -Match 'PacLife'
        $content | Should -Match '# keep me'
    }
}
