#Requires -Version 7.2

# What a command does with input it doesn't take. PowerShell reports an error for each piped object and then runs the command all the same, and it turns an object
# given for a name into text. So each command asks here first, and does nothing when it got something else than a name.
# See docs/superpowers/specs/2027-01-01-installations-design.md (N13).

function Get-DFInputRefusal {
    <#
    .SYNOPSIS
        Why a command does nothing: something was piped into it, also an empty pipeline, though it takes nothing from one, or it got an object where a tool's name belongs.
    .PARAMETER Invocation
        The command's $MyInvocation.
    .PARAMETER Name
        What it got for the names of tools, as text. Leave it out for a command that takes none.
    .OUTPUTS
        System.String: the sentence for its error; nothing when it can go on.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Management.Automation.InvocationInfo]$Invocation, [AllowNull()][AllowEmptyCollection()][AllowEmptyString()][string[]]$Name)
    $command = $Invocation.MyCommand
    if ($Invocation.ExpectingInput) {
        return "DotForge: $command takes nothing from a pipeline, so it did nothing. $(if ($command.Parameters.ContainsKey('Name')) { "Type the name after it: $(Format-DFNameCommand -Command $command -Name '<name>')" } else { "Type it by itself: $command" })"
    }
    # A list inside a list becomes blanks, one between each of its objects.
    $objects = @($Name | Where-Object { $_ -match '^\s*@\{|^\s+$' } | ForEach-Object { Get-DFObjectTool -Text $_ })
    if (-not $objects) { return }
    $tools = @(@($Name | Where-Object { $_ -and $_ -notmatch '^\s*@\{|^\s+$' }) + @($objects | ForEach-Object { $_.Name }) | Where-Object { $_ } | Select-Object -Unique)
    "DotForge: $command takes the name of a tool and got $($objects[0].What), so it did nothing.$(if ($tools) { " For the tool$(if ($tools.Count -gt 1) { 's' }): $(Format-DFNameCommand -Command $command -Name ($tools -join ', '))" })"
}

function Format-DFNameCommand {
    <#
    .SYNOPSIS
        A command with a name, as you'd type it.
    .PARAMETER Command
        The command.
    .PARAMETER Name
        The name, or several with commas.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Management.Automation.CommandInfo]$Command, [Parameter(Mandatory)][string]$Name)
    $set = @($Command.ParameterSets | Where-Object { 'Name' -in @($_.Parameters | ForEach-Object { $_.Name }) })[0]
    $first = @($set.Parameters | Where-Object { $_.Name -eq 'Name' -and $_.Position -eq 0 })
    $more = @($set.Parameters | Where-Object { $_.IsMandatory -and $_.Name -ne 'Name' } | ForEach-Object { " -$($_.Name) <$($_.Name.ToLowerInvariant())>" })
    "$Command $(if (-not $first) { '-Name ' })$Name$(-join $more)"
}

function Get-DFObjectTool {
    <#
    .SYNOPSIS
        Which tool an object is about, by the text PowerShell makes of it: @{Tool=curl; Version=8.24}. That text is the same for what Get-DFToolStatus -Installations returns, a selection of its properties, and what was read back from a file.
    .PARAMETER Text
        The text.
    .OUTPUTS
        pscustomobject: What ("an installation of curl", "an object"); Installation (whether it's one); Name (the tool; empty when it can't be told, and for another product's program).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $name = foreach ($property in 'Tool', 'Name') { if ($Text -match "(?:^\s*@\{|; )$property=([\w.+-]+)(?:; |\}$)") { $Matches[1]; break } }
    $installation = [bool]$name -and $Text -match '^\s*@\{(?:.*; )?Tool=' -and $Text -match '(?:^\s*@\{|; )(Version|Paths?|Program|PartOf|OtherProduct|Via|Package|InUse|Resolved)='
    # A command for the tool would be about another program than this one.
    if ($installation -and $Text -match '; OtherProduct=True(?:; |\}$)') { return [pscustomobject]@{ What = "a program of another product that only has the same file name as $name's"; Installation = $true; Name = '' } }
    [pscustomobject]@{ What = $(if ($installation) { "an installation of $name" } else { 'an object' }); Installation = $installation; Name = "$name" }
}
