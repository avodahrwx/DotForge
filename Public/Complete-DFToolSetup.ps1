#Requires -Version 7.2

function Complete-DFToolSetup {
    <#
    .SYNOPSIS
        Records that a tool's one-time setup has completed successfully.
    .DESCRIPTION
        Call this from a Tools/<name>.setup.ps1 companion as its own last
        line, only once the script's work has actually succeeded. Merges an
        entry for -Name into the machine record,
        $XDG_STATE_HOME/dotforge/tools.json, recording the UTC time it
        ran and what it changed (-Actions).

        Register-DFTool checks this state before dot-sourcing a tool's
        Tools/<name>.setup.ps1 again, so once an entry exists for a tool, its
        setup script is skipped on every future Register-DFTool call --
        forever, until the record is deleted or the entry is removed.
        Notes added with Add-DFToolSetupNote (or declared in setup.notes) are
        recorded with it and printed once at the end of the load. See
        docs/superpowers/specs/2026-09-04-tool-setup-lifecycle-design.md.
    .PARAMETER Name
        The tool name this setup record belongs to (matches the "name" field
        in the tool's Tools/<name>.json).
    .PARAMETER Actions
        Objects describing what the setup changed. DotForge knows two kinds:
        @{ type = 'gitConfigInclude'; path = '...'; made = $true } and
        @{ type = 'seedConfig'; path = '...'; created = $true }. Say $false
        when the line or file was there already: then it's the user's, and
        DotForge never changes or removes it. Left out, it counts as not
        known, which is treated the same. When setup runs again, what was
        noted the first time stays. Any other object is recorded as it is.
        Defaults to an empty array.
    .EXAMPLE
        Complete-DFToolSetup -Name 'delta' -Actions @(
            @{ type = 'gitConfigInclude'; path = $resolvedIncludePath; made = $added }
        )

        Records that delta's setup ran, and whether it added the line or found it there.
    .EXAMPLE
        Complete-DFToolSetup -Name 'mdv'

        Records that mdv's setup ran, with no actions to report.
    .OUTPUTS
        None. Writes $XDG_STATE_HOME\dotforge\tools.json (atomically,
        through a temp file). Throws, and writes nothing, when that file
        exists but can't be read.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/writing-a-tool.md
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [object[]]$Actions = @()
    )
    $refusal = Get-DFInputRefusal -Invocation $MyInvocation -Name $Name
    if ($refusal) { Write-Error $refusal; return }

    $setup = [PSCustomObject]@{
        ranAt   = (Get-Date).ToUniversalTime().ToString('o')
        actions = @(@(Get-DFPendingSeedAction -Name $Name) + @($Actions))
        notes   = [string[]]@(Get-DFPendingSetupNote -Name $Name)
    }
    Update-DFMachineRecord {
        param([hashtable]$Tools)
        Set-DFEntrySetup -Entry (Get-DFMachineRecordEntry -Tools $Tools -Name $Name) -Setup $setup
    }
    Clear-DFPendingSeedAction -Name $Name
    Publish-DFSetupNote -Name $Name
}
