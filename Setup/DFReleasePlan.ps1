#Requires -Version 7.2

# What ending DotForge's management of a tool may undo, and what stays and why. Only looks: nothing here changes anything.
# One rule for every kind of change (docs/tool-lifecycle.md, "Undoing a change"), and one list per tool that the later steps work from.
# See docs/superpowers/specs/2027-01-01-release-tools-design.md (R4, R9, R14, R15, R17).

function Get-DFUndoAnswer {
    <#
    .SYNOPSIS
        The rule: DotForge undoes only what it made, what is as it left it, and what nothing that stays needs.
    .PARAMETER Origin
        Made, Found, Unknown, Edited, Replaced, Gone or Unreachable (Get-DFPieceOrigin).
    .PARAMETER Needed
        Whether something that stays needs it: Yes, No or Unknown.
    .OUTPUTS
        System.String: Undo, Stay, or Gone (there is nothing to undo).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Origin, [Parameter(Mandatory)][AllowEmptyString()][string]$Needed)
    if ($Origin -eq 'Gone') { 'Gone' } elseif ($Origin -eq 'Made' -and $Needed -eq 'No') { 'Undo' } else { 'Stay' }
}

function Get-DFChangeMark {
    <#
    .SYNOPSIS
        Every kind of change that DotForge makes for a tool: whose it is, and which steps of a setup make it.
    .DESCRIPTION
        The tool's changes stay when you switch to another installation, and the
        installation's are made again for the new one. Both: some of this kind
        are the tool's and some the installation's, and each change says which.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary: kind -> Belongs (Tool, Installation or Both), Steps.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()
    [ordered]@{
        gitConfig       = @{ Belongs = 'Both'; Steps = 'GitConfig', 'GitRole' }        # the key is the tool's, a program's path the installation's
        gitInclude      = @{ Belongs = 'Tool'; Steps = @() }
        deployed        = @{ Belongs = 'Both'; Steps = @('Deploy') }                   # in your config folders, or beside the program
        link            = @{ Belongs = 'Tool'; Steps = 'Link', 'Unlink' }
        desktopVariable = @{ Belongs = 'Tool'; Steps = @('DesktopVariable') }
        desktopPath     = @{ Belongs = 'Tool'; Steps = @('DesktopPath') }
        commands        = @{ Belongs = 'Installation'; Steps = @('CommandSwitch') }
        seed            = @{ Belongs = 'Tool'; Steps = @('Seed') }
        setupAction     = @{ Belongs = 'Tool'; Steps = @('SetupScript') }
        service         = @{ Belongs = 'Installation'; Steps = @('Service') }
        moved           = @{ Belongs = 'Tool'; Steps = @('Aside') }
        folder          = @{ Belongs = 'Tool'; Steps = @('Folder') }                   # not noted, and it stays: DotForge doesn't look inside
    }
}

function New-DFReleaseChange {
    <#
    .SYNOPSIS
        One change in a release: what it is, whose it is, whether it's undone or stays, and why.
    .PARAMETER Kind
        See Get-DFChangeMark.
    .PARAMETER Key
        What names it: a path, a setting, a variable or a folder.
    .PARAMETER Origin
        See Get-DFUndoAnswer.
    .PARAMETER Need
        What needs it (New-DFReleaseNeed); none when nothing does.
    .PARAMETER Always
        Why it stays although DotForge made it, for a kind that always stays.
    .PARAMETER What
        It in words, where the key doesn't say it.
    .PARAMETER Belongs
        Tool or Installation, where the kind has both.
    .PARAMETER Artifact
        Its note.
    .PARAMETER After
        A git setting's value once it's undone; empty when it has none then.
    .PARAMETER On
        Commands to turn on again.
    .PARAMETER Off
        Commands to turn off again.
    .PARAMETER Command
        How to remove it yourself.
    .PARAMETER Advice
        What else to know for that, or how to do it where there's no command.
    .PARAMETER Edit
        For a git setting or line: File; Name; Was (the value to take out, as written there); Write (the one you had, or $null to remove it).
    .OUTPUTS
        pscustomobject: Kind; Key; What; Belongs; Origin; Do (Undo, Stay or Gone); Why (a word for the reason) with Detail; Reason (the same in words);
        To (the managed tool that takes it over); Say (the plan names it: false for what was yours all along); After; On; Off; Command; Advice; Edit; Artifact.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Kind, [Parameter(Mandatory)][AllowEmptyString()][string]$Key, [Parameter(Mandatory)][string]$Origin,
        [AllowNull()][pscustomobject]$Need, [string]$Always, [string]$What, [string]$Belongs, [AllowNull()][System.Collections.IDictionary]$Artifact,
        [string]$After, [string[]]$On = @(), [string[]]$Off = @(), [string]$Command, [string]$Advice, [AllowNull()][pscustomobject]$Edit
    )
    $needed = if ($Always) { 'Yes' } elseif ($Need) { $Need.Needed } else { 'No' }
    $do = Get-DFUndoAnswer -Origin $Origin -Needed $needed
    $why = if ($do -ne 'Stay') { '' } elseif ($Always -and $Origin -in 'Made', 'Unknown') { $Always } elseif ($Origin -ne 'Made') { $Origin } else { $Need.Why }
    $detail = if ($Need -and $why -eq $Need.Why) { $Need.Detail } else { '' }
    [pscustomobject]@{
        Kind = $Kind; Key = $Key; What = $What ? $What : $Key; Belongs = $Belongs ? $Belongs : (Get-DFChangeMark)[$Kind]?.Belongs ?? 'Tool'
        Origin = $Origin; Do = $do; Why = $why; Detail = $detail; Reason = $(if ($why) { Format-DFStayReason -Why $why -Detail $detail })
        To = $(if ($do -ne 'Gone' -and ${Need}?.Why -eq 'Tool') { $Need.Detail } else { '' }); Say = $do -ne 'Gone' -and $Origin -ne 'Found'
        After = $After; On = $On; Off = $Off; Command = $Command; Advice = $Advice; Edit = $Edit; Artifact = $Artifact
    }
}

function Format-DFStayReason {
    <#
    .SYNOPSIS
        Why a change stays, as a clause without a period.
    .PARAMETER Why
        The word for it (New-DFReleaseChange).
    .PARAMETER Detail
        A tool, a file, a setting or a folder that the reason is about.
    .PARAMETER Many
        It's about several files.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Why, [string]$Detail, [switch]$Many)
    $it, $was, $them = if ($Many) { 'they', 'were', 'them' } else { 'it', 'was', 'it' }
    switch ($Why) {
        'Found' { "$it $was there before" }
        'Unknown' { "DotForge didn't note who made $them" }
        'Edited' { "you changed $them" }
        'Replaced' { "$it $was moved or replaced after DotForge put $them there" }
        'Unreachable' { "DotForge can't look at $them right now" }
        'Tool' { "$Detail uses $them too" }
        'GitLine' { "a line in your git settings uses $them" }
        'GitUnread' { "git can't read its settings, so DotForge can't tell whether they use $them" }
        'Used' { "$Detail uses $them" }
        'Unread' { "DotForge can't read $Detail, so it can't tell whether $them is used there" }
        'Inside' { 'it''s in a folder that the program goes on using' }
        'Only' { "$Detail may look for its settings only there" }
        'Folder' { 'programs may have stored a path that goes through it' }
        'Leads' { 'programs you don''t start from PowerShell find your files with it' }
        'NotReached' { "$Detail can't be reached right now, so DotForge can't tell whether it's still needed" }
        'NoPlace' { 'programs you don''t start from PowerShell may rely on it' }
        'Signing' { 'you changed another of these settings, and that one needs it' }
        'Twice' { 'it''s there more than once, and one of them may be yours' }
        'Config' { 'your config files always stay' }
        'NoBefore' { 'DotForge didn''t note what was there before' }
        'Service' { 'it goes on running, and starts with Windows as now' }
        'Moved' { 'it''s what you had before you adopted the tool' }
        'NotOurs' { 'the tool''s record isn''t DotForge''s own, so DotForge runs nothing from it as administrator' }
        'Later' { 'a later version of DotForge made it' }
        'NotShown' { 'the plan you agreed to didn''t have it' }
        default { "DotForge can't tell whether something needs $them" }
    }
}

function New-DFReleaseNeed {
    <#
    .SYNOPSIS
        One answer to "does something that stays need it": Needed (Yes or Unknown), Why and Detail (New-DFReleaseChange).
    .PARAMETER Needed
        Yes or Unknown.
    .PARAMETER Why
        The word for the reason.
    .PARAMETER Detail
        What the reason is about.
    .OUTPUTS
        pscustomobject.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Yes', 'Unknown')][string]$Needed, [Parameter(Mandatory)][string]$Why, [string]$Detail)
    [pscustomobject]@{ Needed = $Needed; Why = $Why; Detail = $Detail }
}

function Select-DFReleaseNeed {
    <#
    .SYNOPSIS
        The answer that counts among several: a yes before a "can't tell".
    .PARAMETER Need
        New-DFReleaseNeed's results, in the order in which they're told.
    .OUTPUTS
        pscustomobject, or nothing when nothing needs it.
    #>
    [CmdletBinding()]
    param([AllowEmptyCollection()][AllowNull()][object[]]$Need = @())
    $Need | Where-Object { $_ } | Sort-Object -Stable { $_.Needed -ne 'Yes' } | Select-Object -First 1
}

function Get-DFStayingNeed {
    <#
    .SYNOPSIS
        What the tools that stay managed need: everything in their notes, and what their records ask for.
    .PARAMETER Name
        The tools that are still managed at the end.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        System.Collections.Hashtable: "<class> <what>" -> tools. The classes are file, line, git, variable and folder.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([AllowEmptyCollection()][string[]]$Name = @(), [Parameter(Mandatory)][hashtable]$ToolDb, [string]$ToolsPath)
    $need = @{}
    foreach ($tool in $Name | Sort-Object -Unique) {
        $keys = @(
            foreach ($note in (Get-DFSetupEntry -Name $tool)['artifacts'] | Where-Object { $_ }) {
                switch ($note['type']) {
                    { $_ -in 'deployed', 'link', 'seed' } { "file $($note['path'])" }
                    'gitInclude' { "line $($note['path'])"; "file $($note['path'])" }
                    'gitConfig' { "git $($note['name'])" }
                    'desktopVariable' { "variable $($note['name'])" }
                    'desktopPath' { "folder $($note['entry'])" }
                }
            }
            $record = $ToolDb[$tool]
            if (-not $record) { continue }
            foreach ($file in Get-DFSetupDeployFile -Tool $record -ToolsPath $ToolsPath) { if ($file.Found) { "file $($file.Path)" } }
            foreach ($item in Get-DFToolRelocation -Tool $record) { "file $(ConvertTo-DFPath $item.Target)" }
            foreach ($setting in Get-DFGitDeclaration -Tool $record) { "git $($setting.Name)" }
            foreach ($variable in $record.desktop) { if ($variable) { "variable $variable" } }
            foreach ($entry in $record.desktopPath) { if ($entry) { "folder $(ConvertTo-DFPath (Expand-DFXdgPath $entry.path))" } }
        )
        foreach ($key in $keys | Sort-Object -Unique) { $need[$key] = [string[]](@($need[$key]) + $tool | Where-Object { $_ }) }
    }
    $need
}

function Get-DFToolUse {
    <#
    .SYNOPSIS
        Whether another managed tool needs a change.
    .PARAMETER Need
        Get-DFStayingNeed's result.
    .PARAMETER Key
        "<class> <what>".
    .OUTPUTS
        New-DFReleaseNeed's result, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Need, [Parameter(Mandatory)][string]$Key)
    if ($Need[$Key]) { New-DFReleaseNeed -Needed Yes -Why Tool -Detail $Need[$Key][0] }
}

function Get-DFOwnUse {
    <#
    .SYNOPSIS
        Whether a setting of yours uses what DotForge set up for a tool, where its record says to look (setup.usedBy).
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER File
        The file it is about, for a place that names it ({name}: the file's name without its extension).
    .PARAMETER After
        Git settings that the same release puts back: name -> the value they'll have.
    .OUTPUTS
        New-DFReleaseNeed's result, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [string]$File, [hashtable]$After = @{})
    Select-DFReleaseNeed -Need @(foreach ($use in @(${Tool}?.setup?.usedBy | Where-Object { $_ })) {
        $texts = @($use.match | Where-Object { $_ -and ($File -or $_ -notlike '*{name}*') } | ForEach-Object { $_.Replace('{name}', [IO.Path]::GetFileNameWithoutExtension($File)) })
        if ($use.match -and -not $texts) { continue }
        if ($use.git) {
            $now = if ($After.ContainsKey($use.git)) { [pscustomobject]@{ Status = $(if ($After[$use.git]) { 'Set' } else { 'Unset' }); Value = $After[$use.git] } } else { Get-DFGitSetting -Name $use.git }
            if ($now.Status -eq 'Failed') { New-DFReleaseNeed -Needed Unknown -Why Unread -Detail 'your git settings' }
            if ($now.Status -ne 'Set') { continue }
            $text, $place = $now.Value, "your git setting $($use.git)"
        } else {
            $path = Expand-DFProgramPath -Tool $Tool -Template $use.file
            $place = if ($path) { Format-DFHomePath $path } else { ($use.file -split '[\\/]')[-1] }
            $state = if ($path) { Get-DFPlaceState -Path $path } else { 'Unreachable' }
            if ($state -eq 'Gone') { continue }
            $text = if ($state -eq 'There') { try { [IO.File]::ReadAllText($path) } catch { $null } }
            if ($null -eq $text) { New-DFReleaseNeed -Needed Unknown -Why Unread -Detail $place; continue }
        }
        if (-not $texts -or @($texts | Where-Object { $text.Contains($_, [StringComparison]::OrdinalIgnoreCase) })) { New-DFReleaseNeed -Needed Yes -Why Used -Detail $place }
    })
}

function Get-DFReleaseSigning {
    <#
    .SYNOPSIS
        The git settings of a role that only your config fills (commit-signing): each goes back to the value it had.
    .DESCRIPTION
        When you changed one of them yourself, the others stay with it: a key of
        yours is no use with the settings for another kind of key.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry.
    .OUTPUTS
        New-DFReleaseChange's results.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $notes = @($Entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'gitConfig' -and $_['role'] })
    if (-not $notes) { return }
    $plan = Get-DFSetupGitRole -Tool $Tool -Entry $Entry -Release
    $silent = (Get-DFGitSetting -Name 'user.signingkey').Status -in 'NoGit', 'Failed'
    $yours = @($plan.Changes | Where-Object { $_.Yours -and $_.Current } | ForEach-Object { $_.Name })
    # git changes a setting only when it's there once.
    $twice = @($plan.Changes | Where-Object { -not $_.Yours -and @(Get-DFGitFileValue -File $_.File -Name $_.Name).Count -gt 1 } | ForEach-Object { $_.Name })
    foreach ($note in $notes) {
        $change = $plan.Changes | Where-Object Name -eq $note['name'] | Select-Object -First 1
        $origin = if ($silent) { 'Unreachable' } elseif (-not $change) { 'Unknown' } elseif (-not $change.Yours) { 'Made' } elseif ($change.Current) { 'Edited' } else { 'Gone' }
        $others = @($notes | Where-Object { $_['role'] -eq $note['role'] -and $_['name'] -in $yours + $twice })
        New-DFReleaseChange -Kind gitConfig -Key $note['name'] -Origin $origin -Artifact $note -After "$(${change}?.Final)" -Belongs $(if ($note['name'] -like '*.program') { 'Installation' } else { 'Tool' }) `
            -Need $(if ($note['name'] -in $twice) { New-DFReleaseNeed -Needed Unknown -Why Twice } elseif ($others) { New-DFReleaseNeed -Needed Yes -Why Signing }) -Command (Format-DFGitRemoval -Name $note['name'] -File ($note['file'] ?? (Get-DFGitConfigFile))) `
            -Edit $(if ($origin -eq 'Made') { [pscustomobject]@{ File = $change.File; Name = $note['name']; Was = $change.Current; Write = $change.Write } })
    }
}

function Get-DFReleaseGitSetting {
    <#
    .SYNOPSIS
        The git settings that DotForge wrote where you had none: each is removed.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry.
    .PARAMETER Need
        Get-DFStayingNeed's result.
    .PARAMETER After
        See Get-DFOwnUse.
    .OUTPUTS
        New-DFReleaseChange's results.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [Parameter(Mandatory)][hashtable]$Need, [hashtable]$After = @{})
    $file = ConvertTo-DFPath (Get-DFGitConfigFile)
    foreach ($note in $Entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'gitConfig' -and -not $_['role'] }) {
        $name = $note['name']
        $now = Get-DFGitSetting -Name $name
        $origin = if ($now.Status -in 'NoGit', 'Failed') { 'Unreachable' }
            elseif ($now.Status -eq 'Unset') { 'Gone' }
            elseif ($now.Value -cne $note['value']) { 'Edited' }
            # The same value, and in a file that DotForge didn't write to.
            elseif (-not ($lines = @(Get-DFGitLayer -Name $name | Where-Object { $_.File -eq $file -and $_.Value -ceq $note['value'] }))) { 'Replaced' }
            else { 'Made' }
        New-DFReleaseChange -Kind gitConfig -Key $name -Origin $origin -Artifact $note -Belongs $(if ($name -like '*.program') { 'Installation' } else { 'Tool' }) `
            -Need (Select-DFReleaseNeed -Need (Get-DFToolUse -Need $Need -Key "git $name"), $(if ($origin -eq 'Made' -and $lines.Count -gt 1) { New-DFReleaseNeed -Needed Unknown -Why Twice }), (Get-DFOwnUse -Tool $Tool -After $After)) `
            -Command (Format-DFGitRemoval -Name $name -File $file) -Edit ([pscustomobject]@{ File = $file; Name = $name; Was = $note['value']; Write = $null })
    }
}

function Get-DFReleaseFile {
    <#
    .SYNOPSIS
        DotForge's lines in your git settings, and its files: a file goes only when no line that stays uses it.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry.
    .PARAMETER Need
        Get-DFStayingNeed's result.
    .PARAMETER After
        See Get-DFOwnUse.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        New-DFReleaseChange's results.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [Parameter(Mandatory)][hashtable]$Need, [hashtable]$After = @{}, [string]$ToolsPath)
    $notes = @($Entry['artifacts'] | Where-Object { $_ -and $_['type'] -in 'gitInclude', 'deployed' })
    if (-not $notes) { return }
    $include = Get-DFGitInclude
    $undone = @(foreach ($note in $notes | Where-Object { $_['type'] -eq 'gitInclude' }) {
        $path = $note['path']
        $lines = @($include.Lines | Where-Object { $_.Name -eq 'include.path' -and $_.Path -eq $path })
        $origin = if ($include.Status -ne 'Read') { 'Unreachable' } elseif (-not $lines) { 'Gone' } else { Get-DFPieceOrigin -Artifact $note }
        $change = New-DFReleaseChange -Kind gitInclude -Key $path -What "the line for $(Format-DFHomePath $path) in your git settings" -Origin $origin -Artifact $note `
            -Need (Select-DFReleaseNeed -Need (Get-DFToolUse -Need $Need -Key "line $path"), $(if ($lines.Count -gt 1) { New-DFReleaseNeed -Needed Unknown -Why Twice }), (Get-DFOwnUse -Tool $Tool -File $path -After $After)) `
            -Command (@($lines | ForEach-Object { Format-DFGitRemoval -Name $_.Name -File $_.File -Value $_.Value } | Select-Object -Unique) -join '; ') `
            -Edit $(if ($lines) { [pscustomobject]@{ File = $lines[0].File; Name = $lines[0].Name; Was = $lines[0].Value; Write = $null } })
        $change
        if ($change.Do -eq 'Undo') { $include.Lines = [object[]]@($include.Lines | Where-Object { $_ -notin $lines }) }
    })
    $undone
    $beside = @(Get-DFSetupDeployFile -Tool $Tool -ToolsPath $ToolsPath | Where-Object { $_.Beside } | ForEach-Object { $_.Path })
    foreach ($note in $notes | Where-Object { $_['type'] -eq 'deployed' }) {
        $path = $note['path']
        $uses = @(
            Get-DFToolUse -Need $Need -Key "file $path"
            if (@($include.Lines | Where-Object { $_.Path -eq $path })) { New-DFReleaseNeed -Needed Yes -Why GitLine }
            elseif ($include.Status -eq 'Failed') { New-DFReleaseNeed -Needed Unknown -Why GitUnread }
            Get-DFOwnUse -Tool $Tool -File $path -After $After
        )
        New-DFReleaseChange -Kind deployed -Key $path -What (Format-DFHomePath $path) -Origin (Get-DFReleaseOrigin -Artifact $note) -Artifact $note -Need (Select-DFReleaseNeed -Need $uses) `
            -Belongs $(if ($path -in $beside) { 'Installation' } else { 'Tool' }) -Command "Remove-Item -LiteralPath $(ConvertTo-DFPowerShellLiteral $path)"
    }
}

function Get-DFReleaseOrigin {
    <#
    .SYNOPSIS
        Whose a noted file or link is, with proof before it's called gone.
    .PARAMETER Artifact
        Its note.
    .OUTPUTS
        System.String (Get-DFPieceOrigin).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Artifact)
    $state = Get-DFPlaceState -Path "$($Artifact['path'])"
    if ($state -eq 'There') { Get-DFPieceOrigin -Artifact $Artifact } else { $state }
}

function Get-DFReleaseLink {
    <#
    .SYNOPSIS
        Links to data you had already. One to a folder stays; one to a file goes, unless the program goes on using it.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        The tool's machine record entry.
    .PARAMETER Need
        Get-DFStayingNeed's result.
    .OUTPUTS
        New-DFReleaseChange's results.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [Parameter(Mandatory)][hashtable]$Need)
    $notes = @($Entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'link' })
    foreach ($note in $notes) {
        $path = $note['path']
        $folder = [IO.File]::Exists($path) -eq $false -and [IO.DirectoryInfo]::new($path).Attributes -band [IO.FileAttributes]::Directory
        # Where the tool's other variables lead: a line in your profile or the Windows account keeps the program there.
        $places = @(foreach ($key in @($Entry['locations']?.Keys)) { if ($key -and $key -ne $note['key']) { "$($Entry['locations'][$key]['path'])" } })
        $inside = @($places | Where-Object { $_ -and $path.StartsWith($_ + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) })
        # lazygit looks nowhere else while XDG_CONFIG_HOME is set: by DotForge, as long as your profile starts it, or by the line you get when you leave.
        $only = Test-DFLooksOnlyInXdg -Tool $Tool -Key "$($note['key'])"
        New-DFReleaseChange -Kind link -Key $path -What "the link $(Format-DFHomePath $path), which leads to $(Format-DFHomePath $note['target'])" -Origin (Get-DFReleaseOrigin -Artifact $note) -Artifact $note `
            -Always $(if ($folder) { 'Folder' }) -Need (Select-DFReleaseNeed -Need (Get-DFToolUse -Need $Need -Key "file $path"), $(if ($inside) { New-DFReleaseNeed -Needed Yes -Why Inside } elseif ($only) { New-DFReleaseNeed -Needed Yes -Why Only -Detail $Tool.name })) `
            -Command "[IO.$(if ($folder) { 'Directory' } else { 'File' })]::Delete($(ConvertTo-DFPowerShellLiteral $path -Quoted))"
    }
}

function Get-DFReleaseDesktop {
    <#
    .SYNOPSIS
        The variables and Path folders for programs that aren't started from PowerShell: each stays while its place is there, or may be.
    .PARAMETER Entry
        The tool's machine record entry.
    .PARAMETER Need
        Get-DFStayingNeed's result.
    .OUTPUTS
        New-DFReleaseChange's results.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [Parameter(Mandatory)][hashtable]$Need)
    $leads = {
        param([string]$Place)
        if (-not [IO.Path]::IsPathFullyQualified($Place)) { return New-DFReleaseNeed -Needed Unknown -Why NoPlace }
        switch (Get-DFPlaceState -Path $Place) {
            'There' { New-DFReleaseNeed -Needed Yes -Why Leads }
            'Unreachable' { New-DFReleaseNeed -Needed Unknown -Why NotReached -Detail (Format-DFHomePath $Place) }
        }
    }
    foreach ($note in $Entry['artifacts'] | Where-Object { $_ }) {
        if ($note['type'] -eq 'desktopVariable') {
            $name = $note['name']
            $now = Get-DFDesktopEnvValue -Name $name
            # DotForge never sets Path as a variable: a note that says so isn't one it wrote.
            $origin = if ($name -eq 'Path') { 'Unknown' } elseif (-not $now) { 'Gone' } elseif (Test-DFDesktopEnvMatch -Current $now -Value $note['value']) { 'Made' } else { 'Edited' }
            New-DFReleaseChange -Kind desktopVariable -Key $name -What "$name in your Windows account" -Origin $origin -Artifact $note -Need (Select-DFReleaseNeed -Need (Get-DFToolUse -Need $Need -Key "variable $name"), (& $leads "$($note['value'])")) `
                -Command $(if ($name -ne 'Path') { "[Environment]::SetEnvironmentVariable('$name', [NullString]::Value, 'User')" })   # $null would leave it there, empty
        } elseif ($note['type'] -eq 'desktopPath') {
            $folder = $note['entry']
            $origin = if ((Find-DFDesktopPathSegment -Value (Get-DFUserPathValue) -Folder $folder -AsWritten) -ge 0) { 'Made' } else { 'Gone' }
            New-DFReleaseChange -Kind desktopPath -Key $folder -What "$(Format-DFHomePath $folder) in your Windows account's Path" -Origin $origin -Artifact $note -Need (Select-DFReleaseNeed -Need (Get-DFToolUse -Need $Need -Key "folder $folder"), (& $leads $folder)) `
                -Advice 'in Windows, search for "Edit environment variables for your account", open Path and delete that line'
        }
    }
}

function Get-DFReleaseCommand {
    <#
    .SYNOPSIS
        Commands that DotForge turned on or off in a tool's own code: back to what they were before.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry.
    .OUTPUTS
        New-DFReleaseChange's result, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $was = $Entry['commands']
    if (-not $was -or -not $was.Count) { return }
    $ours = $Tool.source -eq 'builtin' -and $Tool.commandSwitch
    $here = [bool](Get-Command -Name $Tool.executable -CommandType Application -ErrorAction Ignore)
    $state = if ($ours -and $here) { Get-DFCommandSwitchState -Tool $Tool }
    $on = @($was.Keys | Where-Object { $was[$_] -eq 'on' -and $state -and $state.ContainsKey($_) -and -not $state[$_] } | Sort-Object)
    $off = @($was.Keys | Where-Object { $was[$_] -ne 'on' -and $state -and $state[$_] } | Sort-Object)
    # Uninstalled, and its list with it; or as they were already.
    $origin = if (-not $here -or ($state -and -not $on -and -not $off)) { 'Gone' } elseif ($ours -and -not $state) { 'Unreachable' } else { 'Made' }
    $parts = @(if ($on) { "$($on -join ', ') on" }; if ($off) { "$($off -join ', ') off" }) -join ' and '
    $switch = $Tool.commandSwitch
    New-DFReleaseChange -Kind commands -Key $Tool.name -What "the commands of $($Tool.name) that DotForge switched$(if ($parts) { ": $parts again" })" -Origin $origin -On $on -Off $off -Always $(if (-not $ours) { 'NotOurs' }) `
        -Command $(if ($ours) { @(if ($on) { "$($Tool.executable) $($switch.on) $on" }; if ($off) { "$($Tool.executable) $($switch.off) $off" }) -join '; ' }) -Advice 'needs administrator rights'
}

function Get-DFReleaseRest {
    <#
    .SYNOPSIS
        What always stays: default config files, what setup scripts did, a Windows service, and the copies renamed when you adopted the tool.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry.
    .OUTPUTS
        New-DFReleaseChange's results.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    $notes = @($Entry['artifacts'] | Where-Object { $_ })
    foreach ($note in $notes | Where-Object { $_['type'] -eq 'seed' }) { New-DFReleaseChange -Kind seed -Key $note['path'] -What (Format-DFHomePath $note['path']) -Origin (Get-DFReleaseOrigin -Artifact $note) -Artifact $note -Always Config }
    $marks = Get-DFChangeMark
    foreach ($note in $notes | Where-Object { -not $marks.Contains("$($_['type'])") }) { New-DFReleaseChange -Kind "$($note['type'])" -Key (Get-DFArtifactKey -Artifact $note) -Origin Unknown -Artifact $note -Always Later }
    if ($Entry['setupAt']) {
        # A script that added a git line has nothing else to tell, and the line has a note of its own.
        $did = @(if (-not @($notes | Where-Object { $_['type'] -eq 'gitInclude' })) { ${Tool}?.setup?.changes }; if ($Entry['source']) { ${Tool}?.setup?.installChanges }) | Where-Object { $_ }
        foreach ($text in $did) { New-DFReleaseChange -Kind setupAction -Key $text -Origin Unknown -Always NoBefore }
    }
    $service = ${Tool}?.setup?.service
    if ($service -and (Get-Service -Name $service.name -ErrorAction Ignore)) {
        New-DFReleaseChange -Kind service -Key $service.name -What "the Windows service $($service.name)" -Origin $(if ($Entry['source']) { 'Made' } else { 'Found' }) -Always Service
    }
    foreach ($item in Get-DFToolRelocation -Tool $Tool) {
        foreach ($path in @($item.Target) + @($item.Native?.paths | Where-Object { $_ } | ForEach-Object { Expand-DFNativePath $_ }) | Where-Object { $_ } | Select-Object -Unique) {
            for ($n = 1; $n -lt 100; $n++) {
                $copy = ConvertTo-DFPath "$path.dotforge-moved$(if ($n -gt 1) { "-$n" })"
                if ((Get-DFPlaceState -Path $copy) -ne 'There') { break }
                New-DFReleaseChange -Kind moved -Key $copy -What (Format-DFHomePath $copy) -Origin Made -Always Moved
            }
        }
    }
}

function Get-DFReleaseChange {
    <#
    .SYNOPSIS
        Everything DotForge changed for a tool: what releasing it undoes, what stays, and why. Changes nothing.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry.
    .PARAMETER Need
        Get-DFStayingNeed's result for the tools that stay managed.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        New-DFReleaseChange's results, in the order in which they are undone: a line in git goes before the file that it uses.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [hashtable]$Need = @{}, [string]$ToolsPath)
    $signing = @(Get-DFReleaseSigning -Tool $Tool -Entry $Entry)
    $after = @{}
    foreach ($change in $signing | Where-Object Do -eq 'Undo') { $after[$change.Key] = $change.After }
    $signing
    Get-DFReleaseGitSetting -Tool $Tool -Entry $Entry -Need $Need -After $after
    Get-DFReleaseFile -Tool $Tool -Entry $Entry -Need $Need -After $after -ToolsPath $ToolsPath
    Get-DFReleaseLink -Tool $Tool -Entry $Entry -Need $Need
    Get-DFReleaseDesktop -Entry $Entry -Need $Need
    Get-DFReleaseCommand -Tool $Tool -Entry $Entry
    Get-DFReleaseRest -Tool $Tool -Entry $Entry | Sort-Object -Property Key -Unique -Stable
}
