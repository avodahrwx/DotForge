# One-time setup for delta — add an [include] line to the user's real global
# git config pointing at the bundled catppuccin theme file (deployed by
# setup.deploy in delta.json), so DELTA_FEATURES=+catppuccin-mocha resolves to a real
# [delta "catppuccin-mocha"] style block instead of a dead pointer. Runs at
# most once ever per machine, gated by Invoke-DFToolCompanion on
# Get-DFToolSetupState; a thrown error here is caught by the caller, which
# retries the whole script from scratch next time, so every step below must
# stay safe to re-run. See
# docs/superpowers/specs/2026-09-04-delta-catppuccin-design.md Section 3.
#
# Writes: one include.path entry in the user's global git config (git config
# --global). To undo: git config --global --unset-all include.path "<path printed
# at setup>". Because the machine record persists, the line is never re-added
# after you remove it. To skip this script entirely: $DFConfig.SkipSetup = @('delta').

$_deployedPath = Expand-DFXdgPath '${XDG_CONFIG_HOME}/delta/catppuccin.gitconfig'

# The same file in any way git takes it: ~/…, forward slashes, or from the folder of the config file.
$_from = [IO.Path]::GetDirectoryName((ConvertTo-DFPath (Get-DFGitConfigFile)))
$_existing = @(git config --global --get-all include.path 2>$null | Where-Object { $_ } | ForEach-Object { ConvertTo-DFPath $(if ($_ -match '^(~?[\\/]|[A-Za-z]:)') { $_ } else { [IO.Path]::Combine($_from, $_) }) })
# Yours, when it was there already: DotForge removes only a line it added.
$_added = $_existing -notcontains $_deployedPath
if ($_added) {
    Protect-DFSetupPath -Path (Get-DFGitConfigFile)
    git config --global --add include.path $_deployedPath
    if ($LASTEXITCODE -ne 0) { throw "git couldn't add the include line to your global config (exit code $LASTEXITCODE)" }
    Write-Host "DotForge: added catppuccin theme include to your global git config — remove with: git config --global --unset-all include.path `"$_deployedPath`"" -ForegroundColor Green
}

Complete-DFToolSetup -Name 'delta' -Actions @(
    @{ type = 'gitConfigInclude'; path = $_deployedPath; made = $_added }
)
