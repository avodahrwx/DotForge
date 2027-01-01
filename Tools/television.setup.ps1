# One-time setup for television: download tv's channels once (tv update-channels)
# into $TELEVISION_CONFIG\cable, so its channels (files, git, env, ...) exist.
# Channels that are there already stay as they are, and nothing is downloaded
# (setup.downloads in Tools/television.json).
# The seeds (config.toml when absent, the four catppuccin themes) and the note
# for an existing config.toml are declared in Tools/television.json and run
# before this. A download that fails twice fails the setup. One still running
# after 60 s (a stalled network) is stopped and counts as failed, and isn't
# tried again. To update them yourself: tv update-channels.
# To skip: SkipSetup = @('television').
$_actions = @()
if (Request-DFSetupDownload -Tool $DFCurrentTool) {
    Write-Host 'DotForge: downloading television channels (once)…'
    Protect-DFSetupPath -Path (Join-Path (Get-DFToolLocation -Name television -Key TELEVISION_CONFIG) 'cable')
    $_ok = $false
    $_why = ''
    $_tv = (Get-Command tv -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
    foreach ($_attempt in 1, 2) {
        try { $_ok = (Invoke-DFBoundedProcess -FilePath ($_tv ?? 'tv') -ArgumentList 'update-channels' -TimeoutSeconds 60).ExitCode -eq 0 }
        catch { $_why = " ($($_.Exception.Message))"; break }
        if ($_ok) { break }
    }
    if (-not $_ok) { throw "couldn't download television's channels$_why; check your network, or run 'tv update-channels' to see why" }
    $_actions = @(@{ type = 'updateChannels'; ok = $true })
}
Complete-DFToolSetup -Name 'television' -Actions $_actions
