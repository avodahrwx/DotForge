#Requires -Version 7.2

# The files a tool's record deploys (setup.deploy): DotForge's own, kept current, and recorded with
# their hash so that a copy you edited is noticed and kept.

function Get-DFSetupDeployFile {
    <#
    .SYNOPSIS
        The files a record deploys: where each goes and where it comes from. A folder stands for the files in it.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        pscustomobject per file: Path (still a template while the program it belongs beside isn't found), Source, Found.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [string]$ToolsPath)
    $folder = Get-DFToolFolder -Tool $Tool -Default $ToolsPath
    if (-not $Tool.setup?.deploy -or -not $folder) { return }
    $token = '${EXECUTABLE_DIR}'
    foreach ($entry in $Tool.setup.deploy.PSObject.Properties) {
        $target = $entry.Name
        $found = $true
        if ($target.StartsWith($token)) {
            $program = (Get-Command -Name $Tool.executable -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
            $found = [bool]$program
            if ($found) { $target = (Split-Path (Resolve-DFExecutableTarget -Path $program)) + $target.Substring($token.Length) }
        }
        if ($found) { $target = ConvertTo-DFPath (Expand-DFXdgPath $target) }
        $source = Join-Path $folder $entry.Value
        if (-not (Test-Path -LiteralPath $source -PathType Container)) { [pscustomobject]@{ Path = $target; Source = $source; Found = $found }; continue }
        foreach ($file in Get-ChildItem -LiteralPath $source -File | Sort-Object Name) {
            [pscustomobject]@{ Path = Join-Path $target $file.Name; Source = $file.FullName; Found = $found }
        }
    }
}

function Get-DFSetupDeploy {
    <#
    .SYNOPSIS
        The Deploy steps: files to copy or bring up to date. Changes nothing.
    .DESCRIPTION
        A file that is missing is copied, and one still as DotForge wrote it is
        updated. One that differs from both is yours: it is kept, and Notes
        says so. None for a tool in SkipSetup, or inside linked data.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Entry
        Its machine record entry; empty when it has none.
    .PARAMETER Links
        The tool's links.
    .PARAMETER ToolsPath
        The folder of a record that has none of its own.
    .OUTPUTS
        pscustomobject: Steps; Items ({ Path, Source, Hash } for each step); Current ({ path, hash } of the copies that are up to date); Unrecorded (one of those isn't recorded so); Notes.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Tool,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Entry,
        [AllowEmptyCollection()][object[]]$Links = @(),
        [string]$ToolsPath
    )
    $result = [pscustomobject]@{ Steps = [object[]]@(); Items = [object[]]@(); Current = [object[]]@(); Unrecorded = $false; Notes = [string[]]@() }
    if (-not $Tool.setup?.deploy -or $Tool.name -in @(Get-DFConfig SkipSetup)) { return $result }
    $recorded = @{}
    foreach ($artifact in $Entry['artifacts']) { if ($artifact -and $artifact['type'] -eq 'deployed') { $recorded[$artifact['path']] = $artifact['hash'] } }
    $items = [System.Collections.Generic.List[object]]::new()
    $current = [System.Collections.Generic.List[object]]::new()
    $notes = [System.Collections.Generic.List[string]]::new()
    foreach ($file in Get-DFSetupDeployFile -Tool $Tool -ToolsPath $ToolsPath) {
        if (Test-DFPathInLink -Path $file.Path -Links $Links) { continue }
        $hash = (Get-FileHash -LiteralPath $file.Source).Hash
        $item = [pscustomobject]@{ Path = $file.Path; Source = $file.Source; Hash = $hash }
        if (-not $file.Found -or -not (Test-Path -LiteralPath $file.Path)) { $items.Add($item); continue }
        $now = (Get-FileHash -LiteralPath $file.Path -ErrorAction Ignore)?.Hash
        if ($now -eq $hash) {
            $current.Add([pscustomobject]@{ path = $file.Path; hash = $hash })
            if ($recorded[$file.Path] -ne $hash) { $result.Unrecorded = $true }
        } elseif ($now -and $now -eq $recorded[$file.Path]) { $items.Add($item) }
        else { $notes.Add("your own $(Format-DFHomePath $file.Path)") }
    }
    $result.Items = $items.ToArray()
    $result.Current = $current.ToArray()
    $result.Notes = $notes.ToArray()
    $result.Steps = @(foreach ($item in $items) { New-DFSetupStep -Action Deploy -Path $item.Path -Text @($Tool.setup.deployText | Where-Object { $_ }) })
    $result
}

function Invoke-DFSetupDeploy {
    <#
    .SYNOPSIS
        Runs a plan's Deploy steps, recording each file with its hash.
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
    if ($now.Unrecorded) { Add-DFSetupDeployed -Name $Tool.name -File $now.Current }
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
        Add-DFSetupDeployed -Name $Tool.name -File ([pscustomobject]@{ path = $item.Path; hash = $item.Hash })
    }
}

function Add-DFSetupDeployed {
    <#
    .SYNOPSIS
        Records deployed files with their hashes, replacing what was recorded for the same paths.
    .PARAMETER Name
        The tool.
    .PARAMETER File
        Objects with path and hash.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][object[]]$File)
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        $entry = Get-DFMachineRecordEntry -Tools $Tools -Name $Name
        $kept = @($entry['artifacts'] | Where-Object { $_ -and $_['type'] -eq 'deployed' -and $_['path'] -notin $File.path })
        $new = @($File | ForEach-Object { [ordered]@{ type = 'deployed'; path = $_.path; hash = $_.hash } })
        Set-DFMachineRecordArtifact -Entry $entry -Group Deployed -Artifact ($kept + $new)
    }
}
