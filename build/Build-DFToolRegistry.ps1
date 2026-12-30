#Requires -Version 7.2
<#
.SYNOPSIS
    Builds data/tool-registry.json: every shipped tool record, validated and normalized.
.DESCRIPTION
    Startup reads tool records through Read-DFToolRecordFile, which uses this
    file's record when the JSON it reads hashes the same, and so skips parsing,
    validating and normalizing it. A record with schema errors or warnings
    fails the build. tests/ToolRegistry.Tests.ps1 fails when this file is stale.
.PARAMETER OutputPath
    Output file (default: data/tool-registry.json at the repo root).
.EXAMPLE
    ./build/Build-DFToolRegistry.ps1

    Regenerates data/tool-registry.json from Tools/*.json.
#>
[CmdletBinding()]
param([string]$OutputPath)

$repo = Split-Path $PSScriptRoot -Parent
if (-not $OutputPath) { $OutputPath = Join-Path $repo 'data' 'tool-registry.json' }
# Private functions aren't exported: load them the way the module does.
. (Join-Path $PSScriptRoot 'Get-DFSourceFile.ps1')
foreach ($f in Get-DFSourceFile) { . $f }

# What decides a tool's setup steps, as text: a change here means every PC has something to go through.
function Get-SetupText([pscustomobject]$Record, [string]$Folder) {
    $xdg = $Record.xdg; $setup = $Record.setup
    $deployed = @(if ($setup.deploy) { foreach ($entry in $setup.deploy.PSObject.Properties) {
        foreach ($file in Get-ChildItem (Join-Path $Folder $entry.Value) -File -Recurse | Sort-Object FullName) {
            "$($entry.Name)|$($file.Name)|$(Get-DFToolRecordHash -Text ([IO.File]::ReadAllText($file.FullName)))"
        }
    } })
    [ordered]@{
        name = $Record.name; method = $xdg.method; vars = $xdg.vars; dirs = $xdg.dirs; native = $xdg.native
        seeds = @(if ($setup.seed) { $setup.seed.PSObject.Properties.Name }); deployed = $deployed
        script = Test-Path (Join-Path $Folder "$($Record.name).setup.ps1"); desktop = $Record.desktop; desktopPath = $Record.desktopPath
    } | ConvertTo-Json -Depth 20 -Compress
}

$tools = [ordered]@{}
$setupText = [System.Text.StringBuilder]::new()
foreach ($f in Get-ChildItem (Join-Path $repo 'Tools') -Filter '*.json' | Sort-Object Name) {
    $text = [IO.File]::ReadAllText($f.FullName)
    $raw = $text | ConvertFrom-Json
    $schema = Test-DFToolSchema -Tool $raw
    if (-not $schema.Valid -or $schema.Warnings) {
        throw "Build-DFToolRegistry: $($f.Name): $(@($schema.Errors) + @($schema.Warnings) -join '; ')"
    }
    $record = ConvertTo-DFToolRecord $raw
    $tools[$f.BaseName] = [ordered]@{ sha256 = Get-DFToolRecordHash -Text $text; record = $record }
    $null = $setupText.AppendLine((Get-SetupText -Record $record -Folder $f.DirectoryName))
}
$json = [ordered]@{ schemaVersion = 1; setupVersion = (Get-DFToolRecordHash -Text $setupText.ToString()).Substring(0, 16); tools = $tools } | ConvertTo-Json -Depth 30
[IO.File]::WriteAllText($OutputPath, $json + "`n", [Text.UTF8Encoding]::new($false))
Write-Host "Wrote $OutputPath ($($tools.Count) tools)"
