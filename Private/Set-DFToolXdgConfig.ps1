#Requires -Version 7.2

function Set-DFToolXdgConfig {
    <#
    .SYNOPSIS
        Applies one tool's xdg.method configuration: its variables, or a
        manual-instructions warning. Creates nothing.
    .DESCRIPTION
        Reads $Tool.xdg.method and dispatches accordingly: 'env' sets env
        vars from xdg.vars through Set-DFEnv (a value set outside DotForge is kept),
        each to the folder the machine record says the tool was set up with, else to its XDG default;
        'manual' warns with any instructions; 'wrapper' and 'default' are
        no-ops here (handled by a companion .ps1, or not needed at all). Folders
        and default config files are made by Install-DFTool, never here. A program
        folder setup recorded goes first on this shell's PATH: another copy, which
        can't be used, comes before it.
    .PARAMETER Tool
        The tool record (from the tool JSON database) to configure.
    .PARAMETER Skip
        Variables to leave unset: they point at the user's existing data, which the XDG location links to.
    .OUTPUTS
        None
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$Tool,
        [AllowEmptyCollection()][string[]]$Skip = @()
    )

    $xdg = $Tool.xdg
    if (-not $xdg) { return }
    switch ($xdg.method) {
        'env' {
            # A tool's vars are defaults: a variable the user set outside DotForge
            # (profile, system) is kept, one DotForge wrote is updated (Set-DFEnv).
            $entry = (Get-DFMachineRecordState).Tools?[$Tool.name]
            $recorded = if ($entry) { $entry['locations'] }
            if ($entry -and $entry['programFolder']) { Add-DFToPath -Dir $entry['programFolder'] -Prepend }
            foreach ($var in @($xdg.vars?.PSObject.Properties)) {
                if (-not $var -or $var.Name -in $Skip) { continue }
                $location = if ($recorded) { $recorded[$var.Name] }
                if ($location -and $location['how'] -in 'link', 'program') { continue }
                Set-DFEnv -Name $var.Name -Value $(if ($location) { $location['path'] } else { Expand-DFXdgPath $var.Value }) -Tool $Tool.name
            }
        }
        'manual' {
            Write-Warning "DotForge: $($Tool.name) requires manual XDG configuration.$(if ($xdg.instructions) { " $($xdg.instructions)" })"
        }
        'wrapper' {
            Write-Verbose "DotForge: $($Tool.name) xdg.method 'wrapper' — handled by companion .ps1"
        }
        'default' { } # tool already follows XDG natively — no env config needed
    }
}
