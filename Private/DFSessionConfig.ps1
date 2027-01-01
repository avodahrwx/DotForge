#Requires -Version 7.2

# The session's configuration: the hashtable passed to Start-DFSession -Config,
# stored here once and read only through Get-DFConfig. Nothing reads a global
# $DFConfig. Before Start-DFSession runs (e.g. a script importing DotForge only
# for its helpers), every read returns its default.
$script:DFSessionConfig = @{}

# Every key DotForge or a companion reads. tests/DFSessionConfig.Tests.ps1 fails
# when code reads a key that is missing here. Value: a one-line description.
$script:DFConfigKeys = [ordered]@{
    Tools              = 'Tools and +groups to configure (Start-DFSession)'
    ExcludeTools       = 'Tools and +groups removed from Tools'
    Defaults           = 'Role -> preferred tool'
    SigningKey         = 'The key that signs your commits, for the commit-signing role: a GPG key id, or the path of a public SSH key'
    Theme              = 'Shared theme name'
    SkipSetup          = 'Tools whose one-time setup never runs'
    ExistingData       = 'Tool (or ''*'') -> what Install-DFTool does with data the tool already has: Ask, Follow, KeepXdg or Skip'
    DesktopConfig      = 'Whether Install-DFTool writes the variables and Path folders desktop apps need to the Windows user environment (default $true)'
    RepairAtStart      = 'Whether a new shell puts back what an update made outside DotForge broke, after the prompt appears (default $true)'
    SkipConflictCheck  = 'Skip the coreutils shadowing check'
    Commands           = 'Command name -> the tool that gets it, powershell or dotforge'
    ShimsPath          = 'Folder New-DFShim writes to'
    InstallVia          = 'Tool -> source to install it from (beats everything, including IncludeSources and ExcludeSources)'
    InstallOrder        = 'Preferred source order for Install-DFTool (ordering only)'
    IncludeSources      = 'The only sources Install-DFTool uses, registries included (unless InstallVia names another)'
    ExcludeSources      = 'Sources Install-DFTool never uses (unless InstallVia names one)'
    NerdFont           = 'Icons: $true on, $false off; unset detects an installed Nerd Font (Windows)'
    ShowBanner         = 'Show the startup banner (fastfetch, drive health, public IP)'
    BannerLineDelay    = 'Milliseconds between banner lines; 0 prints at once'
    BannerWait         = 'Longest wait, in ms, for an unfinished banner part'
    BannerClear        = 'Clear the screen before the banner; $false keeps scrollback'
    BatTheme           = 'bat theme'
    DeltaTheme         = 'delta theme'
    EzaTheme           = 'eza theme (dates, sizes, permissions)'
    FzfTheme           = 'fzf theme'
    GlowTheme          = 'glow theme'
    HerdrTheme         = 'herdr theme'
    PsmuxTheme         = 'psmux theme'
    TmuxTheme          = 'tmux theme'
    ZellijTheme        = 'zellij theme'
    LsdTheme           = 'lsd theme (dates, sizes, permissions)'
    GumTheme           = 'gum theme (GUM_* colors)'
    MdcatTheme         = 'mdcat theme'
    MdvTheme           = 'mdv theme'
    MoorTheme          = 'moor theme'
    OvTheme            = 'ov theme (passed with --config unless you have your own ov config)'
    SkimTheme          = 'skim theme'
    DirectoryJumpMinScore = 'lowest zoxide score Alt+C lists (default 3)'
    DirectoryJumpRanked = 'most ranked (zoxide) folders Alt+C lists (default 10)'
    DirectoryJumpDepth = 'how deep Alt+C scans below the current folder (default 6)'
    BrootTheme         = 'broot skin (a catppuccin flavor, or a skin file of your own)'
    StarshipTheme      = 'starship palette (a catppuccin flavor; applied to a copy of your starship.toml)'
    ClaudeTheme        = 'Claude Code theme (a catppuccin flavor through the claude-themes plugin, custom:<plugin>:<theme>, or one of Claude''s own)'
    OhMyPoshTheme      = 'oh-my-posh theme (a catppuccin flavor; used when you have no config of your own)'
    ProcsTheme         = 'procs color theme (dark or light, from Theme)'
    BtopTheme          = 'btop catppuccin flavor named in the setup note (btop.conf is yours)'
    DufTheme           = 'duf theme (dark or light, from Theme)'
    BottomTheme        = 'bottom built-in theme (default, default-light, gruvbox, nord, ...; from Theme)'
    PecoTheme          = 'peco theme (seeded into its config.json once)'
    TelevisionTheme    = 'television theme (seeded into its config.toml once; edit ui.theme there to change it)'
    TealdeerTheme      = 'tealdeer colors (seeded into its config.toml once)'
    TlrcTheme          = 'tlrc colors (seeded into its config.toml once)'
    VividTheme         = 'vivid (LS_COLORS) theme'
    PSReadLineTheme    = 'PSReadLine theme'
    PSReadLineEditMode = 'PSReadLine edit mode'
    DotenvSafeMode     = 'ps-dotenv safe mode'
    DotenvApprovedDirs = 'Folders ps-dotenv may load .env files from'
}

# Keys that existed before and what replaced them: a text, or a script that makes one from the old value.
$script:DFRemovedConfigKeys = @{
    PackageManagerOrder = 'use InstallOrder (sources, ordering only) and ExcludeSources'
    SkipTools      = 'list the tools you want in Tools, and unwanted members of a +group in ExcludeTools'
    IgnoreConflicts = { param($Value) "use Commands = @{ $(@($Value | ForEach-Object { "$_ = 'coreutils'" }) -join '; ') }" }
    CompletionMode = "set Defaults['tab-completion'] = 'inshellisense' to use inshellisense"
}

function Get-DFRemovedSettingText {
    <#
    .SYNOPSIS
        For a setting that was removed: that it was, and what to use now.
    .PARAMETER Key
        The setting.
    .PARAMETER Value
        Its value in the config.
    .OUTPUTS
        System.String; nothing for a setting that never was one.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Key, [AllowNull()][object]$Value)
    if (-not $script:DFRemovedConfigKeys.ContainsKey($Key)) { return }
    $instead = $script:DFRemovedConfigKeys[$Key]
    if ($instead -is [scriptblock]) { $instead = & $instead $Value }
    "'$Key' was removed — $instead"
}

function Set-DFSessionConfig {
    <#
    .SYNOPSIS
        Validates a configuration hashtable and stores a copy as the session's configuration.
    .DESCRIPTION
        Called by Start-DFSession. An unknown key warns, suggesting the known
        key it most likely misspells; a key that was removed warns with what
        replaced it. Warnings never stop the session. The stored copy is
        shallow: later changes to the caller's hashtable don't affect it.
    .PARAMETER Config
        The configuration passed to Start-DFSession -Config.
    .PARAMETER FromFile
        It came from the config file, so Sync-DFTool reads that file again.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config, [switch]$FromFile)
    $known = [string[]]$script:DFConfigKeys.Keys
    foreach ($key in $Config.Keys) {
        if ($script:DFConfigKeys.Contains($key)) { continue }
        $removed = Get-DFRemovedSettingText -Key $key -Value $Config[$key]
        if ($removed) { Write-Warning "DotForge: config key $removed."; continue }
        $suggestion = Get-DFFieldSuggestion -Name $key -Known $known
        $hint = if ($suggestion) { " — did you mean '$suggestion'?" } else { ' (ignored)' }
        Write-Warning "DotForge: unknown config key '$key'$hint"
    }
    $script:DFSessionConfig = Copy-DFConfigValue $Config
    # Everything that reads Defaults expects a table. Get-DFConfigProblem still says what was wrong with it.
    $defaults = $script:DFSessionConfig['Defaults']
    $script:DFDefaultsMistake = $null -ne $defaults -and $defaults -isnot [System.Collections.IDictionary]
    if ($script:DFDefaultsMistake) {
        $script:DFSessionConfig.Remove('Defaults')
        Write-Warning "DotForge: $script:DFDefaultsText. It's ignored."
    }
    $script:DFConfigProblem = $null
    $script:DFConfigMistake = $null
    Set-DFConfigOrigin -FromFile:$FromFile
}

function Set-DFConfigOrigin {
    <#
    .SYNOPSIS
        Notes that Start-DFSession ran, and where its settings came from, usable or not.
    .PARAMETER FromFile
        The config file. Without it: Start-DFSession -Config.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param([switch]$FromFile)
    $script:DFSessionConfigured = $true
    $script:DFConfigFromFile = [bool]$FromFile
}

function Get-DFConfigFilePath {
    <#
    .SYNOPSIS
        Returns the path of the config file Start-DFSession reads without -Config.
    .DESCRIPTION
        $XDG_CONFIG_HOME/dotforge/config.psd1 (~/.config/dotforge/config.psd1
        when XDG_CONFIG_HOME is unset). The file needn't exist.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    param()
    ConvertTo-DFPath (Join-Path (Get-DFXdgPath Config) 'dotforge' 'config.psd1')
}

function New-DFConfigProblem {
    <#
    .SYNOPSIS
        One mistake in the configuration.
    .PARAMETER Kind
        NoFile, Unreadable, Tools (not a list of names, or misspelled), Name (an unknown tool or group) or Setting.
    .PARAMETER Text
        What is wrong.
    .PARAMETER Fix
        What to do about it. Only for the ones that stop a load.
    .PARAMETER Where
        The file and line, or what was passed.
    .OUTPUTS
        pscustomobject: Kind; Text; Fix; Where.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Kind, [Parameter(Mandatory)][string]$Text, [string]$Fix, [string]$Where)
    [pscustomobject]@{ Kind = $Kind; Text = $Text; Fix = $Fix; Where = $Where }
}

function Read-DFConfigFile {
    <#
    .SYNOPSIS
        Reads the config file, or says what keeps it from being read.
    .DESCRIPTION
        The file is a PowerShell data file (Import-PowerShellDataFile): the same
        keys as Start-DFSession -Config, comments allowed, no code. Never
        throws: a mistake in it must not stop a shell from starting.
    .OUTPUTS
        pscustomobject: Config (System.Collections.Hashtable); Problem (New-DFConfigProblem's result). One of them is $null.
    #>
    [CmdletBinding()]
    param()
    $path = Get-DFConfigFilePath
    $shown = Format-DFHomePath $path
    $problem = $null
    $config = $null
    if (-not [IO.File]::Exists($path)) {
        $problem = New-DFConfigProblem -Kind NoFile -Text "there is no config file at $shown" -Fix "Make $shown with the tools you want, for example: @{ Tools = @('+core', '+manual') }" -Where $shown
    } else {
        try { $config = Import-PowerShellDataFile -LiteralPath $path -ErrorAction Stop }
        catch {
            # The parser says on which line; the error above it only that something is wrong.
            $mistakes = $null
            $why = ($_.Exception.Message -split "`r?`n")[0]
            $fix = 'Correct the file'
            try {
                $content = [IO.File]::ReadAllText($path)
                $null = [System.Management.Automation.Language.Parser]::ParseInput($content, [ref]$null, [ref]$mistakes)
            } catch {
                $why = $_.Exception.InnerException ? $_.Exception.InnerException.Message : $_.Exception.Message
                $fix = 'Make sure DotForge can open it'
            }
            $first = $mistakes | Select-Object -First 1
            $text = if ($first) { $first.Message } else { "can't read it: $why" }
            # Something that's never closed is reported at the very end, often an empty line: name the last one with text.
            $line = if ($first) { [Math]::Min($first.Extent.StartLineNumber, $content.TrimEnd().Split("`n").Count) }
            $problem = New-DFConfigProblem -Kind Unreadable -Text $text -Fix $fix -Where "$shown$(if ($line) { ", line $line" })"
        }
        if (-not $problem -and $config -isnot [System.Collections.IDictionary]) {
            $config = $null
            $problem = New-DFConfigProblem -Kind Unreadable -Text 'it has no settings in it' -Fix "Put your settings in one @{ }, for example: @{ Tools = @('+core', '+manual') }" -Where $shown
        }
    }
    [pscustomobject]@{ Config = $config; Problem = $problem }
}

function Get-DFToolsProblem {
    <#
    .SYNOPSIS
        What keeps the Tools setting from saying which tools you want: it's misspelled, or isn't a list of names.
    .DESCRIPTION
        An unknown name in the list isn't one: the other tools still load. With
        a real Tools next to a misspelled one, the real one counts.
    .PARAMETER Config
        The settings.
    .PARAMETER Where
        Where they came from, for the message.
    .OUTPUTS
        New-DFConfigProblem's result, or nothing.
    #>
    [CmdletBinding()]
    param([AllowNull()][System.Collections.IDictionary]$Config, [string]$Where)
    $example = "Write it as Tools = @('+core', 'bat')"
    if ($null -eq $Config) { return New-DFConfigProblem -Kind Tools -Text 'there are no settings in it' -Fix "Pass your settings, for example: @{ Tools = @('+core', 'bat') }" -Where $Where }
    if ($Config.Contains('Tools')) {
        $value = $Config['Tools']
        if ($value -is [string] -or ($value -is [System.Collections.IEnumerable] -and $value -isnot [System.Collections.IDictionary])) { return }
        return New-DFConfigProblem -Kind Tools -Text 'Tools has to be a tool name or a list of them' -Fix $example -Where $Where
    }
    foreach ($key in $Config.Keys) {
        if ($script:DFConfigKeys.Contains($key) -or $script:DFRemovedConfigKeys.ContainsKey($key)) { continue }
        if ((Get-DFFieldSuggestion -Name $key -Known ([string[]]$script:DFConfigKeys.Keys)) -eq 'Tools') {
            return New-DFConfigProblem -Kind Tools -Text "'$key' isn't a setting. Did you mean 'Tools'?" -Fix "Change '$key' to Tools" -Where $Where
        }
    }
}

function Use-DFSessionConfig {
    <#
    .SYNOPSIS
        Makes the settings passed, or the config file's, the session's. With a mistake that leaves the tools you want unknown, returns it and changes nothing.
    .DESCRIPTION
        An open shell keeps the settings it has then, as it keeps its tools.
    .PARAMETER Config
        The configuration passed to Start-DFSession -Config. Left out: the config file is read.
    .OUTPUTS
        New-DFConfigProblem's result, or nothing.
    #>
    [CmdletBinding()]
    param([AllowNull()][System.Collections.IDictionary]$Config)
    $fromFile = -not $PSBoundParameters.ContainsKey('Config')
    $where = 'the settings passed to Start-DFSession -Config'
    $problem = $null
    if ($fromFile) {
        $read = Read-DFConfigFile
        $Config = $read.Config
        $problem = $read.Problem
        $where = Format-DFHomePath (Get-DFConfigFilePath)
    }
    if (-not $problem) { $problem = Get-DFToolsProblem -Config $Config -Where $where }
    $script:DFConfigProblem = $problem
    $script:DFConfigMistake = $null
    if ($problem) { return $problem }
    Set-DFSessionConfig -Config $Config -FromFile:$fromFile
}

function Get-DFConfigProblem {
    <#
    .SYNOPSIS
        Every mistake in the configuration in use. While there is one, nothing is offered for uninstall and no git setting is put back.
    .DESCRIPTION
        A mistake must never look like a request to remove something. So this
        also covers the ones a load works around: an unknown tool, group,
        setting or role. Worked out once per configuration.
    .PARAMETER KnownTools
        Every tool name DotForge has a record for. Default: the session's.
    .OUTPUTS
        New-DFConfigProblem's results.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][string[]]$KnownTools)
    if ($script:DFConfigProblem) { return $script:DFConfigProblem }
    if ($null -ne $script:DFConfigMistake -and -not $KnownTools) { return $script:DFConfigMistake }
    if (-not $KnownTools) {
        $pathArgs = if ($script:DFSessionToolsPath) { @{ ToolsPath = $script:DFSessionToolsPath } } else { @{} }
        $KnownTools = @(Get-DFToolNames @pathArgs)
    }
    $script:DFConfigMistake = @(Get-DFConfigMistake -Config $script:DFSessionConfig -KnownTools $KnownTools -NoDefaults:$script:DFDefaultsMistake)
    $script:DFConfigMistake
}

function Get-DFConfigMistake {
    <#
    .SYNOPSIS
        The mistakes a load works around: an unknown tool, group, setting or role.
    .PARAMETER Config
        The settings.
    .PARAMETER KnownTools
        Every tool name DotForge has a record for.
    .PARAMETER NoDefaults
        Defaults wasn't a table, and was left out of Config because of that.
    .OUTPUTS
        New-DFConfigProblem's results.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config, [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$KnownTools, [switch]$NoDefaults)
    $guess = { param([string]$Name, [string[]]$Known, [string]$Mark) $like = Get-DFFieldSuggestion -Name $Name -Known $Known; if ($like) { ". Did you mean '$Mark$like'?" } }
    foreach ($key in $Config.Keys) {
        if ($script:DFConfigKeys.Contains($key)) { continue }
        $removed = Get-DFRemovedSettingText -Key $key -Value $Config[$key]
        New-DFConfigProblem -Kind Setting -Text $(if ($removed) { $removed } else { "'$key' isn't a setting$(& $guess $key ([string[]]$script:DFConfigKeys.Keys))" })
    }
    foreach ($setting in 'Tools', 'ExcludeTools') {
        $groups = [string[]]@(@((Get-DFGroupDb).Keys) + @(if ($setting -eq 'Tools') { $script:DFRecordGroups.Keys }))
        foreach ($name in $Config[$setting]) {
            if (-not $name) { continue }
            if ($setting -eq 'ExcludeTools' -and (Test-DFRecordGroup $name)) { New-DFConfigProblem -Kind Name -Text "$name only works in Tools, not in ExcludeTools"; continue }
            $mark = if ("$name".StartsWith('+')) { '+' } else { '' }
            $known = if ($mark) { $groups } else { $KnownTools }
            $bare = "$name".Substring($mark.Length)
            if ($bare -notin $known) { New-DFConfigProblem -Kind Name -Text "$setting names $name, which DotForge doesn't know$(& $guess $bare $known $mark)" }
        }
    }
    $defaults = $Config['Defaults']
    if ($NoDefaults -or ($null -ne $defaults -and $defaults -isnot [System.Collections.IDictionary])) { New-DFConfigProblem -Kind Setting -Text $script:DFDefaultsText }
    elseif ($defaults) {
        $roles = (Get-DFRoleDb).Keys
        foreach ($role in $defaults.Keys) { if ($role -notin $roles) { New-DFConfigProblem -Kind Setting -Text "Defaults names $role, which isn't a role" } }
    }
}

function Format-DFConfigProblem {
    <#
    .SYNOPSIS
        The message for a mistake that leaves the tools you want unknown.
    .PARAMETER Problem
        New-DFConfigProblem's result.
    .PARAMETER Result
        What that means: 'nothing was loaded'.
    .PARAMETER Then
        What to do once it's corrected: 'open a new shell'.
    .PARAMETER Sentence
        In one paragraph, for an error: PowerShell joins an error's lines.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Problem, [Parameter(Mandatory)][string]$Result, [Parameter(Mandatory)][string]$Then, [switch]$Sentence)
    if ($Sentence) {
        if ($Problem.Kind -eq 'NoFile') { return "DotForge: $Result, because there is no config file yet. $($Problem.Fix)" }
        return "DotForge: $Result, because the config has a mistake in it ($($Problem.Where)): $($Problem.Text -replace '(?<![.?!])$', '.') $($Problem.Fix), then $Then."
    }
    if ($Problem.Kind -eq 'NoFile') { return "DotForge: $Result, because there is no config file yet.`n  To fix   $($Problem.Fix)" }
    "DotForge: $Result, because the config has a mistake in it.`n  Where    $($Problem.Where)`n  Mistake  $($Problem.Text)`n  To fix   $($Problem.Fix), then $Then."
}

function Copy-DFConfigValue {
    <#
    .SYNOPSIS
        Deep-copies a config value: dictionaries and lists are copied recursively, scalars returned as is.
    .DESCRIPTION
        The session snapshot must not share nested objects (the Defaults
        hashtable, list settings) with the caller's hashtable, or changing
        them after Start-DFSession would silently change the session.
    .PARAMETER Value
        The value to copy.
    .OUTPUTS
        System.Object. Dictionaries come back as hashtables, lists as object arrays.
    #>
    param($Value)
    if ($Value -is [System.Collections.IDictionary]) {
        $copy = @{}
        foreach ($k in $Value.Keys) { $copy[$k] = Copy-DFConfigValue $Value[$k] }
        return $copy
    }
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        return , [object[]]@(foreach ($item in $Value) { Copy-DFConfigValue $item })
    }
    $Value
}

$script:DFSessionConfigured = $false
$script:DFConfigFromFile = $false

# What keeps the configuration from being used (New-DFConfigProblem), or $null; and its lesser mistakes, once worked out.
$script:DFConfigProblem = $null
$script:DFConfigMistake = $null
# Defaults was there, but not as a table.
$script:DFDefaultsMistake = $false
$script:DFDefaultsText = "Defaults has to be a table of roles, like @{ pager = 'less' }"

function Update-DFSessionConfig {
    <#
    .SYNOPSIS
        Reads the config file again, so that a command works from what it says now. Returns the mistake when it can't be used.
    .DESCRIPTION
        Leaves a configuration passed to Start-DFSession -Config as it is.
    .OUTPUTS
        New-DFConfigProblem's result, or nothing.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param()
    if ($script:DFSessionConfigured -and -not $script:DFConfigFromFile) { return $script:DFConfigProblem }
    Use-DFSessionConfig
}
$script:DFLegacyConfigWarned = $false

function Assert-DFSessionConfigured {
    <#
    .SYNOPSIS
        Warns, once per session, when an old-style global $DFConfig exists but was never passed to Start-DFSession.
    .DESCRIPTION
        DotForge no longer reads a global $DFConfig. A profile that still sets
        one would otherwise lose its settings silently, including protective
        ones (SkipSetup keeps a tool's one-time setup from changing files such
        as your global git config; DotenvSafeMode and DotenvApprovedDirs limit
        which .env files load). Failing open silently is the wrong default, so
        this says so loudly. It only tests that the variable exists; it never
        reads its values.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param()
    if ($script:DFSessionConfigured -or $script:DFLegacyConfigWarned) { return }
    if (-not (Test-Path variable:global:DFConfig)) { return }
    $script:DFLegacyConfigWarned = $true
    Write-Warning ("DotForge: a global `$DFConfig was found but is no longer read, so none of its settings apply " +
        "(including SkipSetup, DotenvSafeMode and DotenvApprovedDirs). Pass it explicitly: Start-DFSession -Config `$DFConfig")
}
