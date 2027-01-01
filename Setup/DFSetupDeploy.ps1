#Requires -Version 7.2

# The files a tool's record deploys (setup.deploy). DotForge keeps those it made current, and records each with its hash, who made it and its dates,
# so that one you edited, replaced or had already is noticed and kept (Get-DFPieceOrigin).

function Expand-DFProgramPath {
    <#
    .SYNOPSIS
        A path from a tool's record with its folders filled in: ${XDG_..._HOME}, and ${EXECUTABLE_DIR} for the folder the program is in.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Template
        The path as the record has it.
    .OUTPUTS
        System.String; empty while the program it belongs beside isn't found.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][string]$Template)
    $token = '${EXECUTABLE_DIR}'
    if ($Template.StartsWith($token)) {
        $program = (Get-Command -Name $Tool.executable -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
        if (-not $program) { return '' }
        $Template = (Split-Path (Resolve-DFExecutableTarget -Path $program)) + $Template.Substring($token.Length)
    }
    ConvertTo-DFPath (Expand-DFXdgPath $Template)
}

function Get-DFSetupDeployFile {
    <#
    .SYNOPSIS
        The files a record deploys: where each goes and where it comes from. A folder stands for the files in it.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        pscustomobject per file: Path (still a template while the program it belongs beside isn't found), Source, Found, Beside (it goes beside the program).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [string]$ToolsPath)
    $folder = Get-DFToolFolder -Tool $Tool -Default $ToolsPath
    if (-not $Tool.setup?.deploy -or -not $folder) { return }
    foreach ($entry in $Tool.setup.deploy.PSObject.Properties) {
        $path = Expand-DFProgramPath -Tool $Tool -Template $entry.Name
        $found = [bool]$path
        $target = if ($found) { $path } else { $entry.Name }
        $beside = $entry.Name.StartsWith('${EXECUTABLE_DIR}')
        $source = Join-Path $folder $entry.Value
        if (-not (Test-Path -LiteralPath $source -PathType Container)) { [pscustomobject]@{ Path = $target; Source = $source; Found = $found; Beside = $beside }; continue }
        foreach ($file in Get-ChildItem -LiteralPath $source -File | Sort-Object Name) {
            [pscustomobject]@{ Path = Join-Path $target $file.Name; Source = $file.FullName; Found = $found; Beside = $beside }
        }
    }
}

function Get-DFSetupDeploy {
    <#
    .SYNOPSIS
        The Deploy steps: files to copy or bring up to date. Changes nothing.
    .DESCRIPTION
        A file that is missing is copied, and one that DotForge made and that is
        still as it left it is updated. Every other one is kept: Notes says so
        when it differs from DotForge's, and Remarks how to take a newer
        version. None for a tool in SkipSetup, or inside linked data.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry; empty when it has none.
    .PARAMETER Links
        The tool's links.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        pscustomobject: Steps; Items ({ Path, Source, Hash } for each step); Record (artifacts to note for files that are there already and the same); Unrecorded (there are some); Notes; Remarks; Newer (there is a newer version of a file that is kept).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Entry,
        [AllowEmptyCollection()][object[]]$Links = @(),
        [string]$ToolsPath
    )
    $result = [pscustomobject]@{ Steps = [object[]]@(); Items = [object[]]@(); Record = [object[]]@(); Unrecorded = $false; Notes = [string[]]@(); Remarks = [string[]]@(); Newer = $false }
    if (-not $Tool.setup?.deploy -or $Tool.name -in @(Get-DFConfig SkipSetup)) { return $result }
    $recorded = @{}
    foreach ($artifact in $Entry['artifacts']) { if ($artifact -and $artifact['type'] -eq 'deployed') { $recorded[$artifact['path']] = $artifact } }
    $items = [System.Collections.Generic.List[object]]::new()
    $record = [System.Collections.Generic.List[object]]::new()
    $notes = [System.Collections.Generic.List[string]]::new()
    $older = [System.Collections.Generic.List[object]]::new()
    foreach ($file in Get-DFSetupDeployFile -Tool $Tool -ToolsPath $ToolsPath) {
        if (Test-DFPathInLink -Path $file.Path -Links $Links) { continue }
        $hash = (Get-FileHash -LiteralPath $file.Source).Hash
        $item = [pscustomobject]@{ Path = $file.Path; Source = $file.Source; Hash = $hash }
        if (-not $file.Found -or -not (Test-Path -LiteralPath $file.Path)) { $items.Add($item); continue }
        $noted = $recorded[$file.Path]
        $now = (Get-FileHash -LiteralPath $file.Path -ErrorAction Ignore)?.Hash
        if ($now -eq $hash) {
            if ($noted -and $noted['hash'] -eq $hash) { continue }
            # It's the same as DotForge's, and DotForge didn't put it there. An older note that doesn't say who made the file isn't completed.
            $artifact = [ordered]@{ type = 'deployed'; path = $file.Path; hash = $hash }
            if (-not $noted -or $noted.Contains('made')) { $artifact['made'] = $false }
            $record.Add($artifact)
            continue
        }
        $origin = if ($noted -and $now -eq $noted['hash']) { Get-DFPieceOrigin -Artifact $noted }
        if ($origin -eq 'Made') { $items.Add($item) }
        elseif ($origin -in 'Found', 'Unknown', 'Replaced') { $older.Add([pscustomobject]@{ Path = $file.Path; Origin = $origin }) }
        elseif (-not $now) { $notes.Add("$(Format-DFHomePath $file.Path) as it is: it can't be read right now") }
        else { $notes.Add("your own $(Format-DFHomePath $file.Path)") }
    }
    foreach ($group in $older | Group-Object { "$(Split-Path $_.Path)|$($_.Origin)" }) { $notes.Add((Format-DFOlderFile -File $group.Group -Tool $Tool.name)) }
    if ($older.Count) {
        $result.Newer = $true
        $result.Remarks = @(if ($older.Count -eq 1) { "DotForge has a newer version of it. To use it: delete the file, then $(Get-DFSetupCommandName) $($Tool.name)" }
            else { "DotForge has newer versions of them. To use them: delete the files, then $(Get-DFSetupCommandName) $($Tool.name)" })
    }
    $result.Items = $items.ToArray()
    $result.Record = $record.ToArray()
    $result.Unrecorded = [bool]$record.Count
    $result.Notes = $notes.ToArray()
    $result.Steps = @(foreach ($item in $items) { New-DFSetupStep -Action Deploy -Path $item.Path -Text @($Tool.setup.deployText | Where-Object { $_ }) })
    $result
}

function Format-DFOlderFile {
    <#
    .SYNOPSIS
        Names the files of one folder that are kept though DotForge has newer ones, and says why: up to five by name.
    .PARAMETER File
        Objects with Path and Origin, all from one folder and with one origin.
    .PARAMETER Tool
        The tool.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object[]]$File, [Parameter(Mandatory)][string]$Tool)
    $why = Format-DFPieceOrigin -Origin $File[0].Origin -Tool $Tool -Many:($File.Count -gt 1)
    if ($File.Count -eq 1) { return "$(Format-DFHomePath $File[0].Path): $why" }
    $names = if ($File.Count -le 5) { Join-DFNameList -Name @($File | ForEach-Object { Split-Path $_.Path -Leaf }) } else { "$($File.Count) files" }
    "$names in $(Format-DFHomePath (Split-Path $File[0].Path)): $why"
}

function Invoke-DFSetupDeploy {
    <#
    .SYNOPSIS
        Runs a plan's Deploy steps, recording each file as made, with its hash and dates.
    .DESCRIPTION
        Looks again first: the program a file belongs beside may have been
        installed since the plan was made.
    .PARAMETER Tool
        The tool record.
    .PARAMETER Plan
        Its plan.
    .PARAMETER Run
        Invoke-DFToolSetupPlan's result; gets Step.
    .PARAMETER KeepReady
        See Start-DFSetupStep.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        None. Throws when a copy fails.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][pscustomobject]$Plan,
        [Parameter(Mandatory)][pscustomobject]$Run,
        [switch]$KeepReady,
        [string]$ToolsPath
    )
    $now = Get-DFSetupDeploy -Tool $Tool -Entry (Get-DFSetupEntry -Name $Tool.name) -Links $Plan.Links -ToolsPath $ToolsPath
    if ($now.Unrecorded) { Add-DFSetupDeployed -Name $Tool.name -Artifact $now.Record }
    # A repair copies only what it planned: the rest may be gone because you deleted it.
    $items = @($now.Items | Where-Object { $null -eq $Plan.Repair -or $_.Path -in $Plan.Steps.Path })
    foreach ($item in $items) {
        if (-not [IO.Path]::IsPathFullyQualified($item.Path)) {
            $Run.Step = "copy the files that go beside $($Tool.executable)"
            throw "$($Tool.executable) wasn't found; a new shell may find it"
        }
        Start-DFSetupStep -Step (New-DFSetupStep -Action Deploy -Path $item.Path) -Run $Run -KeepReady:$KeepReady -Undo (New-DFSetupUndoStep -Kind path -Path $item.Path -Tool $Tool.name)
        New-DFDirectory (Split-Path $item.Path) -ErrorAction Stop | Out-Null
        Invoke-DFSetupRetry { Copy-Item -LiteralPath $item.Source -Destination $item.Path -Force -ErrorAction Stop }
        Set-DFSetupUndoHash -Name $Tool.name
        # The dates as the file has them now: a file system can keep them less exactly.
        Add-DFSetupDeployed -Name $Tool.name -Artifact ([ordered]@{ type = 'deployed'; path = $item.Path; hash = $item.Hash; made = $true; stamp = Get-DFPieceStamp -Path $item.Path })
    }
}

function Add-DFSetupDeployed {
    <#
    .SYNOPSIS
        Records deployed files, replacing what was recorded for the same paths.
    .PARAMETER Name
        The tool.
    .PARAMETER Artifact
        Each with type, path and hash; made ($true: DotForge made it, $false: it was there already, absent: not known); stamp (Get-DFPieceStamp, for one DotForge made).
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][object[]]$Artifact)
    $paths = @($Artifact | ForEach-Object { $_['path'] })
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Name
        $kept = @($entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'deployed' -and $_['path'] -notin $paths })
        Set-DFMachineRecordArtifact -Entry $entry -Group Deployed -Artifact ($kept + $Artifact)
    }
}
