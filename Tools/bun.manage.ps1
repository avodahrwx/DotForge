#Requires -Version 7.2

function Get-DFBunInstalled {
    <#
    .SYNOPSIS
        Lists globally installed bun packages.
    .DESCRIPTION
        Queries the bun package manager for globally installed packages using
        `bun pm ls -g` and returns normalized package status objects.
    .PARAMETER Manager
        The manager's tool record.
    .EXAMPLE
        Get-DFBunInstalled -Manager $script:Mgr

        Returns installed bun packages as [pscustomobject]@{ Id; Installed; Available }.
    .OUTPUTS
        [pscustomobject] -- Objects with Id, Installed, Available.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$Manager)

    $r = Invoke-DFManagerCommand -Operation list -Manager $Manager -Argv @('bun', 'pm', 'ls', '-g')
    # Without packages bun still answers ("0 installed") and exits with 0, so this is a failure, not an empty list.
    if ($r.ExitCode -ne 0) { throw "bun couldn't list its packages (exit code $($r.ExitCode))" }
    if ([string]::IsNullOrWhiteSpace($r.Output)) { return @() }

    $lines = $r.Output -split '\r?\n'
    $rows = [System.Collections.Generic.List[pscustomobject]]::new()

    foreach ($line in $lines) {
        # The last word only: on a console that isn't UTF-8, the tree lines before it arrive as letters.
        if ($line -match '(?:^|\s)(?<Id>@?[^\s@]+)@(?<Version>\S+)\s*$') {
            $rows.Add([pscustomobject]@{ Id = $Matches.Id; Installed = $Matches.Version; Available = $null })
        }
    }

    $rows.ToArray()
}