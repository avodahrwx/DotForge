#Requires -Version 7.2

# A record's verify checks: paths that exist once the tool is usable. Install-DFTool records a tool
# whose check fails as needs-action; it still loads, and says what is missing.

function Resolve-DFToolCheckPath {
    <#
    .SYNOPSIS
        The path of a verify check on this PC: under the tool's own variable when you set that to another place.
    .PARAMETER Tool
        A normalized tool record.
    .PARAMETER Path
        The check's path template.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$Tool, [Parameter(Mandatory)][string]$Path)
    $full = Expand-DFXdgPath $Path
    if ([IO.Path]::IsPathFullyQualified($full)) { $full = ConvertTo-DFPath $full }
    foreach ($variable in @(if ($Tool.xdg?.vars) { $Tool.xdg.vars.PSObject.Properties | Where-Object { $_.Value } })) {
        $current = [Environment]::GetEnvironmentVariable($variable.Name, 'Process')
        if (-not $current -or -not [IO.Path]::IsPathFullyQualified($current)) { continue }
        $root = ConvertTo-DFPath (Expand-DFXdgPath "$($variable.Value)")
        if ($full -eq $root) { return ConvertTo-DFPath $current }
        if ($full.StartsWith($root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
            return (ConvertTo-DFPath $current) + $full.Substring($root.Length)
        }
    }
    $full
}

function Test-DFToolCheckPath {
    <#
    .SYNOPSIS
        Whether a path exists. A link whose target is gone doesn't count.
    .PARAMETER Path
        The path.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)
    $isFolder = [IO.Directory]::Exists($Path)
    if (-not $isFolder -and -not [IO.File]::Exists($Path)) { return $false }
    try {
        $target = if ($isFolder) { [IO.Directory]::ResolveLinkTarget($Path, $true) } else { [IO.File]::ResolveLinkTarget($Path, $true) }
        -not $target -or $target.Exists
    } catch { $true }   # a link that can't be read isn't proof that something is missing
}

function Get-DFFailedToolCheck {
    <#
    .SYNOPSIS
        A tool's verify checks whose path doesn't exist. Runs nothing.
    .PARAMETER Tool
        A normalized tool record.
    .OUTPUTS
        pscustomobject per failed check: Tool, Message, Finish ({ tool; source } or $null), Advice (the message, and what fixes it).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Tool)
    foreach ($check in $Tool.verify) {
        if (Test-DFToolCheckPath -Path (Resolve-DFToolCheckPath -Tool $Tool -Path $check.path)) { continue }
        $fix = if ($check.finish) { "; Install-DFTool $($Tool.name) can install $($check.finish.tool) from $($check.finish.source)" }
        [pscustomobject]@{ Tool = $Tool.name; Message = $check.message; Finish = $check.finish; Advice = "$($check.message)$fix" }
    }
}

function Update-DFToolCheckStatus {
    <#
    .SYNOPSIS
        Sets NeedsAction, and its line in Detail, on the status of each loaded tool, from its checks as they are now.
    .PARAMETER Recorded
        Test only tools recorded as needs-action: a load tests no others.
    .OUTPUTS
        None.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes only session state.')]
    [CmdletBinding()]
    param([switch]$Recorded)
    if (-not $script:DFSessionStatus) { return }
    $entries = if ($Recorded) { (Get-DFMachineRecordState).Tools }
    foreach ($status in $script:DFSessionStatus.Values) {
        $tool = $script:DFSessionToolDb[$status.Name]
        if (-not $tool -or -not $tool.verify.Count) { continue }
        if ($Recorded -and -not ($entries -and $entries.ContainsKey($status.Name) -and $entries[$status.Name]['state'] -eq 'needs-action')) { continue }
        if ($status.NeedsAction) { $null = $status.DetailItems.Remove("needs action: $($status.NeedsAction)") }
        $status.NeedsAction = if ($status.State -eq 'Active') { @(Get-DFFailedToolCheck -Tool $tool | ForEach-Object { $_.Advice }) -join '. ' } else { '' }
        if ($status.NeedsAction) { Add-DFToolStatusDetail -Status $status -Text "needs action: $($status.NeedsAction)" }
    }
}
