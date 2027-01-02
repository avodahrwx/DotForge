#Requires -Version 7.2

# One program can come from many sources, and not every build takes the folder DotForge gives it. A
# record's xdg.folderCheck asks the program itself, so its source and version don't matter.

function Get-DFProgramFolder {
    <#
    .SYNOPSIS
        Which copy of a tool on PATH DotForge can set up, and whether that copy uses the folder it is given.
    .DESCRIPTION
        Starts each copy, in PATH order, with the tool's variable set to a
        folder that doesn't exist, and reads which folder it reports. Your own
        folders are never named to it. The first copy that works is the answer.
    .PARAMETER Tool
        A normalized tool record with an xdg.folderCheck.
    .OUTPUTS
        pscustomobject: Status (Follows: uses the folder it is given; Own:
        always uses its own; Unusable: can't use a Windows folder; Unknown: no
        clear answer; None: no copy found); Program; Folder (Own only).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $check = $Tool.xdg.folderCheck
    # Plain letters and outside the home folder: a user name can't get garbled on the way back.
    $asked = Join-Path ([IO.Path]::GetPathRoot([Environment]::SystemDirectory)) 'dotforge-folder-check'
    $rest = [System.Collections.Generic.List[object]]::new()
    foreach ($program in @((Get-Command -Name $Tool.executable -All -CommandType Application -ErrorAction Ignore).Source | Select-Object -Unique)) {
        $result = [pscustomobject]@{ Status = 'Unknown'; Program = $program; Folder = '' }
        $output = Invoke-DFFolderCheck -Program $program -Argument $check.args -Variable $check.variable -Folder $asked
        $match = [regex]::Match("$output", $check.match, 'Multiline')
        if ($match.Success) {
            $folder = $match.Groups['folder'].Value.Trim()
            # Git's Unix programs report /c/…, or the folder pasted onto the current one.
            if ($folder -notmatch '^([A-Za-z]:[\\/]|\\\\)') { $result.Status = 'Unusable' }
            else {
                $folder = ConvertTo-DFPath $folder
                $result.Status = if ($folder -eq $asked) { 'Follows' } else { 'Own' }
                if ($result.Status -eq 'Own') { $result.Folder = $folder }
            }
        }
        if ($result.Status -in 'Follows', 'Own') { return $result }
        $rest.Add($result)
    }
    if (-not $rest.Count) { return [pscustomobject]@{ Status = 'None'; Program = ''; Folder = '' } }
    # No clear answer isn't the same as a no: it's reported before a copy that can't work.
    @($rest | Where-Object Status -eq 'Unknown') + @($rest) | Select-Object -First 1
}

function Invoke-DFFolderCheck {
    <#
    .SYNOPSIS
        Runs a program with one variable changed, and returns what it prints. The place tests stand in for.
    .PARAMETER Program
        Its full path.
    .PARAMETER Argument
        Its arguments.
    .PARAMETER Variable
        The variable to set, for this program only.
    .PARAMETER Folder
        The variable's value.
    .PARAMETER TimeoutSeconds
        When to stop waiting, and stop the program.
    .OUTPUTS
        System.String; empty when it can't be started, fails or takes too long.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Program,
        [AllowEmptyCollection()][string[]]$Argument = @(),
        [Parameter(Mandatory)][string]$Variable,
        [Parameter(Mandatory)][string]$Folder,
        [int]$TimeoutSeconds = 10
    )
    $start = [Diagnostics.ProcessStartInfo]::new($Program)
    foreach ($item in $Argument) { $start.ArgumentList.Add($item) }
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.Environment[$Variable] = $Folder
    $process = $null
    try {
        $process = [Diagnostics.Process]::Start($start)
        $process.StandardInput.Close()
        $output = $process.StandardOutput.ReadToEndAsync()
        $null = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) { $process.Kill($true); return '' }
        if ($process.ExitCode -ne 0 -or -not $output.Wait(2000)) { return '' }
        $output.Result
    } catch {
        Write-Verbose "DotForge: couldn't run $Program ($($_.Exception.Message))"
        ''
    } finally { if ($process) { $process.Dispose() } }
}

function Get-DFProgramFolderProblem {
    <#
    .SYNOPSIS
        Why a tool can't be set up with the copy that was found. Nothing when it can.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Found
        Get-DFProgramFolder's result.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][pscustomobject]$Found)
    switch ($Found.Status) {
        'Unusable' { "$($Found.Program) can't use a Windows folder, so DotForge can't set it up. Open a new shell if you just installed another copy, or install one with Install-DFTool $($Tool.name)" }
        'Unknown' { "couldn't find out which folder $($Found.Program) uses, so nothing was changed. Run it with $($Tool.xdg.folderCheck.args -join ' ') to see whether it works" }
    }
}

function Get-DFNamedProgram {
    <#
    .SYNOPSIS
        The full path of a tool's own program when another tool brings a copy with the same name (notBeside).
    .DESCRIPTION
        psmux installs a tmux.exe beside its psmux.exe, for example. Each
        copy on PATH is looked at in order, a shim as the program it starts,
        and then the tool's programFolders. One that lies beside a notBeside
        file is the other tool's.
    .PARAMETER Tool
        A normalized tool record with notBeside.
    .OUTPUTS
        System.String; empty when only the other tool's copy, or none, is there.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $copies = @((Get-Command -Name $Tool.executable -All -CommandType Application -ErrorAction Ignore).Source | Where-Object { $_ } | ForEach-Object { Resolve-DFExecutableTarget -Path $_ })
    $copies += @(foreach ($template in $Tool.programFolders) { $folder = Expand-DFNativePath $template; if ($folder) { Join-Path $folder $Tool.executable } })
    foreach ($copy in $copies) {
        if (-not (Test-Path -LiteralPath $copy -PathType Leaf)) { continue }
        if (-not (Test-DFOtherToolProgram -Tool $Tool -Program $copy)) { return ConvertTo-DFPath $copy }
    }
    ''
}

function Find-DFUnlistedProgramFolder {
    <#
    .SYNOPSIS
        The folder that holds a tool's program when it isn't on PATH: some installers don't put it there.
    .PARAMETER Tool
        A normalized tool record; its programFolders say where to look.
    .OUTPUTS
        System.String; empty when the program is on PATH, or in none of those folders.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    if (-not $Tool.programFolders -or (Test-DFToolFound -Tool $Tool -Force)) { return '' }
    foreach ($template in $Tool.programFolders) {
        $folder = Expand-DFNativePath $template
        if ($folder -and (Test-Path -LiteralPath (Join-Path $folder $Tool.executable) -PathType Leaf)) { return $folder }
    }
    ''
}

function Test-DFToolInstalled {
    <#
    .SYNOPSIS
        Whether a tool is installed, looked up again: also in a folder that isn't on PATH, and not when it can't use a Windows folder or is another app's.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    if ($Tool.notBeside) { return [bool](Get-DFNamedProgram -Tool $Tool) }
    if (-not (Test-DFToolFound -Tool $Tool -Force) -or (Test-DFOtherAppOnly -Tool $Tool)) { return [bool](Find-DFUnlistedProgramFolder -Tool $Tool) }
    -not $Tool.xdg?.folderCheck -or (Get-DFProgramFolder -Tool $Tool).Status -ne 'Unusable'
}

function Test-DFOtherAppOnly {
    <#
    .SYNOPSIS
        Whether the only program with a tool's name on PATH belongs to another Windows app: NanaZip has a 7z.exe of its own.
    .DESCRIPTION
        Only setup and the status ask this. A load doesn't look whose app a file is.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    if ($Tool.type -eq 'module') { return $false }
    $copies = @((Find-DFProgramCopy -Name $Tool.executable -Folder @(Get-DFSearchFolder -AsShell))[$Tool.executable])
    [bool]$copies -and -not @($copies | Where-Object { (Get-DFAppAliasKind -AppAlias $Tool.appAlias -Path $_) -ne 'Other' })
}

function Get-DFQuotedProgram {
    <#
    .SYNOPSIS
        A tool's program in a PATH folder that is written in quotes: it's installed, and PowerShell finds nothing there.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        System.String: the program's full path; empty when there is none.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    if ($Tool.type -eq 'module') { return '' }
    $searched = @(Get-DFSearchFolder -AsShell)
    $quoted = @(Get-DFSearchFolder | Where-Object { $_ -notin $searched })
    if (-not $quoted) { return '' }
    foreach ($copy in (Find-DFProgramCopy -Name $Tool.executable -Folder $quoted)[$Tool.executable]) {
        $program = Resolve-DFExecutableTarget -Path $copy
        if ($program -and -not (Get-DFAppAliasKind -AppAlias $Tool.appAlias -Path $copy) -and -not (Test-DFOtherToolProgram -Tool $Tool -Program $program)) { return $copy }
    }
    ''
}

function Test-DFToolPresent {
    <#
    .SYNOPSIS
        Whether a tool is on this PC, loaded or not: one that is only found with its package manager is looked up with that manager loaded.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER ToolsPath
        Tools folder, when not the module's.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [string]$ToolsPath)
    if (Test-DFToolInstalled -Tool $Tool) { return $true }
    $pathArgs = if ($ToolsPath) { @{ ToolsPath = $ToolsPath } } else { @{} }
    (Enable-DFToolNeed -Tool $Tool @pathArgs) -and (Test-DFToolInstalled -Tool $Tool)
}

function Get-DFOwnFolder {
    <#
    .SYNOPSIS
        The folder a tool's machine record entry says the program always uses, whatever it is told. Nothing for most tools.
    .PARAMETER Entry
        The entry.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Entry)
    if (-not $Entry['locations']) { return }
    foreach ($location in $Entry['locations'].Values) { if ($location['how'] -eq 'program') { return $location['path'] } }
}

function Get-DFSetupProgram {
    <#
    .SYNOPSIS
        The full path of the program DotForge sets up: the one a shim starts, and never a copy that can't be used.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        System.String; empty when there is no such program.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    if ($Tool.notBeside) { return Get-DFNamedProgram -Tool $Tool }
    if (-not $Tool.xdg?.folderCheck) { $program = Get-DFProgramFile -Tool $Tool }
    else {
        $found = Get-DFProgramFolder -Tool $Tool
        $program = if ($found.Status -in 'Follows', 'Own') { Resolve-DFExecutableTarget -Path $found.Program }
    }
    if ($program) { ConvertTo-DFPath $program } else { '' }
}

function Set-DFSetupProgramFirst {
    <#
    .SYNOPSIS
        Makes shells find the program that was set up: when its folder isn't on PATH, or a copy that can't be used comes first.
    .DESCRIPTION
        Records the program's folder (programFolder), which a load then puts
        first on PATH (Add-DFRecordedProgramFolder). A folder recorded before stays while the program is
        there: it's the reason this shell finds the right copy.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        None. Throws when the machine record can't be changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Invoke-DFToolSetupPlan stops before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    if (-not $Tool.notBeside) {
        if ($Tool.programFolders) { Save-DFUnlistedProgramFolder -Tool $Tool; return }
        if (-not $Tool.xdg?.folderCheck) { return }
    }
    $program = Get-DFSetupProgram -Tool $Tool
    if (-not $program) { return }
    $folder = Split-Path $program
    $recorded = (Get-DFSetupEntry -Name $Tool.name)['programFolder']
    $first = $recorded -eq $folder -or (Get-DFProgramFile -Tool $Tool | ForEach-Object { ConvertTo-DFPath $_ }) -ne $program
    if ($first) { Add-DFToPath -Dir $folder -Prepend }
    if ("$recorded" -eq $(if ($first) { $folder } else { '' })) { return }
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Tool.name
        if ($first) { $entry['programFolder'] = $folder } else { $entry.Remove('programFolder') }
    }
}

function Save-DFUnlistedProgramFolder {
    <#
    .SYNOPSIS
        Puts the folder of a program that isn't on PATH there for this shell, and records it for new ones.
    .DESCRIPTION
        A folder recorded before stays while it is what makes this shell find
        the program. It is forgotten once the program is gone from it.
    .PARAMETER Tool
        A normalized tool record with programFolders.
    .OUTPUTS
        None. Throws when the machine record can't be changed.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    $recorded = "$((Get-DFSetupEntry -Name $Tool.name)['programFolder'])"
    $folder = Find-DFUnlistedProgramFolder -Tool $Tool
    if ($folder) { Add-DFToPath -Dir $folder }
    elseif ($recorded -and (Test-Path -LiteralPath (Join-Path $recorded $Tool.executable) -PathType Leaf)) { return }
    if ($recorded -eq $folder) { return }
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Tool.name
        if ($folder) { $entry['programFolder'] = $folder } else { $entry.Remove('programFolder') }
    }
}
