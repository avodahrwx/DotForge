# One-time setup for television: download tv's channels once (tv update-channels)
# into $TELEVISION_CONFIG\cable, so its channels (files, git, env, ...) exist.
# The seeds (config.toml when absent, the four catppuccin themes) and the note
# for an existing config.toml are declared in Tools/television.json and run
# before this. A download that fails twice fails the setup. One still running
# after 60 s (a stalled network) is stopped and counts as failed, and isn't
# tried again. To update them yourself: tv update-channels.
# To skip: SkipSetup = @('television').
Write-Host 'DotForge: downloading television channels (once)…'
$_configDir = if ($Env:TELEVISION_CONFIG) { $Env:TELEVISION_CONFIG } else { Expand-DFXdgPath '${XDG_CONFIG_HOME}/television' }
Protect-DFSetupPath -Path (Join-Path $_configDir 'cable')
$_ok = $false
$_why = ''
$_tv = (Get-Command tv -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
foreach ($_attempt in 1, 2) {
    try { $_ok = (Invoke-DFBoundedProcess -FilePath ($_tv ?? 'tv') -ArgumentList 'update-channels' -TimeoutSeconds 60).ExitCode -eq 0 }
    catch { $_why = " ($($_.Exception.Message))"; break }
    if ($_ok) { break }
}
if (-not $_ok) { throw "couldn't download television's channels$_why; check your network, or run 'tv update-channels' to see why" }
Complete-DFToolSetup -Name 'television' -Actions @(@{ type = 'updateChannels'; ok = $true })
