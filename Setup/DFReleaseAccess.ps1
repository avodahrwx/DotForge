#Requires -Version 7.2

# What a released tool can still reach: whether a place is there, with "can't tell" as an answer of its own.
# See docs/superpowers/specs/2027-01-01-release-tools-design.md (R1, R16).

# Network roots that didn't answer, and when they were asked: each is asked once a minute at most.
$script:DFSilentRoot = @{}

function Test-DFRootAnswer {
    <#
    .SYNOPSIS
        Whether the network folder or network drive of a path answers, asked for three seconds at most. Always yes for a drive of this PC.
    .PARAMETER Path
        A full path.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    $root = [IO.Path]::GetPathRoot($Path)
    if (-not $root.StartsWith('\\') -and [IO.DriveInfo]::new($root).DriveType -ne 'Network') { return $true }
    $asked = $script:DFSilentRoot[$root]
    if ($asked -and [datetime]::UtcNow - $asked -lt [timespan]::FromMinutes(1)) { return $false }
    # A .NET method in a task of its own: waiting for it can be given up, and waiting for Windows can't.
    $look = [IO.File].GetMethod('GetAttributes', [type[]]@([string])).CreateDelegate([Func[IO.FileAttributes]], $root)
    $task = [Threading.Tasks.Task[IO.FileAttributes]]::Run($look)
    $answered = try { $task.Wait(3000) } catch { $false }
    if (-not $answered) { $script:DFSilentRoot[$root] = [datetime]::UtcNow }
    $answered
}

function Get-DFPlaceState {
    <#
    .SYNOPSIS
        Whether something is at a path: There, Gone (certainly not there) or Unreachable (nobody can tell right now).
    .DESCRIPTION
        Gone needs proof: the drive or network folder answers, and the nearest
        folder above that exists can be read. No access, a drive that isn't
        connected and a network folder that doesn't answer are no proof. Asks
        Windows for single names, and never lists what is in a folder.
    .PARAMETER Path
        A full path. A link counts as there, wherever it leads.
    .PARAMETER Depth
        How many links were followed to get here.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [int]$Depth = 0)
    if ($Depth -gt 40 -or -not [IO.Path]::IsPathFullyQualified($Path) -or -not (Test-DFRootAnswer -Path $Path)) { return 'Unreachable' }
    $below = [string[]]@()
    for ($folder = $Path; $folder; $folder = [IO.Path]::GetDirectoryName($folder)) {
        try { $null = [IO.File]::GetAttributes($folder); break }
        catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] { $below = [string[]]@([IO.Path]::GetFileName($folder)) + $below }
        catch { return 'Unreachable' }
    }
    if (-not $folder) { return 'Unreachable' }   # not even the drive is there
    if (-not $below) { return 'There' }
    $info = [IO.DirectoryInfo]::new($folder)
    if ($info.LinkTarget) {
        # What is missing is missing where the link leads, and that place can be away.
        $target = try { $info.ResolveLinkTarget($false).FullName } catch { '' }
        return $(if ($target) { Get-DFPlaceState -Path ([IO.Path]::Combine([string[]](@($target) + $below))) -Depth ($Depth + 1) } else { 'Unreachable' })
    }
    # Opened to see that it may be read. No name is taken from it.
    try { [IO.Directory]::EnumerateFileSystemEntries($folder).GetEnumerator().Dispose() } catch { return 'Unreachable' }
    'Gone'
}

function Get-DFSystemEnvValue {
    <#
    .SYNOPSIS
        A variable's value as it's set for the whole PC; read only, and a seam tests mock.
    .PARAMETER Name
        The variable.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Name)
    [Environment]::GetEnvironmentVariable($Name, 'Machine')
}

function Get-DFProfileUse {
    <#
    .SYNOPSIS
        What your PowerShell profile does already: the variables it sets, and its lines. Reads the files and runs nothing.
    .DESCRIPTION
        PowerShell's own four profile files. What a profile loads from other
        files isn't followed: then you may get a line that you have already.
    .OUTPUTS
        pscustomobject: Variables (names), Lines (trimmed).
    #>
    [CmdletBinding()]
    param()
    $files = Get-Variable -Name DFTestProfilePath -Scope Script -ValueOnly -ErrorAction Ignore
    if (-not $files) {
        $own = Get-Variable -Name PROFILE -Scope Global -ValueOnly -ErrorAction Ignore
        $files = foreach ($kind in 'AllUsersAllHosts', 'AllUsersCurrentHost', 'CurrentUserAllHosts', 'CurrentUserCurrentHost') { ${own}?.PSObject.Properties[$kind]?.Value }
    }
    $variables = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $lines = foreach ($file in $files | Where-Object { $_ } | Select-Object -Unique) {
        $text = try { [IO.File]::ReadAllText($file) } catch { continue }
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$errors)
        if ($errors) { continue }   # PowerShell doesn't run such a file either
        # Not inside functions: those may never run.
        foreach ($node in $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.AssignmentStatementAst] -or $args[0] -is [System.Management.Automation.Language.InvokeMemberExpressionAst] }, $false)) {
            if ($node -is [System.Management.Automation.Language.AssignmentStatementAst]) {
                $left = $node.Left
                if ($left -is [System.Management.Automation.Language.VariableExpressionAst] -and $left.VariablePath.DriveName -eq 'env') { $null = $variables.Add(($left.VariablePath.UserPath -split ':', 2)[1]) }
            } elseif ("$($node.Member)" -eq 'SetEnvironmentVariable' -and $node.Arguments -and $node.Arguments[0] -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $null = $variables.Add($node.Arguments[0].Value) }
        }
        $text -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    }
    [pscustomobject]@{ Variables = $variables; Lines = [string[]]@($lines) }
}

function New-DFAccessView {
    <#
    .SYNOPSIS
        What is there without DotForge, looked up once for a whole release.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER Running
        DotForge still manages other tools, so your shells go on starting it. It sets the XDG folders in each, and adds the Bin folder to Path.
    .OUTPUTS
        pscustomobject: Running; Profile (Get-DFProfileUse); Folders (the folders on the Windows account's and the PC's Path, each as written and as the real folder); Finder (New-DFManagerFinder).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$ToolDb, [switch]$Running)
    $folders = foreach ($segment in "$(Get-DFUserPathValue);$(Get-DFSystemPathValue)" -split ';') {
        $folder = ConvertTo-DFDesktopPathText -Segment $segment
        if ($folder) { $folder; Get-DFRealPath -Path $folder }
    }
    if ($Running) { $folders = @($folders) + (Get-DFXdgPath Bin) }
    [pscustomobject]@{ Running = [bool]$Running; Profile = Get-DFProfileUse; Folders = [string[]]@($folders | Where-Object { $_ } | Select-Object -Unique); Finder = New-DFManagerFinder -ToolDb $ToolDb }
}

function Test-DFVariableElsewhere {
    <#
    .SYNOPSIS
        Whether a variable is set without DotForge: in the Windows account, for the whole PC, in your profile, or in this shell by something else.
    .PARAMETER Name
        The variable.
    .PARAMETER Value
        The path it has to lead to.
    .PARAMETER Same
        For an XDG folder, which many programs share: it only counts when it leads to that path, and DotForge sets it as long as it runs. Otherwise any value of yours is your decision.
    .PARAMETER View
        New-DFAccessView's result.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Value, [switch]$Same, [Parameter(Mandatory)][pscustomobject]$View)
    if ($Same -and $View.Running) { return $true }
    foreach ($saved in (Get-DFDesktopEnvValue -Name $Name), (Get-DFSystemEnvValue -Name $Name)) {
        if ($saved -and (-not $Same -or (Test-DFDesktopEnvMatch -Current $saved -Value $Value))) { return $true }
    }
    if ($View.Profile.Variables.Contains($Name)) { return $true }
    -not $Same -and (Test-DFEnvSetOutside -Name $Name -Value $Value)
}

function Get-DFSettingsPlace {
    <#
    .SYNOPSIS
        Every file and folder with settings or data that a record names: one per variable, and the ones that none of its variables leads to.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        pscustomobject: Key (as the record has it), Path, Variable (empty when none of the record's own variables leads there).
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $relocated = @(Get-DFToolRelocation -Tool $Tool)
    $covered = @(foreach ($item in $relocated | Where-Object { -not $_.Key.StartsWith('${') }) {
        $path = ConvertTo-DFPath $item.Target
        [pscustomobject]@{ Key = $item.Key; Path = $path; Variable = $item.Key }
    })
    $covered
    $keys = @($relocated | ForEach-Object { $_.Key }) + @(if ($Tool.xdg?.without) { $Tool.xdg.without.PSObject.Properties.Name }) + @(if ($Tool.setup?.deploy) { $Tool.setup.deploy.PSObject.Properties.Name })
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($key in $keys | Where-Object { $_ -cmatch '^\$\{XDG_(CONFIG|DATA|STATE)_HOME\}' } | Select-Object -Unique) {
        $moved = $relocated | Where-Object Key -eq $key | Select-Object -First 1
        $path = ConvertTo-DFPath $(if ($moved) { $moved.Target } else { Expand-DFXdgPath $key })
        if (@($covered | Where-Object { $path -eq $_.Path -or $path.StartsWith("$($_.Path)$([IO.Path]::DirectorySeparatorChar)", [StringComparison]::OrdinalIgnoreCase) }) -or -not $seen.Add($path)) { continue }
        [pscustomobject]@{ Key = $key; Path = $path; Variable = '' }
    }
}

function Get-DFSettingsWay {
    <#
    .SYNOPSIS
        How a program is told where a file or folder is when DotForge isn't there.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Place
        One of Get-DFSettingsPlace's results.
    .PARAMETER Path
        Where it really is.
    .OUTPUTS
        pscustomobject: Kind; Name; Value; Looks. Kind is variable (Name gets Value), function (Value: the arguments), command (Value: the PowerShell command), none (something else names it),
        copy (nothing leads there, and Looks says where the program looks) or unknown (the record doesn't say). Looks: where the program looks by itself, as path templates.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Place, [Parameter(Mandatory)][string]$Path)
    $without = if ($Tool.xdg?.without) { $Tool.xdg.without.PSObject.Properties[$Place.Key]?.Value }
    $looks = [string[]]@(${without}?.looks | Where-Object { $_ })
    $way = { param([string]$Kind, [string]$Name, [object]$Value) [pscustomobject]@{ Kind = $Kind; Name = $Name; Value = $Value; Looks = $looks } }
    if (${without}?.none) { return & $way none }
    $variable = $Place.Variable ? $Place.Variable : "$(${without}?.variable)"
    if ($variable) { return & $way variable $variable $Path }
    foreach ($group in @($Tool.wrapper?.args)) {
        $file = if ($group -is [pscustomobject] -and $group.ifFile -and -not $group.ifFile.Contains('{theme}')) { Expand-DFToolToken -Tool $Tool -Text $group.ifFile }
        if ($file -eq $Place.Path) { return & $way function ([IO.Path]::GetFileNameWithoutExtension($Tool.executable)) ([string[]]@($group.args)) }
    }
    if (${without}?.command) { return & $way command '' $without.command }
    foreach ($template in $looks) {
        if ($template -cmatch '^\$\{XDG_(\w+)_HOME\}' -and (Expand-DFNativePath $template) -eq $Path) { return & $way variable "XDG_$($Matches[1])_HOME" (Get-DFXdgPath $Matches[1]) }
    }
    & $way $(if ($looks) { 'copy' } else { 'unknown' })
}

function Test-DFLooksThere {
    <#
    .SYNOPSIS
        Whether the program looks at a path by itself. A place below an XDG folder counts only when that variable is set without DotForge.
    .PARAMETER Looks
        Where the program looks, as path templates.
    .PARAMETER Path
        The path.
    .PARAMETER View
        New-DFAccessView's result.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowEmptyCollection()][string[]]$Looks = @(), [Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][pscustomobject]$View)
    foreach ($template in $Looks) {
        if ((Expand-DFNativePath $template) -ne $Path) { continue }
        if ($template -cnotmatch '^\$\{XDG_(\w+)_HOME\}') { return $true }
        if (Test-DFVariableElsewhere -Name "XDG_$($Matches[1])_HOME" -Value (Get-DFXdgPath $Matches[1]) -Same -View $View) { return $true }
    }
    $false
}

function Format-DFProfilePath {
    <#
    .SYNOPSIS
        A path as PowerShell source, for a line in a profile: with $HOME when it's below your home folder, and safe for every name a folder can have.
    .PARAMETER Path
        A full path.
    .PARAMETER Before
        Text that goes before it, in the same quotes.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [string]$Before)
    if ($Path -ne $HOME -and -not $Path.StartsWith($HOME + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { return ConvertTo-DFPowerShellLiteral -Value "$Before$Path" -Quoted }
    # A dollar sign, a backtick, and every character that PowerShell takes for a double quote.
    "`"$Before`$HOME$([regex]::Replace($Path.Substring($HOME.Length), '[`$"\u201C\u201D\u201E]', '`$0'))`""
}

function New-DFAccessItem {
    <#
    .SYNOPSIS
        One thing to do so that a program goes on finding something: a line for your profile, a command for your Windows account, or a text where no line can do it.
    .PARAMETER Tool
        The tool's name.
    .PARAMETER Kind
        variable, function, command, copy, unknown, folder or loads.
    .PARAMETER Name
        The variable or the function.
    .PARAMETER Path
        What the program has to find.
    .PARAMETER State
        There or Unreachable.
    .PARAMETER Line
        For your profile.
    .PARAMETER Account
        For programs that you don't start from PowerShell; empty when nothing like that exists.
    .PARAMETER Text
        What to know or do where there's no line.
    .OUTPUTS
        pscustomobject with those fields.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Tool, [Parameter(Mandatory)][string]$Kind, [string]$Name, [string]$Path, [string]$State = 'There', [string]$Line, [string]$Account, [string]$Text)
    [pscustomobject]@{ Tool = $Tool; Kind = $Kind; Name = $Name; Path = $Path; State = $State; Line = $Line; Account = $Account; Text = $Text }
}

function New-DFSettingsItem {
    <#
    .SYNOPSIS
        New-DFAccessItem's result for one file or folder with settings.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Way
        Get-DFSettingsWay's result.
    .PARAMETER Path
        Where it is.
    .PARAMETER State
        There or Unreachable.
    .OUTPUTS
        pscustomobject.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Way, [Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$State)
    $common = @{ Tool = $Tool.name; Kind = $Way.Kind; Name = $Way.Name; Path = $Path; State = $State }
    switch ($Way.Kind) {
        'variable' {
            $value = Format-DFProfilePath -Path $Way.Value
            New-DFAccessItem @common -Line "`$Env:$($Way.Name) = $value" -Account "[Environment]::SetEnvironmentVariable('$($Way.Name)', $value, 'User')"
        }
        'function' {
            # By its file name, so that the function doesn't call itself.
            $arguments = foreach ($argument in $Way.Value) { if ($argument -eq '{file}') { Format-DFProfilePath -Path $Path } else { ConvertTo-DFPowerShellLiteral -Value $argument } }
            New-DFAccessItem @common -Line "function $($Way.Name) { $($Tool.executable) $arguments @args }"
        }
        'command' { New-DFAccessItem @common -Line $Way.Value.Replace('{path}', (Format-DFProfilePath -Path $Path)) }
        'copy' { New-DFAccessItem @common -Text "$($Tool.name) only looks at $(Format-DFHomePath (Expand-DFNativePath $Way.Looks[0])). To keep using $(Format-DFHomePath $Path), copy it there" }
        default { New-DFAccessItem @common -Text "DotForge doesn't know how $($Tool.name) finds $(Format-DFHomePath $Path) without it. Its documentation says where it looks" }
    }
}

function New-DFFolderItem {
    <#
    .SYNOPSIS
        New-DFAccessItem's result for a folder with programs, or for programs that are only found once a package manager has loaded.
    .PARAMETER Tool
        The released tool's name.
    .PARAMETER Folder
        The folder.
    .PARAMETER First
        It has to come before the folder with another copy.
    .PARAMETER Manager
        Instead of a folder: what has to be loaded first.
    .PARAMETER What
        With Manager: what PowerShell finds then.
    .OUTPUTS
        pscustomobject.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Tool, [string]$Folder, [switch]$First, [string]$Manager, [string]$What)
    if ($Manager) {
        return New-DFAccessItem -Tool $Tool -Kind loads -Name $Manager -Text "PowerShell only finds $What after $Manager has loaded. Without DotForge, your profile has to do that, as $Manager's documentation says"
    }
    $line = if ($First) { "`$Env:Path = $(Format-DFProfilePath -Path $Folder) + ';' + `$Env:Path" } else { "`$Env:Path += $(Format-DFProfilePath -Path $Folder -Before ';')" }
    New-DFAccessItem -Tool $Tool -Kind folder -Path $Folder -Line $line
}

function Test-DFShellFolder {
    <#
    .SYNOPSIS
        Whether a folder is a link, as fnm makes one for each shell. It's gone with the shell.
    .PARAMETER Path
        The folder.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    try { [bool][IO.DirectoryInfo]::new($Path).LinkTarget } catch { $false }
}

function Get-DFManagerPlace {
    <#
    .SYNOPSIS
        Where a package manager puts programs, when PowerShell finds them only after it has loaded.
    .PARAMETER Name
        The manager.
    .PARAMETER View
        New-DFAccessView's result.
    .OUTPUTS
        pscustomobject: Folders; Known (one of them is on the Path without DotForge). Nothing for a tool that isn't such a manager.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][pscustomobject]$View)
    $managers = @($View.Finder.Source.Values | ForEach-Object { $_ } | Where-Object { $_.Tool.name -eq $Name })
    if (-not $managers) { return }
    $folders = [string[]]@($managers | ForEach-Object { Get-DFManagerFolder -Manager $_ -Finder $View.Finder } | Where-Object { $_ } | Select-Object -Unique)
    [pscustomobject]@{ Folders = $folders; Known = @($View.Folders | Where-Object { Test-DFPathWithin -Path $_ -Folder $folders }).Count -gt 0 }
}

function Test-DFPathWithin {
    <#
    .SYNOPSIS
        Whether a path is one of some folders, or inside one.
    .PARAMETER Path
        The path.
    .PARAMETER Folder
        The folders.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path, [AllowEmptyCollection()][string[]]$Folder = @())
    foreach ($one in $Folder) { if ($Path -eq $one -or $Path.StartsWith("$one$([IO.Path]::DirectorySeparatorChar)", [StringComparison]::OrdinalIgnoreCase)) { return $true } }
    $false
}

function Get-DFReleaseProgramFolder {
    <#
    .SYNOPSIS
        What to do when PowerShell finds a released program only because of DotForge.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry.
    .PARAMETER View
        New-DFAccessView's result.
    .OUTPUTS
        New-DFFolderItem's result, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [Parameter(Mandatory)][pscustomobject]$View)
    if ($Tool.type -eq 'module') { return }
    $noted = if ($Entry['programFolder']) { ConvertTo-DFPath $Entry['programFolder'] }
    $needs = @($Entry['needs'] | Where-Object { $_ })
    # The noted folder first: a shell that didn't load the tool doesn't have it on its Path.
    $copies = @(
        if ($noted -and (Get-DFPlaceState -Path ([IO.Path]::Combine($noted, $Tool.executable))) -ne 'Gone') { $noted }
        Get-Command -Name $Tool.executable -CommandType Application -All -ErrorAction Ignore | Where-Object { [IO.Path]::IsPathFullyQualified("$($_.Source)") } | ForEach-Object { ConvertTo-DFPath ([IO.Path]::GetDirectoryName($_.Source)) }
    )
    $known = @($copies | Where-Object { $_ -in $View.Folders -or (Get-DFRealPath -Path $_) -in $View.Folders })
    if (-not $copies) {
        foreach ($manager in $needs) {
            $place = Get-DFManagerPlace -Name $manager -View $View
            if (-not $place -or $place.Known) { continue }
            $folder = $place.Folders | Where-Object { (Get-DFPlaceState -Path ([IO.Path]::Combine($_, $Tool.executable))) -eq 'There' } | Select-Object -First 1
            if ($folder) { return New-DFFolderItem -Tool $Tool.name -Folder $folder }
            return New-DFFolderItem -Tool $Tool.name -Manager $manager -What $Tool.name
        }
        return
    }
    if ($copies[0] -in $known) { return }
    # PowerShell finds another copy then, unless setup chose this one because the other can't be used.
    if ($known) { if ($copies[0] -eq $noted) { New-DFFolderItem -Tool $Tool.name -Folder $noted -First }; return }
    if (-not (Test-DFShellFolder -Path $copies[0])) { return New-DFFolderItem -Tool $Tool.name -Folder $copies[0] }
    if ($needs) { New-DFFolderItem -Tool $Tool.name -Manager $needs[0] -What $Tool.name } else { New-DFFolderItem -Tool $Tool.name -Folder (Get-DFRealPath -Path $copies[0]) }
}

function Get-DFReleaseManagerFolder {
    <#
    .SYNOPSIS
        What to do when PowerShell finds what you installed with a released package manager only because of DotForge.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER View
        New-DFAccessView's result.
    .OUTPUTS
        New-DFFolderItem's results, or nothing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$View)
    $place = Get-DFManagerPlace -Name $Tool.name -View $View
    if (-not $place -or $place.Known) { return }
    $here = @($Env:Path -split [IO.Path]::PathSeparator | Where-Object { $_ -and [IO.Path]::IsPathFullyQualified($_) } | ForEach-Object { ConvertTo-DFPath $_ } | Select-Object -Unique |
            Where-Object { Test-DFPathWithin -Path (Get-DFRealPath -Path $_) -Folder $place.Folders })
    foreach ($folder in $here | Where-Object { -not (Test-DFShellFolder -Path $_) }) { New-DFFolderItem -Tool $Tool.name -Folder $folder }
    # Not loaded in this shell: its folder alone doesn't say where in it the programs are.
    $unloaded = -not $here -and @($place.Folders | Where-Object { (Get-DFPlaceState -Path $_) -ne 'Gone' })
    if ($unloaded -or @($here | Where-Object { Test-DFShellFolder -Path $_ })) { New-DFFolderItem -Tool $Tool.name -Manager $Tool.name -What "what you installed with $($Tool.name)" }
}

function Get-DFReleaseAccess {
    <#
    .SYNOPSIS
        What you have to do so that a released tool goes on finding your settings and data, and PowerShell the program. Changes nothing.
    .DESCRIPTION
        Nothing for what the program finds by itself: in its own folder, at a
        place where it looks anyway, or through a variable that is set without
        DotForge. Nothing either for a cache and for a place where nothing is.
        Asks Windows for names, and never looks inside a folder.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry.
    .PARAMETER Change
        What the release changes (Get-DFReleaseChange): what it removes needs no line.
    .PARAMETER ToolDb
        Every tool record.
    .PARAMETER View
        New-DFAccessView's result, when it was made already.
    .OUTPUTS
        New-DFAccessItem's results.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][System.Collections.IDictionary]$Entry, [AllowEmptyCollection()][object[]]$Change = @(), [Parameter(Mandatory)][hashtable]$ToolDb,
        [pscustomobject]$View = (New-DFAccessView -ToolDb $ToolDb))
    $linked = @($Entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'link' } | ForEach-Object { $_['key'] })
    $gone = @($Change | Where-Object Do -eq 'Undo' | ForEach-Object { $_.Key })
    $items = @(
        foreach ($place in Get-DFSettingsPlace -Tool $Tool) {
            $location = if ($Entry['locations']) { $Entry['locations'][$place.Key] }
            # Linked to what you had, or a folder that the program uses whatever it's told: it finds those alone.
            if ($place.Key -in $linked -or ($location -and $location['how'] -in 'link', 'program')) { continue }
            $path = if ($location) { ConvertTo-DFPath $location['path'] } else { $place.Path }
            $way = Get-DFSettingsWay -Tool $Tool -Place $place -Path $path
            if ($path -in $gone -or $way.Kind -eq 'none' -or (Test-DFLooksThere -Looks $way.Looks -Path $path -View $View)) { continue }
            if ($way.Kind -eq 'variable' -and (Test-DFVariableElsewhere -Name $way.Name -Value $way.Value -Same:($way.Name -cmatch '^XDG_') -View $View)) { continue }
            $state = Get-DFPlaceState -Path $path
            if ($state -ne 'Gone') { New-DFSettingsItem -Tool $Tool -Way $way -Path $path -State $state }
        }
        Get-DFReleaseProgramFolder -Tool $Tool -Entry $Entry -View $View
        Get-DFReleaseManagerFolder -Tool $Tool -View $View
    )
    # Once each: a package manager's own program can be in the folder with what it installs.
    $seen = [Collections.Generic.HashSet[string]]::new()
    $items | Where-Object { $seen.Add("$($_.Line)$($_.Text)") -and (-not $_.Line -or $_.Line -notin $View.Profile.Lines) }
}

function Get-DFLeavingAccess {
    <#
    .SYNOPSIS
        What to do for your other programs when you take DotForge out of your profile: it sets the XDG folders in every shell, and adds the Bin folder to Path.
    .DESCRIPTION
        One line for each folder that exists and whose variable isn't set
        without DotForge. None for the cache: programs fill a new one. One for
        the Bin folder, where some installers put programs.
    .PARAMETER View
        New-DFAccessView's result.
    .OUTPUTS
        New-DFAccessItem's results, without a tool's name.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$View)
    foreach ($kind in 'CONFIG', 'DATA', 'STATE') {
        $path = Get-DFXdgPath $kind
        if (Test-DFVariableElsewhere -Name "XDG_${kind}_HOME" -Value $path -Same -View $View) { continue }
        $state = Get-DFPlaceState -Path $path
        if ($state -eq 'Gone') { continue }
        $way = [pscustomobject]@{ Kind = 'variable'; Name = "XDG_${kind}_HOME"; Value = $path; Looks = [string[]]@() }
        $item = New-DFSettingsItem -Tool ([pscustomobject]@{ name = 'your other programs' }) -Way $way -Path $path -State $state
        if ($item.Line -notin $View.Profile.Lines) { $item.Tool = ''; $item }
    }
    $bin = Get-DFXdgPath Bin
    if ($bin -in $View.Folders -or (Get-DFPlaceState -Path $bin) -eq 'Gone') { return }
    $item = New-DFFolderItem -Tool 'your other programs' -Folder $bin
    if ($item.Line -notin $View.Profile.Lines) { $item.Tool = ''; $item }
}
