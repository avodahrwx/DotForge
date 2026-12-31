# Microsoft's coreutils adds code to your PowerShell profile that takes the commands you type, whatever alias or function has that
# name. This turns off the ones another of your tools has: cat with bat, ls with eza or lsd.
#
# Changes: Microsoft's own list of commands that are off (coreutils-manager disable), as administrator. To undo:
# coreutils-manager enable <names>. Only when this run installed coreutils; one that was there already stays as you had it, and the
# warning at a load says what clashes. Uninstalling coreutils clears the list, so a failed setup leaves nothing behind.

$_entry = Get-DFSetupEntry -Name 'coreutils'
$_turnedOff = @()
if ($_entry['undo']?['installed']) {
    $_toolDb = Import-DFToolDb
    $_yours = @(Resolve-DFRequestedTools -Tools @(Get-DFConfig Tools) -GroupDb (Get-DFGroupDb) -KnownTools @($_toolDb.Keys) 3>$null | Where-Object { -not $_.Excluded } | ForEach-Object Name) + @((Get-DFMachineRecordState).Tools.Keys)
    $_records = @($_yours | Select-Object -Unique | Where-Object { $_ -and $_ -ne 'coreutils' -and $_toolDb.ContainsKey($_) } | ForEach-Object { $_toolDb[$_] })
    $_turnedOff = @((Get-DFCommandConflict -Tools $_records).DisableWith | Where-Object { $_ } | Sort-Object -Unique)
}
if ($_turnedOff) {
    $_manager = Get-Command coreutils-manager.exe -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (-not $_manager) { throw "coreutils-manager wasn't found after the install" }
    $_elevation = Get-DFElevationMethod -ToolDb $_toolDb
    $_result = Invoke-DFManagerCommand -Operation install -Manager $_toolDb['coreutils'] -Argv (@($_manager.Source, 'disable') + $_turnedOff) -Elevation $(if ($_elevation.Method -ne 'Direct') { $_elevation })
    if ($_result.ExitCode -ne 0) { throw "coreutils-manager couldn't turn off $($_turnedOff -join ', ') (exit code $($_result.ExitCode))" }
    Write-Host "DotForge: turned off in coreutils, because another of your tools has them: $($_turnedOff -join ', ')" -ForegroundColor Green
}

# Nothing to list as left behind: uninstalling coreutils clears it.
Complete-DFToolSetup -Name 'coreutils'
