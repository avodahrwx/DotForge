#Requires -Version 7.2

function Get-DFCommandChoice {
    <#
    .SYNOPSIS
        Shows which tool has a command name such as cat, ls or rm, why, and who else could have it.
    .DESCRIPTION
        Several tools want the same names. DotForge gives each to the first you have: a better tool (bat, eza, lsd), then your
        coreutils, then PowerShell or DotForge. Commands in your config changes that for one name:
        Commands = @{ cat = 'coreutils'; sort = 'powershell' }.

        Without a name, this lists the names that more than one tool wants, and those in Commands. whence is the quick way to ask
        about one name.
    .PARAMETER Name
        The command names to show. Any command works, also one DotForge has nothing to do with.
    .PARAMETER All
        Every name DotForge can give out, not only the disputed ones.
    .EXAMPLE
        Get-DFCommandChoice

        Lists the names that more than one tool wants.
    .EXAMPLE
        Get-DFCommandChoice cat

        Shows what cat runs, why, and which other tools have a cat.
    .OUTPUTS
        DotForge.CommandChoice: Command; Runs (a tool, powershell, dotforge, you or program); Why; Others; Definition (the program, or what an alias
        stands for).
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/coreutils-conflicts.md
    #>
    [CmdletBinding()]
    [OutputType('DotForge.CommandChoice')]
    param([Parameter(Position = 0, ValueFromPipeline)][string[]]$Name, [switch]$All)
    begin { $rows = [System.Collections.Generic.List[object]]::new() }
    process {
        $offers = @(Get-DFCommandOffer)
        $native = { param($Command) [bool]((Get-DFPowerShellCommand -Name $Command) -or (Get-Command -Name $Command -CommandType Cmdlet, Application, ExternalScript -ErrorAction Ignore)) }
        $names = if ($Name) { $Name } else {
            @(@($offers | Group-Object Name | Where-Object {
                $tools = @($_.Group | Where-Object Kind -ne 'Own')
                $All -or @($_.Group.Owner | Select-Object -Unique).Count -gt 1 -or ($tools -and (Get-DFPowerShellCommand -Name $_.Name))
            } | ForEach-Object { $_.Name }) + @((Get-DFCommandChoiceSetting).Keys)) | Sort-Object -Unique
        }
        foreach ($command in $names) {
            $first = Get-DFCommandMeaning -Name $command | Select-Object -First 1
            $able = @(@($offers | Where-Object Name -eq $command | ForEach-Object { $_.Owner }) + @(if (& $native $command) { $script:DFNativeOwner }) | Select-Object -Unique)
            if (-not $first -and -not $able) { continue }
            $runs = if (-not $first) { 'nothing' } elseif ($first.Owner) { $first.Owner } else { 'program' }
            $choice = [pscustomobject]@{
                PSTypeName = 'DotForge.CommandChoice'
                Command    = $command
                Runs       = $runs
                Why        = if ($first) { Get-DFCommandReason -Meaning $first } else { 'Commands' }
                # A program on PATH is what PowerShell would run.
                Others     = @($able | Where-Object { $_ -ne $runs -and -not ($runs -eq 'program' -and $_ -eq $script:DFNativeOwner) }) -join ', '
                Definition = "$(if ($first) { $first.Path ? $first.Path : $first.Runs })"
            }
            $display = [System.Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]@('Command', 'Runs', 'Why', 'Others'))
            $choice | Add-Member -MemberType MemberSet -Name PSStandardMembers -Value ([System.Management.Automation.PSMemberInfo[]]@($display))
            $rows.Add($choice)
        }
    }
    end { $rows }   # together, so that the table fits its columns to all of them
}
