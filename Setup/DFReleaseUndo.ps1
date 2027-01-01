#Requires -Version 7.2

# Putting a release back: the other direction of Invoke-DFReleaseChange. Each step says what was there before, and what came in its place meanwhile is kept.
# DFSetupUndo.ps1 runs them, for a step that failed and for a run that was cut off.

function New-DFReleaseUndoStep {
    <#
    .SYNOPSIS
        What it takes to put a change back that a release is about to undo.
    .PARAMETER Name
        The tool.
    .PARAMETER Change
        New-DFReleaseChange's result.
    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary: kind (gitEdit, removed, unlink, accountVariable, accountPath or commandSwitch), path, what (in words), and what the kind needs.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes nothing but its own copies.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][pscustomobject]$Change)
    $step = switch ($Change.Kind) {
        { $_ -in 'gitConfig', 'gitInclude' } {
            $edit = New-DFSetupUndoStep -Kind path -Path $Change.Edit.File -Tool $Name
            $edit['kind'] = 'gitEdit'; $edit['name'] = $Change.Edit.Name; $edit['was'] = $Change.Edit.Was
            if ($null -ne $Change.Edit.Write) { $edit['write'] = $Change.Edit.Write }
            $edit
        }
        'deployed' { $file = New-DFSetupUndoStep -Kind path -Path $Change.Key -Tool $Name; $file['kind'] = 'removed'; $file }
        'link' { [ordered]@{ kind = 'unlink'; path = $Change.Key; target = $Change.Artifact['target']; made = $true; file = -not ([IO.FileInfo]::new($Change.Key).Attributes -band [IO.FileAttributes]::Directory) } }
        'desktopVariable' { [ordered]@{ kind = 'accountVariable'; path = $Change.Key; value = Get-DFDesktopEnvValue -Name $Change.Key; expand = Test-DFDesktopEnvExpand -Name $Change.Key } }
        'desktopPath' {
            $value = Get-DFUserPathValue
            $index = Find-DFDesktopPathSegment -Value $value -Folder $Change.Key -AsWritten
            if ($index -lt 0) { throw "it isn't in your Path anymore" }
            [ordered]@{ kind = 'accountPath'; path = $Change.Key; index = $index; segment = ($value -split ';')[$index] }
        }
        'commands' { [ordered]@{ kind = 'commandSwitch'; path = $Change.Key; on = $Change.Off; off = $Change.On } }
        default { throw "DotForge doesn't know how to undo this" }
    }
    $step['what'] = Get-DFChangeName -Change $Change
    $step
}

function Undo-DFReleaseStep {
    <#
    .SYNOPSIS
        Puts one change back that a release undid. Safe to repeat, and harmless when the change was never made.
    .PARAMETER Step
        New-DFReleaseUndoStep's result.
    .OUTPUTS
        System.String: what isn't put back because something else is there now. Throws when it can't be put back.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Its callers stop before this with -WhatIf.')]
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Step)
    $path = $Step['path']
    switch ($Step['kind']) {
        'gitEdit' { Undo-DFGitEdit -Step $Step }
        'removed' {
            if (-not (Test-Path -LiteralPath $path)) { Restore-DFSetupFile -Step $Step }
            elseif ((Get-FileHash -LiteralPath $path -ErrorAction Ignore)?.Hash -ne (Get-FileHash -LiteralPath $Step['backup']).Hash) { "$(Format-DFHomePath $path), which something else wrote meanwhile" }
        }
        'accountVariable' {
            $now = Get-DFDesktopEnvValue -Name $path
            if ($null -eq $now) { Set-DFDesktopEnvValue -Name $path -Value $Step['value'] -Expand:([bool]$Step['expand']); Send-DFEnvironmentChange }
            elseif ($now -cne $Step['value']) { "$path in your Windows account, which has another value now" }
        }
        'accountPath' {
            $value = Get-DFUserPathValue
            if ((Find-DFDesktopPathSegment -Value $value -Folder $path -AsWritten) -ge 0) { return }
            $segments = [System.Collections.Generic.List[string]]::new([string[]]@(if ($value) { $value -split ';' }))
            $segments.Insert([Math]::Min([int]$Step['index'], $segments.Count), $Step['segment'])
            Set-DFUserPathValue -Value ($segments -join ';')
            Send-DFEnvironmentChange
        }
    }
}

function Undo-DFGitEdit {
    <#
    .SYNOPSIS
        Puts a git setting back. The whole file, as long as nobody wrote to it since; otherwise only this setting, and the rest of the file stays as it is.
    .PARAMETER Step
        New-DFReleaseUndoStep's result of kind gitEdit.
    .OUTPUTS
        System.String: what isn't put back, because you gave it another value meanwhile. Throws when git can't write it.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Its callers stop before this with -WhatIf.')]
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Step)
    $file, $name, $was = $Step['path'], $Step['name'], $Step['was']
    $now = if ([IO.File]::Exists($file)) { (Get-FileHash -LiteralPath $file -ErrorAction Stop).Hash }
    if ($now -and $now -eq (Get-FileHash -LiteralPath $Step['backup'] -ErrorAction Stop).Hash) { return }
    if ($Step['hash'] -and $now -eq $Step['hash']) { Restore-DFSetupFile -Step $Step; return }
    $values = @(Get-DFGitFileValue -File $file -Name $name)
    if ($was -cin $values) { return }
    $line = $name -match '^include(if\..*)?\.path$'
    if (-not $values -or $line) { Edit-DFGitFile -File $file -Name $name -Value $was -Add }
    elseif ($Step.Contains('write') -and $values[-1] -ceq $Step['write']) { Edit-DFGitFile -File $file -Name $name -Value $was }
    else { "$($Step['what']), which you gave another value meanwhile" }
}

function Restore-DFSetupFile {
    <#
    .SYNOPSIS
        Gives a file the content of its kept copy again, and its dates: they tell DotForge's own file from one that took its place.
    .PARAMETER Step
        A New-DFSetupUndoStep with a backup.
    .OUTPUTS
        None. Throws when the file can't be written.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Its callers stop before this with -WhatIf.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Step)
    $path = $Step['path']
    $null = [IO.Directory]::CreateDirectory((Split-Path $path))
    # Written into the file, not over it: it may be a link into someone's dotfiles.
    [IO.File]::WriteAllBytes($path, [IO.File]::ReadAllBytes($Step['backup']))
    $made, $written = "$($Step['dates'])" -split ' ' | Where-Object { $_ } | Select-Object -First 2 | ForEach-Object { [datetime]::Parse($_, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind) }
    if ($written) { [IO.File]::SetCreationTimeUtc($path, $made); [IO.File]::SetLastWriteTimeUtc($path, $written) }
}
