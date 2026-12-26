BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
    Set-StrictMode -Version Latest

    # Nothing here may reach the gallery or this PC's modules. Every command that could is an alias
    # for Stop-RealCall, under its plain and its module-qualified name (an alias wins over both).
    # It records the call as well as throwing, because the code under test handles a failed lookup:
    # the AfterEach check is what fails the test.
    $script:RealCalls = [System.Collections.Generic.List[string]]::new()
    function script:Stop-RealCall {
        $script:RealCalls.Add($MyInvocation.InvocationName)
        throw "a test reached the real $($MyInvocation.InvocationName)"
    }
    $script:Blocked = @(
        'Get-InstalledPSResource', 'Find-PSResource', 'Install-PSResource', 'Update-PSResource', 'Uninstall-PSResource',
        'Save-PSResource', 'Set-PSResourceRepository' | ForEach-Object { $_; "Microsoft.PowerShell.PSResourceGet\$_" }
        'Update-Help', 'Microsoft.PowerShell.Core\Update-Help'
    )
    foreach ($name in $script:Blocked) { Set-Alias -Name $name -Value Stop-RealCall -Scope Script }
    # The same for the one function that knows where this PC keeps its modules, and the one that lists what this shell has
    # loaded. They are kept for their own tests: the first only builds paths, the second reads memory.
    $script:RealModuleFolder = ${function:Get-DFModuleFolder}
    $script:RealLoadedModule = ${function:Get-DFLoadedModule}
    # Without script: so that they replace the functions loaded above, in this same scope.
    function Get-DFModuleFolder { Stop-RealCall }
    function Get-DFLoadedModule { Stop-RealCall }

    # Stand-ins for the two PSResourceGet commands, for the tests of the functions that call them.
    function script:Get-FakeInstalled { [CmdletBinding()] param([string]$Scope) $null = $Scope }
    function script:Find-FakeResource { [CmdletBinding()] param([string[]]$Name, [string[]]$Repository) $null = $Name, $Repository }

    function script:Update-FakeHelp {
        # PowerShell 7.7.1 (UpdatableHelpCommandBase.cs): problems with single modules are collected and written at the end, one
        # non-terminating error per kind. Modules that declare no downloadable help are passed over silently unless they are named.
        [CmdletBinding(SupportsShouldProcess)] param([string[]]$Module, [ValidateSet('CurrentUser', 'AllUsers')][string]$Scope = 'CurrentUser', [switch]$Force)
        $null = $Module, $Scope, $Force
        $script:HelpUpdates.Add([pscustomobject]@{ Bound = @($PSBoundParameters.Keys); Confirm = $PSBoundParameters['Confirm'] })
        $script:Events.Add('help')
        if ($script:HelpStops) { throw $script:HelpStops }
        if (-not $PSCmdlet.ShouldProcess('Alpha', 'Update-Help')) { return }
        foreach ($problem in $script:HelpProblems) { Write-Error -Message $problem -ErrorId UnableToRetrieveHelpInfoXml -Category ResourceUnavailable }
    }
    function script:Enable-FakeHelp {
        $script:HelpUpdates = [System.Collections.Generic.List[object]]::new()
        $script:Events = [System.Collections.Generic.List[string]]::new()
        $script:HelpProblems = @(); $script:HelpStops = ''
        Set-Alias -Name 'Microsoft.PowerShell.Core\Update-Help' -Value Update-FakeHelp -Scope Script
        if ((Get-Alias -Name 'Microsoft.PowerShell.Core\Update-Help').Definition -ne 'Update-FakeHelp') { throw 'the Update-Help stand-in is not in place' }
    }
    function script:Disable-FakeHelp { Set-Alias -Name 'Microsoft.PowerShell.Core\Update-Help' -Value Stop-RealCall -Scope Script }

    function script:New-FakeResource([string]$Name, [string]$Version, [string]$Prerelease = '', [string]$Type = 'Module', [string]$Repository = 'PSGallery') {
        [pscustomobject]@{ Name = $Name; Version = [version]$Version; Prerelease = $Prerelease; Type = $Type; Repository = $Repository }
    }
    function script:New-FakeInstalled([string]$Name, [string]$Version, [string]$Scope = 'CurrentUser', [string]$Repository = 'PSGallery') {
        [pscustomobject]@{ Name = $Name; Scope = $Scope; Version = $Version; Repository = $Repository }
    }
    function script:New-FakeTool([string]$Json) { ConvertTo-DFToolRecord ($Json | ConvertFrom-Json) }
}

Describe 'The guard in this file' {
    AfterEach { $script:RealCalls.Clear() }
    It 'records a real call to <_>' -ForEach 'Microsoft.PowerShell.PSResourceGet\Find-PSResource', 'Find-PSResource', 'Microsoft.PowerShell.PSResourceGet\Update-PSResource', 'Update-Help', 'Microsoft.PowerShell.Core\Update-Help' {
        # The stand-in first: were it not in place, the call after it would be real.
        (Get-Alias -Name $_).Definition | Should -Be 'Stop-RealCall'
        { & $_ } | Should -Throw '*reached the real*'
        $script:RealCalls.Count | Should -Be 1
    }
    It 'records a real removal to <_>' -ForEach 'Microsoft.PowerShell.PSResourceGet\Uninstall-PSResource', 'Uninstall-PSResource' {
        { & $_ -Name Alpha -Version 1.0.0 } | Should -Throw '*reached the real*'
        $script:RealCalls.Count | Should -Be 1
    }
    It 'catches a removal whose failure the command handles' {
        $null = Invoke-DFManagerCommand -Operation remove -Manager ([pscustomobject]@{ name = 'PSResourceGet' }) -Function 'Microsoft.PowerShell.PSResourceGet\Uninstall-PSResource' -Arguments @{ Name = 'Alpha' }
        $script:RealCalls.Count | Should -Be 1
    }
    It 'records reading this PC''s module folders, or what this shell has loaded' {
        # The stand-ins first: were they not in place, the call after them would read the real folders.
        "${function:Get-DFModuleFolder}${function:Get-DFLoadedModule}" | Should -BeExactly ' Stop-RealCall  Stop-RealCall '
        { Get-DFModuleManifest } | Should -Throw '*reached the real*'
        { Get-DFLoadedModule } | Should -Throw '*reached the real*'
        $script:RealCalls.Count | Should -Be 2
    }
    It 'catches a help update whose failure the command handles' {
        (Get-Alias -Name 'Microsoft.PowerShell.Core\Update-Help').Definition | Should -Be 'Stop-RealCall'
        Update-DFPowerShellHelp -Cmdlet ([pscustomobject]@{ } | Add-Member -MemberType ScriptMethod -Name ShouldProcess -Value { $true } -PassThru) -WarningAction SilentlyContinue
        $script:RealCalls | Should -Be @('Microsoft.PowerShell.Core\Update-Help')
    }
    It 'catches a lookup whose failure the command handles' {
        $null = Find-DFModuleVersion -Name Alpha -Repository PSGallery
        $script:RealCalls | Should -Be @('Microsoft.PowerShell.PSResourceGet\Find-PSResource')
    }
}

Describe 'Compare-DFModuleVersion' {
    It '<Left> against <Right> is <Expected>' -ForEach @(
        @{ Left = '1.10.0'; Right = '1.9.0'; Expected = 1 }
        @{ Left = '1.2.0'; Right = '1.2.0'; Expected = 0 }
        @{ Left = '1.2'; Right = '1.2.0.0'; Expected = 0 }
        @{ Left = '1.2.0.1'; Right = '1.2.0'; Expected = 1 }
        @{ Left = '2.0.0-beta1'; Right = '2.0.0'; Expected = -1 }
        @{ Left = '2.0.0-beta1'; Right = '1.9.9'; Expected = 1 }
        @{ Left = '2.0.0-beta1'; Right = '2.0.0-alpha9'; Expected = 1 }
        @{ Left = '2.0.0-rc.10'; Right = '2.0.0-rc.9'; Expected = 1 }
        @{ Left = '2.0.0-rc'; Right = '2.0.0-rc.1'; Expected = -1 }
        @{ Left = '2.0.0-1'; Right = '2.0.0-alpha'; Expected = -1 }
        @{ Left = '2.0.0-Beta1'; Right = '2.0.0-beta1'; Expected = 0 }
        @{ Left = '1.2.3.4-preview2'; Right = '1.2.3.4-preview1'; Expected = 1 }
    ) {
        Compare-DFModuleVersion -Left $Left -Right $Right | Should -Be $Expected
        Compare-DFModuleVersion -Left $Right -Right $Left | Should -Be (-$Expected)
    }
}

Describe 'Get-DFInstalledModule' {
    BeforeEach { Set-Alias -Name 'Microsoft.PowerShell.PSResourceGet\Get-InstalledPSResource' -Value Get-FakeInstalled -Scope Script }
    AfterEach {
        Set-Alias -Name 'Microsoft.PowerShell.PSResourceGet\Get-InstalledPSResource' -Value Stop-RealCall -Scope Script
        $script:RealCalls | Should -BeNullOrEmpty
    }

    It 'asks for each scope separately and labels every version with the scope it asked for' {
        Mock Get-FakeInstalled { if ($Scope -eq 'CurrentUser') { New-FakeResource Alpha 1.9; New-FakeResource Alpha 1.10 } else { New-FakeResource Alpha 1.0.0 } }
        $rows = @(Get-DFInstalledModule)
        @($rows | ForEach-Object { "$($_.Name) $($_.Scope) $($_.Version) $($_.Repository)" }) | Should -Be @(
            'Alpha CurrentUser 1.9.0 PSGallery', 'Alpha CurrentUser 1.10.0 PSGallery', 'Alpha AllUsers 1.0.0 PSGallery')
        Should -Invoke Get-FakeInstalled -Times 2 -Exactly
        Should -Invoke Get-FakeInstalled -Times 1 -Exactly -ParameterFilter { $Scope -eq 'CurrentUser' }
        Should -Invoke Get-FakeInstalled -Times 1 -Exactly -ParameterFilter { $Scope -eq 'AllUsers' }
    }
    It 'reads only the scope named' {
        Mock Get-FakeInstalled { New-FakeResource Alpha 1.0.0 }
        @(Get-DFInstalledModule -Scope AllUsers).Scope | Should -Be @('AllUsers')
        Should -Invoke Get-FakeInstalled -Times 1 -Exactly
    }
    It 'leaves out installed scripts' {
        Mock Get-FakeInstalled { New-FakeResource Alpha 1.0.0; New-FakeResource SomeScript 2.0.0 -Type Script }
        @(Get-DFInstalledModule -Scope CurrentUser).Name | Should -Be @('Alpha')
    }
    It 'keeps the preview label' {
        Mock Get-FakeInstalled { New-FakeResource Alpha 2.0.0 -Prerelease beta1 }
        (Get-DFInstalledModule -Scope CurrentUser).Version | Should -Be '2.0.0-beta1'
    }
    It 'warns when a scope cannot be read, and still returns the other' {
        Mock Get-FakeInstalled { if ($Scope -eq 'CurrentUser') { throw 'disk trouble' }; New-FakeResource Alpha 1.0.0 }
        $rows = @(Get-DFInstalledModule -WarningVariable warned -WarningAction SilentlyContinue)
        $rows.Scope | Should -Be @('AllUsers')
        "$warned" | Should -BeLike '*CurrentUser*disk trouble*'
    }
    It 'treats a scope with no modules as empty, without a warning' {
        # PSResourceGet reports an empty scope as an error (GetInstalledPSResource.cs, v1.3.1).
        Mock Get-FakeInstalled {
            if ($Scope -eq 'AllUsers') { Write-Error -Message "No match was found for package '*'." -ErrorId InstalledPackageNotFound -Category ObjectNotFound -ErrorAction Stop }
            New-FakeResource Alpha 1.0.0
        }
        $rows = @(Get-DFInstalledModule -WarningVariable warned -WarningAction SilentlyContinue)
        $rows.Scope | Should -Be @('CurrentUser')
        $warned | Should -BeNullOrEmpty
    }
    It 'warns about a module whose version cannot be read' {
        Mock Get-FakeInstalled { [pscustomobject]@{ Name = 'Odd'; Version = $null; Prerelease = ''; Type = 'Module'; Repository = 'PSGallery' }; New-FakeResource Alpha 1.0.0 }
        $rows = @(Get-DFInstalledModule -Scope CurrentUser -WarningVariable warned -WarningAction SilentlyContinue)
        $rows.Name | Should -Be @('Alpha')
        "$warned" | Should -BeLike '*Odd*'
    }
}

Describe 'Find-DFModuleVersion' {
    BeforeEach { Set-Alias -Name 'Microsoft.PowerShell.PSResourceGet\Find-PSResource' -Value Find-FakeResource -Scope Script }
    AfterEach {
        Set-Alias -Name 'Microsoft.PowerShell.PSResourceGet\Find-PSResource' -Value Stop-RealCall -Scope Script
        $script:RealCalls | Should -BeNullOrEmpty
    }

    It 'looks all the names up in one call, in the repository given' {
        Mock Find-FakeResource { New-FakeResource Alpha 1.2; New-FakeResource Beta 3.0.0 }
        $found = @(Find-DFModuleVersion -Name Alpha, Beta -Repository Work)
        @($found | ForEach-Object { "$($_.Name) $($_.Version)" }) | Should -Be @('Alpha 1.2.0', 'Beta 3.0.0')
        Should -Invoke Find-FakeResource -Times 1 -Exactly -ParameterFilter { ($Name -join ',') -eq 'Alpha,Beta' -and "$Repository" -eq 'Work' }
    }
    It 'returns the newest of several versions' {
        Mock Find-FakeResource { New-FakeResource Alpha 1.9.0; New-FakeResource Alpha 1.10.0 }
        (Find-DFModuleVersion -Name Alpha -Repository PSGallery).Version | Should -Be '1.10.0'
    }
    It 'never asks every registered repository' {
        Mock Find-FakeResource { New-FakeResource Alpha 9.0.0 }
        { Find-DFModuleVersion -Name Alpha -Repository '' } | Should -Throw -ErrorId 'ParameterArgumentValidationErrorEmptyStringNotAllowed*'
        Should -Invoke Find-FakeResource -Times 0 -Exactly
    }
    It 'never returns a preview' {
        Mock Find-FakeResource { New-FakeResource Alpha 2.0.0 -Prerelease beta1 }
        Find-DFModuleVersion -Name Alpha -Repository PSGallery | Should -BeNullOrEmpty
    }
    It 'returns what was found when another name fails, even where errors stop' {
        Mock Find-FakeResource { Write-Error 'no such package'; New-FakeResource Beta 3.0.0 }
        $ErrorActionPreference = 'Stop'
        (Find-DFModuleVersion -Name Alpha, Beta -Repository PSGallery).Name | Should -Be 'Beta'
    }
    It 'returns nothing, and says why with -Verbose, when the gallery cannot be reached' {
        Mock Find-FakeResource { throw 'no such host' }
        $out = @(Find-DFModuleVersion -Name Alpha -Repository PSGallery -Verbose 4>&1)
        @($out | Where-Object { $_ -isnot [System.Management.Automation.VerboseRecord] }) | Should -BeNullOrEmpty
        "$out" | Should -BeLike '*no such host*'
    }
}

Describe 'Get-DFManagedModule' {
    It 'returns every PowerShell Gallery package the shipped records name, and nothing else' {
        $toolsPath = "$PSScriptRoot/../Tools"
        $expected = foreach ($file in Get-ChildItem $toolsPath -Filter *.json) {
            $record = Get-Content $file.FullName -Raw | ConvertFrom-Json -AsHashtable
            $package = if ($record['packages']) { $record['packages']['psgallery'] }
            if ($package -is [string]) { $package } elseif ($package) { $package['id'] }
        }
        $expected = @($expected | Sort-Object)
        $expected.Count | Should -BeGreaterThan 0
        @((Get-DFManagedModule -ToolDb (Import-DFToolDb -ToolsPath $toolsPath)).Keys | Sort-Object) | Should -Be $expected
    }
    It 'reads a package given as an object, and maps it to its tool in any letter case' {
        $managed = Get-DFManagedModule -ToolDb @{ gadget = New-FakeTool '{ "name": "gadget", "executable": "g", "packages": { "psgallery": { "id": "GadgetModule" } } }' }
        $managed['gadgetmodule'] | Should -Be 'gadget'
    }
}

Describe 'Update-DFModule' {
    BeforeEach {
        $script:Db = @{
            gadget = New-FakeTool '{ "name": "gadget", "executable": "GadgetModule", "type": "module", "packages": { "psgallery": "GadgetModule", "scoop": "gadget" } }'
            keys   = New-FakeTool '{ "name": "keys", "executable": "KeysModule", "type": "module" }'
            fzf    = New-FakeTool '{ "name": "fzf", "executable": "fzf.exe", "packages": { "scoop": "fzf" } }'
        }
        Mock Import-DFToolDb { $script:Db }
        $script:Installed = @(New-FakeInstalled Alpha 1.0.0)
        Mock Get-DFInstalledModule { $script:Installed }
        $script:Gallery = @{ Alpha = '1.1.0' }
        Mock Find-DFModuleVersion {
            foreach ($n in $Name) { if ($script:Gallery.ContainsKey($n)) { [pscustomobject]@{ Name = $n; Version = $script:Gallery[$n]; Repository = 'PSGallery' } } }
        }
        Mock Invoke-DFManagerCommand { throw 'a listing ran a manager command' }
        Mock Write-Host { }
    }
    AfterEach {
        $script:RealCalls | Should -BeNullOrEmpty
        Should -Invoke Invoke-DFManagerCommand -Times 0 -Exactly
    }

    It 'shows a newer version, "up to date" or "unknown"' {
        $script:Installed = @(New-FakeInstalled Gamma 3.0.0; New-FakeInstalled Beta 2.0.0; New-FakeInstalled Alpha 1.0.0)
        $script:Gallery = @{ Alpha = '1.1.0'; Beta = '2.0.0' }
        $rows = @(Update-DFModule)
        @($rows | ForEach-Object { "$($_.Module)|$($_.Scope)|$($_.Installed)|$($_.Update)|$($_.State)|$($_.Available)" }) | Should -Be @(
            'Alpha|CurrentUser|1.0.0|1.1.0|Outdated|1.1.0'
            'Beta|CurrentUser|2.0.0|up to date|UpToDate|'
            'Gamma|CurrentUser|3.0.0|unknown|Unknown|')
    }
    It 'displays as a table of Module, Scope, Installed and Update' {
        $row = Update-DFModule
        $row.PSObject.TypeNames | Should -Contain 'DotForge.ModuleUpdate'
        $row.PSStandardMembers.DefaultDisplayPropertySet.ReferencedPropertyNames | Should -Be @('Module', 'Scope', 'Installed', 'Update')
    }
    It 'never says "up to date" when the gallery cannot be reached' {
        Mock Find-DFModuleVersion { }
        (Update-DFModule).Update | Should -Be 'unknown'
    }
    It 'marks a module from a tool record as managed by DotForge, names the command, and never looks it up' {
        $script:Installed = @(New-FakeInstalled gadgetmodule 1.0.0; New-FakeInstalled gadgetmodule 1.0.0 AllUsers)
        $rows = @(Update-DFModule)
        $rows.State | Should -Be @('Managed', 'Managed')
        $rows[0].Update | Should -Be 'managed by DotForge: use Update-DFTool gadget'
        Should -Invoke Find-DFModuleVersion -Times 0 -Exactly
    }
    It 'treats a module whose record names no gallery package as yours' {
        $script:Installed = @(New-FakeInstalled KeysModule 1.0.0)
        $script:Gallery = @{ KeysModule = '1.2.0' }
        (Update-DFModule).Update | Should -Be '1.2.0'
    }
    It 'gives a module installed in both scopes two rows, each with its own version' {
        $script:Installed = @(New-FakeInstalled Alpha 1.1.0; New-FakeInstalled Alpha 1.0.0 AllUsers)
        @(Update-DFModule | ForEach-Object { "$($_.Scope) $($_.Installed) $($_.Update)" }) | Should -Be @('AllUsers 1.0.0 1.1.0', 'CurrentUser 1.1.0 up to date')
        Should -Invoke Find-DFModuleVersion -Times 1 -Exactly
    }
    It 'shows the newest installed version, not the last one in text order' {
        $script:Installed = @('1.9.0', '1.10.0', '1.2.0' | ForEach-Object { New-FakeInstalled Alpha $_ })
        $script:Gallery = @{ Alpha = '1.10.0' }
        $row = Update-DFModule
        $row.Installed | Should -Be '1.10.0'
        $row.Update | Should -Be 'up to date'
    }
    It 'with <Have> installed and <Stable> the latest stable release, shows <Expected>' -ForEach @(
        @{ Have = '2.0.0-beta1'; Stable = '1.5.0'; Expected = 'up to date' }
        @{ Have = '2.0.0-beta1'; Stable = '2.0.0'; Expected = '2.0.0' }
    ) {
        $script:Installed = @(New-FakeInstalled Alpha 1.0.0; New-FakeInstalled Alpha $Have)
        $script:Gallery = @{ Alpha = $Stable }
        $row = Update-DFModule
        $row.Installed | Should -Be $Have
        $row.Update | Should -Be $Expected
    }
    It 'looks each module up in the repository it came from' {
        $script:Installed = @(New-FakeInstalled Alpha 1.0.0; New-FakeInstalled Beta 1.0.0 -Repository Work; New-FakeInstalled Gamma 1.0.0 -Repository '')
        (Update-DFModule | Where-Object Module -eq Gamma).State | Should -Be 'Unknown'
        Should -Invoke Find-DFModuleVersion -Times 2 -Exactly
        Should -Invoke Find-DFModuleVersion -Times 1 -Exactly -ParameterFilter { "$Name" -eq 'Alpha' -and $Repository -eq 'PSGallery' }
        Should -Invoke Find-DFModuleVersion -Times 1 -Exactly -ParameterFilter { "$Name" -eq 'Beta' -and $Repository -eq 'Work' }
    }
    It 'says so when there are no modules to show' {
        Mock Get-DFInstalledModule { }
        Update-DFModule | Should -BeNullOrEmpty
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { "$Object" -like '*no modules*' }
    }
}

Describe 'Update-DFModule with -All or -Name' {
    BeforeAll {
        # Stand-ins for PSResourceGet 1.3.1, with its rules and its way of reporting errors (the
        # comments name the source files). They share $script:Modules (what is installed) and
        # $script:Galleries (repository -> module -> versions), so an update changes what is read next.
        function script:Get-StatefulInstalled {
            [CmdletBinding()] param([string]$Scope = 'CurrentUser')
            if ($script:Unreadable -contains $Scope) { throw 'disk trouble' }
            $here = @($script:Modules | Where-Object Scope -eq $Scope)
            if (-not $here) { Write-Error -Message "No match was found for package '*'." -ErrorId InstalledPackageNotFound -Category ObjectNotFound; return }
            foreach ($module in $here) {
                $numbers, $label = $module.Version -split '-', 2
                New-FakeResource $module.Name $numbers -Prerelease "$label" -Repository $module.Repository
            }
        }
        function script:Find-StatefulResource {
            # Without -Prerelease only stable versions are found; a name with none is a non-terminating error (FindHelper.cs).
            [CmdletBinding()] param([string[]]$Name, [ValidateNotNullOrEmpty()][string[]]$Repository)
            $asked = if ($Repository) { $Repository } else { @($script:Galleries.Keys | Sort-Object) }
            foreach ($module in $Name) {
                $hits = @(foreach ($gallery in $asked) {
                    $stable = @(if ($script:Galleries[$gallery].ContainsKey($module)) { $script:Galleries[$gallery][$module] | Where-Object { $_ -notlike '*-*' } })
                    if ($stable) { New-FakeResource $module $stable[-1] -Repository $gallery }
                })
                if ($hits) { $hits } else { Write-Error -Message "Package '$module' could not be found." -ErrorId PackageNotFound }
            }
        }
        function script:Update-StatefulResource {
            [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
            param([string[]]$Name, [string]$Version, [ValidateNotNullOrEmpty()][string[]]$Repository, [string]$Scope = 'CurrentUser', [switch]$TrustRepository)
            $module = $Name[0]
            $script:Updates.Add([pscustomobject]@{
                Name = $Name -join ','; Version = $Version; Repository = $Repository -join ','; Scope = $Scope
                Trusted = [bool]$TrustRepository; Confirm = $PSBoundParameters['Confirm']; Bound = @($PSBoundParameters.Keys)
            })
            if (-not $PSCmdlet.ShouldProcess("Package to install: '$module', version: '$Version'")) { return }
            $mine = @($script:Modules | Where-Object { $_.Name -eq $module -and $_.Scope -eq $Scope })
            if (-not $mine) {
                Write-Error -Message "No installed packages were found with name '$module' in scope '$Scope'." -ErrorId NoInstalledPackagesFoundWithNameProvided
                return
            }
            # An omitted repository means the recorded one, and a blank name isn't found (UpdatePSResource.cs, RepositorySettings.cs).
            $gallery = if ($Repository) { $Repository[0] } else { $mine[0].Repository }
            if (-not $gallery -or -not $script:Galleries.ContainsKey($gallery)) { Write-Error -Message "Unable to find repository with Name '$gallery'." -ErrorId ErrorRetrievingSpecifiedRepository; return }
            if (-not $TrustRepository) { throw 'PSResourceGet asked whether to trust the repository' }
            # No version: the newest, previews included once a preview is installed.
            $target = if ($Version) { $Version } else { $script:Galleries[$gallery][$module][-1] }
            if ($target -notin $script:Galleries[$gallery][$module]) { Write-Error -Message "Package '$module' could not be found." -ErrorId PackageNotFound; return }
            # A failed download installs nothing, dependencies included (InstallHelper.cs, InstallPackages).
            if ($script:DownloadFails -contains $module) { Write-Error -Message "Unable to successfully install package '$module': 'no such host' to temporary installation path." -ErrorId InstallPackageFailed; return }
            # One already installed at this version or a newer one is passed over with only a verbose message.
            if ($script:InstallsNothing -contains $module -or @($mine | Where-Object { (Compare-DFModuleVersion $_.Version $target) -ge 0 })) { Write-Verbose 'already up to date'; return }
            # Dependencies go to the same scope, and are reinstalled when they are already there.
            $wanted = @(if ($script:Needs.ContainsKey($module)) { $script:Needs[$module] }) + @{ Name = $module; Version = $target }
            foreach ($package in $wanted) {
                $script:Modules = @($script:Modules | Where-Object { -not ($_.Name -eq $package.Name -and $_.Version -eq $package.Version -and $_.Scope -eq $Scope) }) +
                    (New-FakeInstalled $package.Name $package.Version $Scope $gallery)
                if ($script:Root) { New-FakeCopy $package.Name $package.Version $Scope -Needs "$($script:NewNeeds["$($package.Name) $($package.Version)"])" -Unlisted }
            }
            # An error can also come after the files are in place (InstallHelper.cs, DeleteInstallationTempPath).
            if ($script:FailsAfterInstall -contains $module) { Write-Error -Message 'the temporary folder is in use' -ErrorId errorDeletingTempInstallPath }
        }
        $script:Real = 'Microsoft.PowerShell.PSResourceGet'
        function script:Get-Summary($Results) { @($Results | ForEach-Object { "$($_.Module)|$($_.Scope)|$($_.Result)|$($_.Version)" }) }
    }
    BeforeEach {
        Set-Alias -Name "$script:Real\Get-InstalledPSResource" -Value Get-StatefulInstalled -Scope Script
        Set-Alias -Name "$script:Real\Find-PSResource" -Value Find-StatefulResource -Scope Script
        Set-Alias -Name "$script:Real\Update-PSResource" -Value Update-StatefulResource -Scope Script
        $script:Db = @{ gadget = New-FakeTool '{ "name": "gadget", "executable": "GadgetModule", "type": "module", "packages": { "psgallery": "GadgetModule" } }' }
        Mock Import-DFToolDb { $script:Db }
        $script:Elevated = $false
        Mock Test-DFElevated { $script:Elevated }
        Mock Write-Host { }
        $script:Updates = [System.Collections.Generic.List[object]]::new()
        $script:Unreadable = @(); $script:DownloadFails = @(); $script:InstallsNothing = @(); $script:FailsAfterInstall = @()
        $script:Needs = @{}
        $script:Root = $null; $script:NewNeeds = @{}
        $script:Modules = @(New-FakeInstalled Alpha 1.0.0; New-FakeInstalled Beta 2.0.0; New-FakeInstalled Gamma 3.0.0)
        $script:Galleries = @{
            PSGallery = @{ Alpha = @('1.0.0', '1.1.0', '2.0.0-beta1'); Beta = @('2.0.0'); Gamma = @('3.0.0', '3.1.0'); GadgetModule = @('1.0.0', '2.0.0') }
            Work      = @{}
        }
    }
    AfterEach {
        foreach ($name in 'Get-InstalledPSResource', 'Find-PSResource', 'Update-PSResource') { Set-Alias -Name "$script:Real\$name" -Value Stop-RealCall -Scope Script }
        $script:RealCalls | Should -BeNullOrEmpty
    }

    It '-All updates every module that has an update, and gives one result per module' {
        $results = @(Update-DFModule -All)
        Get-Summary $results | Should -Be @('Alpha|CurrentUser|Updated|1.1.0', 'Beta|CurrentUser|UpToDate|2.0.0', 'Gamma|CurrentUser|Updated|3.1.0')
        $results[0].Detail | Should -Be '1.0.0 -> 1.1.0'
        $script:Updates.Name | Should -Be @('Alpha', 'Gamma')
    }
    It '-Name updates only those named, in any letter case, once each' {
        Get-Summary (Update-DFModule -Name alpha, Beta, Alpha) | Should -Be @('Alpha|CurrentUser|Updated|1.1.0', 'Beta|CurrentUser|UpToDate|2.0.0')
        $script:Updates.Name | Should -Be @('Alpha')
    }
    It 'warns about an unknown name and handles the rest' {
        $results = @(Update-DFModule -Name Nonesuch, Alpha -WarningVariable warned -WarningAction SilentlyContinue)
        Get-Summary $results | Should -Be @('Alpha|CurrentUser|Updated|1.1.0')
        @($warned).Count | Should -Be 1
        "$warned" | Should -BeLike '*Nonesuch*'
    }
    It 'takes a name literally, so a wildcard never means several modules' {
        Update-DFModule -Name '*' -WarningVariable warned -WarningAction SilentlyContinue | Should -BeNullOrEmpty
        @($warned).Count | Should -Be 1
        $script:Updates.Count | Should -Be 0
    }
    It 'only lists with -All:$false' {
        (Update-DFModule -All:$false)[0].Update | Should -Be '1.1.0'
        $script:Updates.Count | Should -Be 0
    }
    It 'refuses -All together with -Name' {
        { Update-DFModule -All -Name Alpha } | Should -Throw -ErrorId 'AmbiguousParameterSet*'
    }

    It 'always names the exact version, scope and repository, and trusts the gallery for that call only' {
        # A preview is installed, which makes PSResourceGet offer previews unless a version is named.
        $script:Modules = @(New-FakeInstalled Alpha 1.1.0-rc1; New-FakeInstalled Gamma 3.0.0 AllUsers Work)
        $script:Galleries.Work.Gamma = @('3.0.0', '3.0.5')
        $script:Elevated = $true
        Get-Summary (Update-DFModule -All) | Should -Be @('Alpha|CurrentUser|Updated|1.1.0', 'Gamma|AllUsers|Updated|3.0.5')
        @($script:Updates | ForEach-Object { "$($_.Name) $($_.Version) $($_.Scope) $($_.Repository) $($_.Trusted)" }) | Should -Be @(
            'Alpha 1.1.0 CurrentUser PSGallery True', 'Gamma 3.0.5 AllUsers Work True')
        foreach ($update in $script:Updates) { foreach ($p in 'Version', 'Scope', 'Repository') { $update.Bound | Should -Contain $p } }
    }
    It 'never takes an update from another gallery when the original one is not recorded' {
        $script:Modules = @(New-FakeInstalled Alpha 1.0.0 -Repository '')
        $script:Galleries.Work.Alpha = @('1.5.0')
        $result = Update-DFModule -All
        Get-Summary $result | Should -Be @('Alpha|CurrentUser|Skipped|1.0.0')
        $result.Detail | Should -BeLike "*didn't record which gallery*"
        $script:Updates | Should -BeNullOrEmpty
    }
    It 'runs the update through Invoke-DFManagerCommand and nowhere else' {
        Mock Invoke-DFManagerCommand { [pscustomobject]@{ ExitCode = 0; Output = '' } }
        $null = Update-DFModule -Name Alpha
        Should -Invoke Invoke-DFManagerCommand -Times 1 -Exactly -ParameterFilter {
            $Operation -eq 'update' -and $Function -eq 'Microsoft.PowerShell.PSResourceGet\Update-PSResource' -and $Arguments.Version -eq '1.1.0'
        }
        $script:Updates.Count | Should -Be 0
    }
    It 'asks once, not a second time inside PowerShell''s own command' {
        # Its prompt would follow the caller's ConfirmPreference, so it is told outright not to ask.
        $null = Update-DFModule -Name Alpha
        $script:Updates[0].Bound | Should -Contain 'Confirm'
        [bool]$script:Updates[0].Confirm | Should -BeFalse
    }

    It '-WhatIf changes nothing with <Label>' -ForEach @(
        @{ Label = 'no other option'; Options = @{} }
        @{ Label = '-All'; Options = @{ All = $true } }
        @{ Label = '-Name'; Options = @{ Name = 'Alpha', 'Gamma' } }
    ) {
        $script:Modules += New-FakeInstalled Alpha 1.0.0 AllUsers
        $script:Elevated = $true
        $before = @($script:Modules | ForEach-Object { "$($_.Name) $($_.Version) $($_.Scope)" })
        $results = @(Update-DFModule @Options -WhatIf -WarningVariable warned -WarningAction SilentlyContinue)
        # ForEach-Object <property> obeys -WhatIf too, and once made every named module look unknown.
        $warned | Should -BeNullOrEmpty
        @($results | Where-Object { $_.PSObject.Properties['Result'] -and $_.Result -eq 'Updated' }) | Should -BeNullOrEmpty
        $script:Updates.Count | Should -Be 0
        @($script:Modules | ForEach-Object { "$($_.Name) $($_.Version) $($_.Scope)" }) | Should -Be $before
        Should -Invoke Write-Host -Times 0 -Exactly
    }

    It 'never passes a DotForge-managed module to an update, with <Label>' -ForEach @(
        @{ Label = '-All'; Options = @{ All = $true } }
        @{ Label = '-Name'; Options = @{ Name = 'gadgetmodule' } }
    ) {
        $script:Modules = @(New-FakeInstalled GadgetModule 1.0.0; New-FakeInstalled GadgetModule 1.0.0 AllUsers)
        $script:Elevated = $true
        $results = @(Update-DFModule @Options)
        $results.Result | Should -Be @('Skipped', 'Skipped')
        $results[0].Detail | Should -Be 'managed by DotForge: use Update-DFTool gadget'
        $script:Updates.Count | Should -Be 0
    }
    It 'skips a module whose available version is unknown (<Label>), with the reason' -ForEach @(
        @{ Label = 'not in the gallery'; Versions = @(); Options = @{ All = $true } }
        @{ Label = 'only previews'; Versions = @('9.0.0-beta1'); Options = @{ All = $true } }
        @{ Label = 'only previews, named'; Versions = @('9.0.0-beta1'); Options = @{ Name = 'Alpha' } }
    ) {
        $script:Modules = @(New-FakeInstalled Alpha 1.0.0)
        $script:Galleries.PSGallery.Alpha = $Versions
        $result = Update-DFModule @Options
        Get-Summary $result | Should -Be @('Alpha|CurrentUser|Skipped|1.0.0')
        $result.Detail | Should -BeLike '*PSGallery*'
        $script:Updates.Count | Should -Be 0
    }

    It 'skips an all-users module without administrator rights, and installs no copy for you' {
        $script:Modules = @(New-FakeInstalled Alpha 1.0.0 AllUsers; New-FakeInstalled Alpha 1.0.0; New-FakeInstalled Beta 2.0.0 AllUsers)
        $results = @(Update-DFModule -All)
        Get-Summary $results | Should -Be @('Alpha|AllUsers|Skipped|1.0.0', 'Alpha|CurrentUser|Updated|1.1.0', 'Beta|AllUsers|Skipped|2.0.0')
        $results[0].Detail | Should -BeLike '*all users*administrator*1.1.0*'
        $results[2].Detail | Should -BeLike '*all users*administrator*up to date*'
        $script:Updates.Scope | Should -Be @('CurrentUser')
    }
    It 'updates an all-users module in its own scope with administrator rights' {
        $script:Modules = @(New-FakeInstalled Alpha 1.0.0 AllUsers)
        $script:Elevated = $true
        Get-Summary (Update-DFModule -All) | Should -Be @('Alpha|AllUsers|Updated|1.1.0')
        @($script:Modules | Where-Object Scope -eq 'CurrentUser') | Should -BeNullOrEmpty
    }

    It 'reports an update that installs nothing newer as Failed, even without an error' {
        $script:InstallsNothing = @('Alpha')
        $result = Update-DFModule -Name Alpha
        Get-Summary $result | Should -Be @('Alpha|CurrentUser|Failed|1.0.0')
        $result.Detail | Should -BeLike '*1.1.0*not installed*'
        Should -Invoke Write-Host -Times 0 -Exactly
    }
    It 'one failure leaves the others Updated, and shows why it failed' {
        $script:DownloadFails = @('Alpha')
        $results = @(Update-DFModule -All)
        Get-Summary $results | Should -Be @('Alpha|CurrentUser|Failed|1.0.0', 'Beta|CurrentUser|UpToDate|2.0.0', 'Gamma|CurrentUser|Updated|3.1.0')
        $results[0].Detail | Should -BeLike '*no such host*'
    }
    It 'is Failed when PowerShell reports an error after installing, and says the new version is there' {
        $script:FailsAfterInstall = @('Alpha')
        $result = Update-DFModule -Name Alpha
        Get-Summary $result | Should -Be @('Alpha|CurrentUser|Failed|1.1.0')
        $result.Detail | Should -BeLike '*1.1.0 is installed*temporary folder is in use*'
    }
    It 'is Failed when the installed versions cannot be read afterwards' {
        Mock Invoke-DFManagerCommand { $script:Unreadable = @('CurrentUser'); [pscustomobject]@{ ExitCode = 0; Output = '' } }
        $result = Update-DFModule -Name Alpha
        $result.Result | Should -Be 'Failed'
        $result.Detail | Should -BeLike "*couldn't*disk trouble*"
    }

    It 'names a DotForge-managed module that changed as a dependency' {
        $script:Modules += New-FakeInstalled GadgetModule 1.0.0
        $script:Needs = @{ Alpha = @(@{ Name = 'GadgetModule'; Version = '2.0.0' }) }
        $results = @(Update-DFModule -All)
        ($results | Where-Object Module -eq Alpha).Detail | Should -BeLike '1.0.0 -> 1.1.0*GadgetModule 2.0.0*DotForge*'
        ($results | Where-Object Module -eq Gamma).Detail | Should -Be '3.0.0 -> 3.1.0'
        $script:Updates.Name | Should -Be @('Alpha', 'Gamma')
    }
    It 'does not report a dependency reinstalled at the same version' {
        $script:Modules += New-FakeInstalled GadgetModule 1.0.0
        $script:Needs = @{ Alpha = @(@{ Name = 'GadgetModule'; Version = '1.0.0' }) }
        (Update-DFModule -Name Alpha).Detail | Should -Be '1.0.0 -> 1.1.0'
    }
    It 'reports a module already updated as a dependency of an earlier one as Updated, without a second call' {
        $script:Needs = @{ Alpha = @(@{ Name = 'Gamma'; Version = '3.1.0' }) }
        $results = @(Update-DFModule -Name Alpha, Gamma)
        Get-Summary $results | Should -Be @('Alpha|CurrentUser|Updated|1.1.0', 'Gamma|CurrentUser|Updated|3.1.0')
        $script:Updates.Name | Should -Be @('Alpha')
    }

    It 'closes with a line about a new shell, only when something was updated' {
        $null = Update-DFModule -Name Beta
        Should -Invoke Write-Host -Times 0 -Exactly
        $null = Update-DFModule -All
        Should -Invoke Write-Host -Times 1 -Exactly
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { "$Object" -like '*new shell*' }
    }
    It 'displays the result with its reason as a table' {
        $result = Update-DFModule -Name Beta
        $result.PSObject.TypeNames | Should -Contain 'DotForge.ModuleResult'
        $result.PSStandardMembers.DefaultDisplayPropertySet.ReferencedPropertyNames | Should -Be @('Module', 'Scope', 'Result', 'Detail')
    }

    Context 'with -Prune' {
        BeforeAll {
            # Makes one version of a module in a scope's fake folder, the way PSResourceGet lays it out, and lists it unless -Unlisted.
            # -Needs is what goes in RequiredModules; -Extra is any other manifest line.
            function script:New-FakeCopy([string]$Name, [string]$Version, [string]$Scope = 'CurrentUser', [string]$Needs, [string]$Written, [string]$Extra, [switch]$Unlisted) {
                $numbers = ($Version -split '-', 2)[0]
                $folder = Join-Path $script:Root $Scope 'Modules' $Name $numbers
                $null = [IO.Directory]::CreateDirectory($folder)
                $lines = @('@{'; "ModuleVersion = '$($Written ? $Written : $numbers)'"; if ($Needs) { "RequiredModules = $Needs" }; $Extra; '}')
                [IO.File]::WriteAllLines((Join-Path $folder "$Name.psd1"), [string[]]$lines)
                [IO.File]::WriteAllText((Join-Path $folder 'code.dll'), 'x')
                if (-not $Unlisted) { $script:Modules += New-FakeInstalled $Name $Version $Scope }
            }
            function script:Test-FakeCopy([string]$Name, [string]$Version, [string]$Scope = 'CurrentUser') { Test-Path (Join-Path $script:Root $Scope 'Modules' $Name $Version) }
            function script:Get-FakeVersion([string]$Name, [string]$Scope = 'CurrentUser') {
                @($script:Modules | Where-Object { $_.Name -eq $Name -and $_.Scope -eq $Scope } | ForEach-Object { $_.Version } | Sort-Object)
            }
            function script:Uninstall-StatefulResource {
                # UninstallPSResource.cs, v1.3.1. It deletes folders, but only inside this test's own.
                [CmdletBinding(SupportsShouldProcess)]
                param([SupportsWildcards()][string[]]$Name, [ValidateNotNullOrEmpty()][string]$Version, [switch]$Prerelease, [switch]$SkipDependencyCheck, [string]$Scope = 'CurrentUser')
                $script:Removals.Add([pscustomobject]@{ Name = $Name -join ','; Version = $Version; Scope = $Scope; Skip = [bool]$SkipDependencyCheck; Bound = @($PSBoundParameters.Keys) })
                $all = @($script:Modules | Where-Object { $_.Name -like $Name[0] -and $_.Scope -eq $Scope })
                if (-not $all) { Write-Error -Message "Cannot uninstall version '$Version' of resource '$($Name[0])' because it does not exist" -ErrorId ResourceNotInstalled; return }
                # No version means every version.
                $targets = @($all | Where-Object { -not $PSBoundParameters.ContainsKey('Version') -or (Compare-DFModuleVersion $_.Version $Version) -eq 0 })
                # A version that isn't there is only a warning.
                if (-not $targets) { Write-Warning "Cannot uninstall version(s) matching '$Version ' of resource '$($Name[0])' because it does not exist."; return }
                foreach ($target in $targets) {
                    $numbers = ($target.Version -split '-', 2)[0]
                    if (-not $SkipDependencyCheck) {
                        # CheckIfDependency: only the exact or the minimum version, or the last copy; a maximum is never looked at.
                        $parents = @(foreach ($file in Get-ChildItem $script:Root -Recurse -Filter *.psd1 -File) {
                            $data = try { Import-PowerShellDataFile $file.FullName } catch { @{} }
                            foreach ($one in @($data['RequiredModules'])) {
                                if ($one -isnot [hashtable] -or $one.ModuleName -ne $target.Name) { continue }
                                $asked = $one['RequiredVersion'] ?? $one['ModuleVersion']
                                if ($asked -and [version]$asked -eq [version]$numbers) { $file.BaseName }
                            }
                        })
                        if ($parents) {
                            Write-Error -Message "Cannot uninstall version '$numbers' of '$($target.Name)'. This package is a dependency for: '$($parents -join ', ')'." -ErrorId UninstallPSResourcePackageIsADependency
                            return
                        }
                    }
                    if (-not $PSCmdlet.ShouldProcess("Uninstall resource '$($target.Name)', version '$numbers'")) { return }
                    $folder = [IO.Path]::GetFullPath((Join-Path $script:Root $Scope 'Modules' $target.Name $numbers))
                    if (-not $folder.StartsWith([IO.Path]::GetFullPath($script:Root))) { throw "a test tried to delete $folder" }
                    if ($script:NothingHappens) { return }
                    $locked = $script:InUse["$($target.Name) $($target.Version)"]
                    if ($locked) {
                        # Directory.Delete stops at the file in use; what came before it is gone, sometimes the gallery record too.
                        if ($locked -ne 'whole') { [IO.File]::Delete((Join-Path $folder "$($target.Name).psd1")) }
                        if ($locked -eq 'unlisted') { $script:Modules = @($script:Modules | Where-Object { $_ -ne $target }) }
                        Write-Error -Message "Parent directory '$folder' could not be deleted: Access denied to path while deleting path $folder" -ErrorId ErrorDeletingDirectory
                        return
                    }
                    [IO.Directory]::Delete($folder, $true)
                    $script:Modules = @($script:Modules | Where-Object { $_ -ne $target })
                    if ($script:FailsAfterRemoval) { Write-Error -Message "Parent directory could not be deleted: it is in use" -ErrorId ErrorDeletingParentDirectory }
                }
            }
            function script:Get-Kept($Result) { @($Result.Kept | ForEach-Object { "$($_.Version): $($_.Reason)" }) }
        }
        BeforeEach {
            Set-Alias -Name "$script:Real\Uninstall-PSResource" -Value Uninstall-StatefulResource -Scope Script
            $script:Root = Join-Path $TestDrive "prune-$([guid]::NewGuid())"
            foreach ($scope in 'CurrentUser', 'AllUsers') { $null = [IO.Directory]::CreateDirectory((Join-Path $script:Root $scope 'Modules')) }
            $null = [IO.Directory]::CreateDirectory((Join-Path $script:Root 'Other'))
            $script:Folders = @(
                [pscustomobject]@{ Scope = 'CurrentUser'; Path = (Join-Path $script:Root 'CurrentUser' 'Modules') }
                [pscustomobject]@{ Scope = 'AllUsers'; Path = (Join-Path $script:Root 'AllUsers' 'Modules') }
                [pscustomobject]@{ Scope = ''; Path = (Join-Path $script:Root 'Other') }
            )
            Mock Get-DFModuleFolder { $script:Folders }
            $script:Loaded = @()
            Mock Get-DFLoadedModule { $script:Loaded }
            Mock Get-DFUnreadToolRecord { }
            $script:Removals = [System.Collections.Generic.List[object]]::new()
            $script:InUse = @{}; $script:NothingHappens = $false; $script:FailsAfterRemoval = $false
            $script:Modules = @()
            # Beta is up to date at 2.0.0, with two old versions; Alpha has an update to 1.1.0.
            New-FakeCopy Beta 1.0.0; New-FakeCopy Beta 1.10.0; New-FakeCopy Beta 2.0.0; New-FakeCopy Alpha 0.9.0; New-FakeCopy Alpha 1.0.0
        }
        AfterEach { Set-Alias -Name "$script:Real\Uninstall-PSResource" -Value Stop-RealCall -Scope Script }

        It 'is an error without -All or -Name (<Label>), whatever ErrorAction says, and reads nothing' -ForEach @(
            @{ Label = 'alone'; Options = @{} }
            @{ Label = '-All:$false'; Options = @{ All = $false } }
            @{ Label = '-WhatIf'; Options = @{ WhatIf = $true } }
            # Update-Help is still the guard here, so reaching it fails the test too.
            @{ Label = '-UpdateHelp'; Options = @{ UpdateHelp = $true } }
            @{ Label = '-UpdateHelp -All:$false'; Options = @{ UpdateHelp = $true; All = $false } }
        ) {
            Mock Get-DFInstalledModule { throw 'it carried on' }
            { Update-DFModule -Prune @Options -ErrorAction SilentlyContinue } | Should -Throw -ErrorId 'PruneNeedsNameOrAll*'
            $script:Removals.Count | Should -Be 0
        }
        It 'removes old versions after a confirmed update, and of a module already up to date' {
            $results = @(Update-DFModule -All -Prune)
            Get-Summary $results | Should -Be @('Alpha|CurrentUser|Updated|1.1.0', 'Beta|CurrentUser|UpToDate|2.0.0')
            $results[0].Removed | Should -Be @('0.9.0', '1.0.0')
            $results[1].Removed | Should -Be @('1.0.0', '1.10.0')
            $results[0].Detail | Should -Be '1.0.0 -> 1.1.0; removed 0.9.0, 1.0.0'
            $results[1].Detail | Should -Be '2.0.0 is up to date; removed 1.0.0, 1.10.0'
            @($results | ForEach-Object { $_.Kept }) | Should -BeNullOrEmpty
            Get-FakeVersion Alpha | Should -Be @('1.1.0')
            Get-FakeVersion Beta | Should -Be @('2.0.0')
        }
        It 'removes nothing without -Prune' {
            $results = @(Update-DFModule -All)
            $script:Removals.Count | Should -Be 0
            @($results | ForEach-Object { $_.Removed }) | Should -BeNullOrEmpty
        }
        It '-Name prunes only those named' {
            $null = Update-DFModule -Name Beta -Prune
            Get-FakeVersion Beta | Should -Be @('2.0.0')
            Get-FakeVersion Alpha | Should -Be @('0.9.0', '1.0.0')
        }
        It 'gives a plain result when there is nothing old' {
            $script:Modules = @($script:Modules | Where-Object Version -eq '2.0.0')
            $result = Update-DFModule -Name Beta -Prune
            $result.Detail | Should -Be '2.0.0 is up to date'
            $script:Removals.Count | Should -Be 0
        }
        It 'removes one exact version at a time, naming the scope, through Invoke-DFManagerCommand, with PowerShell''s check on' {
            $script:Elevated = $true
            New-FakeCopy Beta 1.5.0 AllUsers; New-FakeCopy Beta 2.0.0 AllUsers
            # A user's own default must not switch the check off.
            $PSDefaultParameterValues['Uninstall-StatefulResource:SkipDependencyCheck'] = $true
            try { $null = Update-DFModule -Name Beta -Prune } finally { $PSDefaultParameterValues.Remove('Uninstall-StatefulResource:SkipDependencyCheck') }
            @($script:Removals | ForEach-Object { "$($_.Name) $($_.Version) $($_.Scope) $($_.Skip)" }) | Should -Be @(
                'Beta 1.5.0 AllUsers False', 'Beta 1.0.0 CurrentUser False', 'Beta 1.10.0 CurrentUser False')
            foreach ($removal in $script:Removals) { foreach ($p in 'Version', 'Scope', 'SkipDependencyCheck', 'Confirm') { $removal.Bound | Should -Contain $p } }

            New-FakeCopy Beta 1.0.0
            Mock Invoke-DFManagerCommand { [pscustomobject]@{ ExitCode = 0; Output = '' } }
            $count = $script:Removals.Count
            $null = Update-DFModule -Name Beta -Prune
            Should -Invoke Invoke-DFManagerCommand -Times 1 -Exactly -ParameterFilter { $Operation -eq 'remove' -and $Function -eq 'Microsoft.PowerShell.PSResourceGet\Uninstall-PSResource' }
            $script:Removals.Count | Should -Be $count
        }

        It '-WhatIf previews the update and the removals, and changes nothing' {
            $before = @($script:Modules | ForEach-Object { "$($_.Name) $($_.Version)" })
            Start-Transcript -Path (Join-Path $TestDrive 'whatif.txt') -Force | Out-Null
            try { $results = @(Update-DFModule -All -Prune -WhatIf) } finally { Stop-Transcript | Out-Null }
            $asked = @(Get-Content (Join-Path $TestDrive 'whatif.txt') | Where-Object { $_ -like 'What if:*' } | ForEach-Object { $_ -replace '^What if: Performing the operation ' })
            # Alpha's newest today, 1.0.0, is old once 1.1.0 is there.
            $asked | Should -Be @(
                '"Update to 1.1.0 from PSGallery" on target "Alpha 1.0.0 (CurrentUser)".'
                '"Remove old version" on target "Alpha 0.9.0 (CurrentUser)".'
                '"Remove old version" on target "Alpha 1.0.0 (CurrentUser)".'
                '"Remove old version" on target "Beta 1.0.0 (CurrentUser)".'
                '"Remove old version" on target "Beta 1.10.0 (CurrentUser)".')
            $results | Should -BeNullOrEmpty
            $script:Updates.Count + $script:Removals.Count | Should -Be 0
            @($script:Modules | ForEach-Object { "$($_.Name) $($_.Version)" }) | Should -Be $before
            Test-FakeCopy Alpha 0.9.0 | Should -BeTrue
        }
        It '-WhatIf updates no help either, and shows it last (<Label>)' -ForEach @(
            @{ Label = '-All -Prune'; Options = @{ All = $true; Prune = $true } }
            @{ Label = '-Name -Prune'; Options = @{ Name = 'Alpha'; Prune = $true } }
        ) {
            # Update-Help is still the guard here.
            Start-Transcript -Path (Join-Path $TestDrive 'whatif-help.txt') -Force | Out-Null
            try { $null = Update-DFModule @Options -UpdateHelp -WhatIf } finally { Stop-Transcript | Out-Null }
            $asked = @(Get-Content (Join-Path $TestDrive 'whatif-help.txt') | Where-Object { $_ -like 'What if:*' })
            $asked[0] | Should -BeLike '*Update to 1.1.0 from PSGallery*'
            $asked[-1] | Should -BeLike '*help files*'
            @($asked -like '*help files*').Count | Should -Be 1
            $script:Updates.Count + $script:Removals.Count | Should -Be 0
        }
        It 'updates help after the last removal, and before the closing line' {
            Enable-FakeHelp
            Mock Remove-DFModuleVersion {
                $script:Events.Add('remove')
                [pscustomobject]@{ Removed = $true; Confirmed = $true; Reason = ''; Note = ''; Installed = @($script:Modules) }
            }
            Mock Write-Host { $script:Events.Add("$Object") }
            try { $null = Update-DFModule -Name Alpha -Prune -UpdateHelp } finally { Disable-FakeHelp }
            $script:Events | Should -Be @('remove', 'remove', 'help', 'Open a new shell to use the new versions.')
        }
        It '-WhatIf applies the same reasons to keep a version, and -Verbose shows them' {
            New-FakeCopy Zeta 1.0.0 -Needs "@{ ModuleName = 'Alpha'; MaximumVersion = '1.0.5' }" -Unlisted
            $script:Loaded = @([pscustomobject]@{ Name = 'Beta'; Version = '1.0.0'; Path = '' }, [pscustomobject]@{ Name = 'Beta'; Version = '1.10.0'; Path = '' })
            $out = @(Update-DFModule -All -Prune -WhatIf -Verbose 4>&1)
            "$out" | Should -BeLike '*Alpha 1.0.0*would be kept: needed by Zeta 1.0.0*'
            # Nothing of Beta would change, so it has its normal result.
            $result = $out | Where-Object { $_ -isnot [System.Management.Automation.VerboseRecord] }
            $result.Module | Should -Be 'Beta'
            $result.Kept.Count | Should -Be 2
        }

        It 'removes nothing when the update <Label>' -ForEach @(
            @{ Label = 'could not download'; State = 'DownloadFails' }
            @{ Label = 'installed nothing'; State = 'InstallsNothing' }
            @{ Label = 'reported an error, though the new version is there'; State = 'FailsAfterInstall' }
        ) {
            Set-Variable -Name $State -Value @('Alpha') -Scope Script
            $result = Update-DFModule -Name Alpha -Prune
            $result.Result | Should -Be 'Failed'
            $script:Removals.Count | Should -Be 0
            $result.Removed | Should -BeNullOrEmpty
            $result.Kept[0].Version | Should -Be '0.9.0'
            $result.Detail | Should -BeLike '*kept 0.9.0*update failed*'
        }
        It 'removes nothing when the installed versions cannot be read after the update' {
            Mock Invoke-DFManagerCommand { $script:Unreadable = @('CurrentUser'); [pscustomobject]@{ ExitCode = 0; Output = '' } }
            (Update-DFModule -Name Alpha -Prune).Result | Should -Be 'Failed'
            Should -Invoke Invoke-DFManagerCommand -Times 1 -Exactly
            Should -Invoke Invoke-DFManagerCommand -Times 0 -Exactly -ParameterFilter { $Operation -eq 'remove' }
        }
        It 'removes nothing of a module whose available version is unknown' {
            $script:Galleries.PSGallery.Remove('Beta')
            $result = Update-DFModule -Name Beta -Prune
            $result.Result | Should -Be 'Skipped'
            @($result.Kept | ForEach-Object { $_.Version }) | Should -Be @('1.0.0', '1.10.0')
            $result.Detail | Should -BeLike 'available version unknown*; kept 1.0.0, 1.10.0'
            $script:Removals.Count | Should -Be 0
        }
        It 'never removes a version of a DotForge-managed module, with <Label>' -ForEach @(
            @{ Label = '-All'; Options = @{ All = $true } }
            @{ Label = '-Name'; Options = @{ Name = 'gadgetmodule' } }
        ) {
            $script:Elevated = $true
            foreach ($scope in 'CurrentUser', 'AllUsers') { New-FakeCopy GadgetModule 1.0.0 $scope; New-FakeCopy GadgetModule 2.0.0 $scope }
            $results = @(Update-DFModule @Options -Prune | Where-Object Module -eq GadgetModule)
            $results.Result | Should -Be @('Skipped', 'Skipped')
            @($script:Removals | Where-Object Name -eq GadgetModule) | Should -BeNullOrEmpty
            Get-FakeVersion GadgetModule AllUsers | Should -Be @('1.0.0', '2.0.0')
        }
        It 'removes nothing when a tool record could not be loaded, since it may manage the module' {
            Mock Get-DFUnreadToolRecord { 'broken' }
            $result = Update-DFModule -Name Beta -Prune
            $script:Removals.Count | Should -Be 0
            $result.Detail | Should -BeLike '*tool record broken*'
        }
        It 'keeps an all-users module''s old versions without administrator rights, and prunes them with' {
            New-FakeCopy Beta 1.0.0 AllUsers; New-FakeCopy Beta 1.9.0 AllUsers
            $script:Galleries.PSGallery.Beta = @('1.9.0')
            $null = Update-DFModule -Name Beta -Prune
            Get-FakeVersion Beta AllUsers | Should -Be @('1.0.0', '1.9.0')
            $script:Elevated = $true
            $null = Update-DFModule -Name Beta -Prune
            # 1.9.0 is older than your own 2.0.0, but it is the newest for all users.
            Get-FakeVersion Beta AllUsers | Should -Be @('1.9.0')
            Get-FakeVersion Beta | Should -Be @('2.0.0')
        }
        It 'keeps a preview when it is the newest, and prunes the stable versions before it' {
            New-FakeCopy Beta 3.0.0-beta1
            $result = Update-DFModule -Name Beta -Prune
            $result.Removed | Should -Be @('1.0.0', '1.10.0', '2.0.0')
            Get-FakeVersion Beta | Should -Be @('3.0.0-beta1')
        }
        It 'removes an old preview by its full version' {
            New-FakeCopy Beta 1.5.0-rc1
            (Update-DFModule -Name Beta -Prune).Removed | Should -Contain '1.5.0-rc1'
            $script:Removals.Version | Should -Contain '1.5.0-rc1'
        }

        It 'keeps a version that is loaded in this shell (<Label>)' -ForEach @(
            @{ Label = 'by version'; By = 'Version' }
            @{ Label = 'loaded from its folder under another name'; By = 'Folder' }
            @{ Label = 'only one of its assemblies'; By = 'Assembly' }
        ) {
            $folder = Join-Path $script:Folders[0].Path 'Beta' '1.10.0'
            $script:Loaded = @(switch ($By) {
                'Version' { [pscustomobject]@{ Name = 'beta'; Version = '1.10'; Path = '' } }
                'Folder' { [pscustomobject]@{ Name = 'Other'; Version = '0.0'; Path = $folder } }
                'Assembly' { [pscustomobject]@{ Name = ''; Version = ''; Path = (Join-Path $folder 'code.dll') } }
            })
            $result = Update-DFModule -Name Beta -Prune
            Get-Kept $result | Should -Be @('1.10.0: loaded in this shell')
            $result.Detail | Should -Be '2.0.0 is up to date; removed 1.0.0; kept 1.10.0 (loaded in this shell)'
        }

        It 'keeps the newest version that meets a need: <Need> keeps <Keeps>' -ForEach @(
            @{ Need = "@{ ModuleName = 'Beta'; ModuleVersion = '1.1'; MaximumVersion = '1.9' }"; Keeps = @('1.5.0') }
            @{ Need = "@{ ModuleName = 'Beta'; MaximumVersion = '1.9' }"; Keeps = @('1.5.0') }
            @{ Need = "@{ ModuleName = 'beta'; MaximumVersion = '1.*' }"; Keeps = @('1.10.0') }
            @{ Need = "@{ ModuleName = 'Beta'; RequiredVersion = '1.0.0' }"; Keeps = @('1.0.0') }
            @{ Need = "@{ ModuleName = 'Beta'; ModuleVersion = '1.2.0' }"; Keeps = @() }
            @{ Need = "'Beta', @{ ModuleName = 'Gamma'; RequiredVersion = '1.0.0' }"; Keeps = @() }
            # PowerShell calls 1.5.0 newer than 1.5, so it wouldn't load it for this: the one below is needed too.
            @{ Need = "@{ ModuleName = 'Beta'; MaximumVersion = '1.5' }"; Keeps = @('1.0.0', '1.5.0') }
            # Not something that can be interpreted, so every version stays.
            @{ Need = "@{ ModuleName = 'Beta'; ModuleVersion = 'latest' }"; Keeps = @('1.0.0', '1.5.0', '1.10.0') }
            @{ Need = "@{ ModuleName = 'Beta'; Version = '1.0.0' }"; Keeps = @('1.0.0', '1.5.0', '1.10.0') }
            @{ Need = "'..\..\Beta\1.0.0\Beta.psd1'"; Keeps = @('1.0.0', '1.5.0', '1.10.0') }
            @{ Need = "@{ ModuleVersion = '1.0.0' }"; Keeps = @('1.0.0', '1.5.0', '1.10.0') }
            @{ Need = "('Be' + 'ta')"; Keeps = @('1.0.0', '1.5.0', '1.10.0') }
            @{ Need = "if (`$PSEdition -eq 'Core') { @{ ModuleName = 'Beta'; RequiredVersion = '1.5.0' } } else { 'Gamma' }"; Keeps = @('1.5.0') }
        ) {
            New-FakeCopy Beta 1.5.0
            New-FakeCopy Zeta 1.0.0 -Needs $Need -Unlisted
            $result = Update-DFModule -Name Beta -Prune
            @($result.Kept | ForEach-Object { $_.Version }) | Should -Be $Keeps
            foreach ($one in $result.Kept) { $one.Reason | Should -BeLike '*Zeta 1.0.0*' }
            Get-FakeVersion Beta | Should -Be @($Keeps + '2.0.0' | Sort-Object)
            # DotForge's check, not PowerShell's: it never even asked for a needed one.
            @($script:Removals | Where-Object { $_.Version -in $Keeps }) | Should -BeNullOrEmpty
        }
        It 'counts what is needed by a module <Label>' -ForEach @(
            @{ Label = 'in the other scope'; Place = 'AllUsers/Modules/Zeta/1.0.0/Zeta.psd1' }
            @{ Label = 'without a gallery record, in another module folder'; Place = 'Other/Zeta/Zeta.psd1' }
            @{ Label = 'managed by DotForge'; Place = 'CurrentUser/Modules/GadgetModule/1.0.0/GadgetModule.psd1' }
            @{ Label = 'inside another module'; Place = 'Other/Big/2.0/lib/Zeta/Zeta.psd1' }
            @{ Label = 'inside another module, under another name'; Place = 'Other/Big/2.0/lib/inner.psd1' }
        ) {
            $file = Join-Path $script:Root $Place
            $null = [IO.Directory]::CreateDirectory((Split-Path $file))
            [IO.File]::WriteAllText($file, "@{ ModuleVersion = '1.0.0'; RequiredModules = @(@{ ModuleName = 'Beta'; MaximumVersion = '1.9' }) }")
            $result = Update-DFModule -Name Beta -Prune
            $result.Removed | Should -Be @('1.10.0')
            $result.Kept.Version | Should -Be '1.0.0'
        }
        It 'counts a versioned module in NestedModules, but not the module''s own files' {
            New-FakeCopy Zeta 1.0.0 -Unlisted -Extra "NestedModules = 'code.dll', @{ ModuleName = 'Beta'; RequiredVersion = '1.0.0' }"
            [IO.File]::WriteAllText((Join-Path $script:Folders[0].Path 'Beta/2.0.0/Beta.psd1'), "@{ ModuleVersion = '2.0.0'; NestedModules = 'code.dll', 'Beta.psm1' }")
            [IO.File]::WriteAllText((Join-Path $script:Folders[0].Path 'Beta/2.0.0/Beta.psm1'), '')
            Get-Kept (Update-DFModule -Name Beta -Prune) | Should -Be @('1.0.0: needed by Zeta 1.0.0')
        }
        It 'counts a GUID: a newer version with another one does not meet the need' {
            $old, $new = [guid]::NewGuid(), [guid]::NewGuid()
            foreach ($version in '1.0.0', '1.10.0', '2.0.0') { New-FakeCopy Beta $version -Unlisted -Extra "GUID = '$($version -eq '2.0.0' ? $new : $old)'" }
            New-FakeCopy Zeta 1.0.0 -Needs "@{ ModuleName = 'Beta'; ModuleVersion = '0.5'; GUID = '$old' }" -Unlisted
            (Update-DFModule -Name Beta -Prune).Kept.Version | Should -Be '1.10.0'
        }
        It 'counts a preview as its stable release, as PowerShell''s loader does' {
            New-FakeCopy Beta 1.9.0-rc1
            New-FakeCopy Zeta 1.0.0 -Needs "@{ ModuleName = 'Beta'; ModuleVersion = '1.9.0'; MaximumVersion = '1.9.9' }" -Unlisted
            (Update-DFModule -Name Beta -Prune).Kept.Version | Should -Be '1.9.0-rc1'
        }
        It 'counts what a module needs after its update, not before' {
            # Beta comes after Alpha here; Aaa comes before it, and its check must still wait for Alpha's update.
            New-FakeCopy Aaa 1.0.0; New-FakeCopy Aaa 2.0.0
            $script:Galleries.PSGallery.Aaa = @('2.0.0')
            $script:NewNeeds['Alpha 1.1.0'] = "@{ ModuleName = 'Beta'; MaximumVersion = '1.5' }, @{ ModuleName = 'Aaa'; MaximumVersion = '1.5' }"
            $results = @(Update-DFModule -All -Prune)
            Get-Kept $results[0] | Should -Be @('1.0.0: needed by Alpha 1.1.0')
            Get-Kept $results[2] | Should -Be @('1.0.0: needed by Alpha 1.1.0')
        }
        It 'checks again before each removal' {
            Mock Get-DFModuleManifest { $script:Reads++; & $script:ReadManifests }
            $script:Reads = 0
            $script:ReadManifests = { [pscustomobject]@{ Needs = @(); Problems = @(if ($script:Reads -gt 1) { 'something changed' }); Copies = @(foreach ($v in '1.0.0', '1.10.0', '2.0.0') {
                [pscustomobject]@{ Name = 'Beta'; Scope = 'CurrentUser'; Version = $v; Guid = ''; Folder = (Join-Path $script:Folders[0].Path 'Beta' $v); Obstacle = '' } }) } }
            $result = Update-DFModule -Name Beta -Prune
            $result.Removed | Should -Be @('1.0.0')
            Get-Kept $result | Should -BeLike '1.10.0:*something changed*'
        }

        It 'removes nothing when <Label>' -ForEach @(
            @{ Label = 'a manifest is not valid'; Break = { [IO.File]::WriteAllText((Join-Path $script:Folders[0].Path 'Alpha/0.9.0/Alpha.psd1'), '@{ broken') }; Why = '*Alpha.psd1*' }
            @{ Label = 'a manifest is empty'; Break = { [IO.File]::WriteAllText((Join-Path $script:Folders[0].Path 'Alpha/0.9.0/Alpha.psd1'), '') }; Why = '*Alpha.psd1*' }
            @{ Label = 'a manifest cannot be opened'; Break = { $script:Open = [IO.File]::Open((Join-Path $script:Folders[0].Path 'Alpha/0.9.0/Alpha.psd1'), 'Open', 'Read', 'None') }; Why = '*Alpha.psd1*' }
            @{ Label = 'a module folder is on a drive that is not there'; Break = { $script:Folders += [pscustomobject]@{ Scope = ''; Path = $script:NoDrive } }; Why = "*can't be reached*" }
            @{ Label = 'a module folder is not a full path'; Break = { $script:Folders += [pscustomobject]@{ Scope = ''; Path = 'modules' } }; Why = '*full path*' }
            @{ Label = 'a module folder cannot be read'; Break = { $file = Join-Path $script:Root 'file'; [IO.File]::WriteAllText($file, ''); $script:Folders += [pscustomobject]@{ Scope = ''; Path = $file } }; Why = "*can't be read*" }
            @{ Label = 'the other scope cannot be read'; Break = { $script:Unreadable = @('AllUsers') }; Why = '*AllUsers modules*disk trouble*' }
            @{ Label = 'both scopes are one folder'; Break = { $script:Folders[1].Path = $script:Folders[0].Path }; Why = '*same folder*' }
            @{ Label = 'the newest version has no manifest'; Break = { [IO.File]::Delete((Join-Path $script:Folders[0].Path 'Beta/2.0.0/Beta.psd1')) }; Why = "*couldn't confirm that 2.0.0*" }
        ) {
            $script:NoDrive = if ($IsWindows) { "$([char[]]'QXYZWVUT' | Where-Object { -not [IO.Directory]::Exists("${_}:\") } | Select-Object -First 1):\Modules" } else { 'relative' }
            $script:Open = $null
            & $Break
            # Also where the caller hides errors.
            $ErrorActionPreference = 'SilentlyContinue'
            try { $result = Update-DFModule -Name Beta -Prune -WarningAction SilentlyContinue } finally { if ($script:Open) { $script:Open.Dispose() } }
            $script:Removals.Count | Should -Be 0
            $result.Result | Should -Be 'UpToDate'
            @($result.Kept | ForEach-Object { $_.Version }) | Should -Be @('1.0.0', '1.10.0')
            $result.Detail | Should -BeLike $Why
        }
        It 'treats a module folder that does not exist as empty' {
            $script:Folders += [pscustomobject]@{ Scope = ''; Path = (Join-Path $script:Root 'nowhere' 'Modules') }
            (Update-DFModule -Name Beta -Prune).Removed.Count | Should -Be 2
        }
        It 'an unreadable file inside a module only keeps what it mentions' {
            $folder = Join-Path $script:Root 'Other' 'Big' 'templates'
            $null = [IO.Directory]::CreateDirectory($folder)
            [IO.File]::WriteAllText((Join-Path $folder 'new.psd1'), "@{ ModuleVersion = <%version%>; RequiredModules = 'Alpha' ")
            $results = @(Update-DFModule -All -Prune)
            $results[0].Removed | Should -BeNullOrEmpty
            $results[0].Detail | Should -BeLike '*new.psd1*'
            $results[1].Removed.Count | Should -Be 2
        }
        It 'keeps a version when <Label>' -ForEach @(
            @{ Label = 'its manifest says another version'; Break = { New-FakeCopy Beta 1.0.0 -Written 1.7.0 -Unlisted }; Why = '*manifest*' }
            @{ Label = 'it is listed twice'; Break = { $script:Modules += New-FakeInstalled Beta 1.0.0 }; Why = '*more than once*' }
            @{ Label = 'a script has the module''s name'; Break = {
                $null = [IO.Directory]::CreateDirectory((Join-Path $script:Root 'CurrentUser' 'Scripts')); [IO.File]::WriteAllText((Join-Path $script:Root 'CurrentUser' 'Scripts' 'Beta.ps1'), '') }; Why = '*script with the same name*' }
            @{ Label = 'its folder is a link'; Break = {
                $target = Join-Path $script:Root 'elsewhere'; $link = Join-Path $script:Folders[0].Path 'Beta' '1.0.0'
                [IO.Directory]::Move($link, $target); $null = New-Item -ItemType ($IsWindows ? 'Junction' : 'SymbolicLink') -Path $link -Target $target }; Why = '*link*' }
        ) {
            & $Break
            $result = Update-DFModule -Name Beta -Prune
            Get-Kept $result | Where-Object { $_ -like '1.0.0:*' } | Should -BeLike $Why
            @($script:Removals | Where-Object Version -eq '1.0.0') | Should -BeNullOrEmpty
            Test-FakeCopy Beta 1.0.0 | Should -BeTrue
        }
        It 'removes nothing when the newest version came with an update that failed' {
            $script:Galleries.PSGallery.Beta = @('2.0.0', '2.1.0')
            $script:Needs = @{ Alpha = @(@{ Name = 'Beta'; Version = '2.1.0' }) }
            $script:FailsAfterInstall = @('Alpha')
            $results = @(Update-DFModule -Name Alpha, Beta -Prune)
            Get-Summary $results | Should -Be @('Alpha|CurrentUser|Failed|1.1.0', 'Beta|CurrentUser|Updated|2.1.0')
            $results[1].Detail | Should -BeLike '*another module''s update, which failed*'
            $script:Removals.Count | Should -Be 0
        }
        It 'removes nothing when another update changed the newest version afterwards' {
            # Aaa was already looked at and up to date when Alpha brought a newer one.
            New-FakeCopy Aaa 1.0.0; New-FakeCopy Aaa 2.0.0
            $script:Galleries.PSGallery.Aaa = @('2.0.0')
            $script:Needs = @{ Alpha = @(@{ Name = 'Aaa'; Version = '2.5.0' }) }
            $result = Update-DFModule -Name Aaa, Alpha -Prune | Where-Object Module -eq Aaa
            $result.Detail | Should -BeLike '*changed to 2.5.0*'
            Get-FakeVersion Aaa | Should -Be @('1.0.0', '2.0.0', '2.5.0')
        }

        It 'reports a version Windows would not remove, and the update still counts' {
            $script:InUse = @{ 'Alpha 1.0.0' = 'whole' }
            $result = Update-DFModule -Name Alpha -Prune
            $result.Result | Should -Be 'Updated'
            $result.Removed | Should -Be @('0.9.0')
            Get-Kept $result | Should -BeLike "1.0.0: couldn't be removed:*Access denied*"
            $result.Detail | Should -BeLike "1.0.0 -> 1.1.0; removed 0.9.0; kept 1.0.0 (couldn't be removed:*Access denied*"
            Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { "$Object" -like '*new shell*' }
        }
        It 'says so when a version is only partly removed (<_>)' -ForEach 'listed', 'unlisted' {
            $script:InUse = @{ 'Beta 1.0.0' = $_ }
            $result = Update-DFModule -Name Beta -Prune
            Get-Kept $result | Should -BeLike '1.0.0: only partly removed*Beta*1.0.0*Access denied*'
            $result.Removed | Should -Be @('1.10.0')
        }
        It 'counts a version as removed when it is gone, and still passes on the error' {
            $script:FailsAfterRemoval = $true
            $result = Update-DFModule -Name Beta -Prune
            $result.Result | Should -Be 'UpToDate'
            $result.Removed | Should -Be @('1.0.0', '1.10.0')
            $result.Kept | Should -BeNullOrEmpty
            $result.Detail | Should -BeLike '*1.0.0 is gone, but*in use*'
        }
        It 'does not say a version was removed when PowerShell did nothing' {
            $script:NothingHappens = $true
            $result = Update-DFModule -Name Beta -Prune
            $result.Removed | Should -BeNullOrEmpty
            $result.Kept.Reason | Should -BeLike '*still there*'
        }
        It 'keeps a version PowerShell itself refuses to remove, with its reason' {
            # A minimum of 1.10.0: 2.0.0 meets it, so DotForge allows it, but PowerShell doesn't.
            New-FakeCopy Zeta 1.0.0 -Needs "@{ ModuleName = 'Beta'; ModuleVersion = '1.10.0' }" -Unlisted
            $result = Update-DFModule -Name Beta -Prune
            $result.Removed | Should -Be @('1.0.0')
            Get-Kept $result | Should -BeLike '1.10.0:*dependency for*Zeta*'
        }
        It 'stops when the installed versions cannot be read after a removal' {
            Mock Invoke-DFManagerCommand { $script:Unreadable = @('CurrentUser'); [pscustomobject]@{ ExitCode = 0; Output = '' } }
            $result = Update-DFModule -Name Beta -Prune
            Should -Invoke Invoke-DFManagerCommand -Times 1 -Exactly
            $result.Removed | Should -BeNullOrEmpty
            Get-Kept $result | Should -BeLike "*couldn't*confirm*"
        }
        It 'asks before each removal, and keeps a version you decline' {
            $old = @($script:Modules | Where-Object Name -eq Beta)
            $row = Get-DFModuleUpdate -Installed $old -Managed @{}
            $declines = [pscustomobject]@{ } | Add-Member -MemberType ScriptMethod -Name ShouldProcess -Value { $false } -PassThru
            $done = Invoke-DFModulePrune -Row $row -Result (New-DFModuleResult -Row $row -Result UpToDate) -Installed $old -Cmdlet $declines
            Get-Kept $done.Result | Should -Be @('1.0.0: you chose to keep it', '1.10.0: you chose to keep it')
            $script:Removals.Count | Should -Be 0
        }
        It 'shows Module, Scope, Result and Detail, as before' {
            (Update-DFModule -Name Beta -Prune).PSStandardMembers.DefaultDisplayPropertySet.ReferencedPropertyNames | Should -Be @('Module', 'Scope', 'Result', 'Detail')
        }
    }

    Context 'with -UpdateHelp' {
        BeforeEach { Enable-FakeHelp }
        AfterEach { Disable-FakeHelp }

        It 'updates help once, after every module, and before the closing line' {
            Mock Write-Host { $script:Events.Add("$Object") }
            Mock Invoke-DFModuleUpdate { $script:Events.Add("update $($Row.Module)"); [pscustomobject]@{ Result = (New-DFModuleResult -Row $Row -Result Updated); Installed = $Installed } }
            $null = Update-DFModule -All -UpdateHelp
            $script:Events | Should -Be @('update Alpha', 'update Gamma', 'help', 'Open a new shell to use the new versions.')
        }
        It 'updates help for every module with -Name too, without a closing line when nothing was updated' {
            Get-Summary (Update-DFModule -Name Beta -UpdateHelp) | Should -Be @('Beta|CurrentUser|UpToDate|2.0.0')
            $script:HelpUpdates.Count | Should -Be 1
            $script:HelpUpdates[0].Bound | Should -Not -Contain 'Module'
            Should -Invoke Write-Host -Times 0 -Exactly
        }
        It 'updates help when <Label>' -ForEach @(
            @{ Label = 'the only name is unknown'; Have = $true; Options = @{ Name = 'Nonesuch' } }
            @{ Label = 'no modules are installed'; Have = $false; Options = @{ All = $true } }
        ) {
            if (-not $Have) { $script:Modules = @() }
            Update-DFModule @Options -UpdateHelp -WarningAction SilentlyContinue | Should -BeNullOrEmpty
            $script:HelpUpdates.Count | Should -Be 1
        }
        It 'gives one short warning for all help problems, and the same results as without them' {
            $script:HelpProblems = @("Failed to update Help for the module(s) 'Alpha, Beta'", "Failed to update Help for the module(s) 'Gamma'")
            $ErrorActionPreference = 'Stop'
            $results = @(Update-DFModule -All -UpdateHelp -WarningVariable warned -WarningAction SilentlyContinue -ErrorVariable failed)
            Get-Summary $results | Should -Be @('Alpha|CurrentUser|Updated|1.1.0', 'Beta|CurrentUser|UpToDate|2.0.0', 'Gamma|CurrentUser|Updated|3.1.0')
            $results.Detail | Should -Be @('1.0.0 -> 1.1.0', '2.0.0 is up to date', '3.0.0 -> 3.1.0')
            @($warned).Count | Should -Be 1
            Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { "$Object" -like '*new shell*' }
        }
        It 'keeps the results when the whole help update fails' {
            $script:HelpStops = 'no help today'
            $results = @(Update-DFModule -Name Alpha -UpdateHelp -WarningVariable warned -WarningAction SilentlyContinue)
            Get-Summary $results | Should -Be @('Alpha|CurrentUser|Updated|1.1.0')
            @($warned).Count | Should -Be 1
            "$warned" | Should -BeLike '*no help today*'
            Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { "$Object" -like '*new shell*' }
        }
        It 'updates no help without it (<Label>)' -ForEach @(
            @{ Label = 'no options'; Options = @{} }
            @{ Label = '-All'; Options = @{ All = $true } }
            @{ Label = '-UpdateHelp:$false'; Options = @{ UpdateHelp = $false } }
        ) {
            @(Update-DFModule @Options).Count | Should -Be 3
            $script:HelpUpdates.Count | Should -Be 0
        }
    }
}

Describe 'Update-DFModule with only -UpdateHelp' {
    BeforeEach {
        Enable-FakeHelp
        # Not one of these may be reached: it touches no modules, and doesn't even read them.
        foreach ($name in 'Import-DFToolDb', 'Get-DFInstalledModule', 'Find-DFModuleVersion', 'Invoke-DFManagerCommand') { Mock $name { throw 'it looked at modules' } }
    }
    AfterEach {
        Disable-FakeHelp
        $script:RealCalls | Should -BeNullOrEmpty
    }

    It 'updates help for all modules, and touches none (<Label>)' -ForEach @(
        @{ Label = 'alone'; Options = @{} }
        @{ Label = '-All:$false'; Options = @{ All = $false } }
    ) {
        Update-DFModule -UpdateHelp @Options -WarningVariable warned | Should -BeNullOrEmpty
        $warned | Should -BeNullOrEmpty
        $script:HelpUpdates.Count | Should -Be 1
        $script:HelpUpdates[0].Bound | Should -Not -Contain 'Module'
    }
    It 'asks once, not a second time inside PowerShell''s own command' {
        Update-DFModule -UpdateHelp
        $script:HelpUpdates[0].Bound | Should -Contain 'Confirm'
        [bool]$script:HelpUpdates[0].Confirm | Should -BeFalse
    }
    It '-WhatIf updates no help, and says what it would do' {
        Disable-FakeHelp
        Start-Transcript -Path (Join-Path $TestDrive 'help.txt') -Force | Out-Null
        try { Update-DFModule -UpdateHelp -WhatIf } finally { Stop-Transcript | Out-Null }
        @(Get-Content (Join-Path $TestDrive 'help.txt') | Where-Object { $_ -like 'What if:*help files*' }).Count | Should -Be 1
    }
    It 'calls modules without downloadable help normal, and shows PowerShell''s own words only with -Verbose' {
        $script:HelpProblems = @("Failed to update Help for the module(s) 'Alpha, Beta'")
        $out = @(Update-DFModule -UpdateHelp -Verbose 3>&1 4>&1)
        $warning = @($out | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
        $warning.Count | Should -Be 1
        "$warning" | Should -BeLike '*common*no downloadable help*offline*'
        "$warning" | Should -Not -BeLike '*Failed*'
        "$($out | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] })" | Should -BeLike "*'Alpha, Beta'*"
    }
}

Describe 'Get-DFModuleFolder' {
    BeforeEach { $script:SavedPath = $Env:PSModulePath }
    AfterEach { $Env:PSModulePath = $script:SavedPath }
    It 'gives your folder, the all-users one, and the rest of PSModulePath' {
        $PSUserContentPath = Join-Path $TestDrive 'mine'
        $Env:PSModulePath = @((Join-Path $TestDrive 'mine' 'Modules'), (Join-Path $TestDrive 'extra'), '') -join [IO.Path]::PathSeparator
        $folders = @(& $script:RealModuleFolder)
        $folders.Scope | Should -Be @('CurrentUser', 'AllUsers', '')
        $folders[0].Path | Should -Be (Join-Path $PSUserContentPath 'Modules')
        $folders[1].Path | Should -BeLike '*[Pp]ower[Ss]hell?Modules'
        $folders[2].Path | Should -Be (Join-Path $TestDrive 'extra')
    }
    It 'uses the Documents folder where PowerShell does not say' {
        $PSUserContentPath = ''
        (& $script:RealModuleFolder)[0].Path | Should -BeLike '*[Pp]ower[Ss]hell?Modules'
    }
}

Describe 'Get-DFLoadedModule' {
    It 'lists loaded modules, and assemblies by their file' {
        $loaded = @(& $script:RealLoadedModule)
        $loaded | Where-Object { $_.Name -eq 'Pester' -and $_.Version } | Should -Not -BeNullOrEmpty
        @($loaded | Where-Object { -not $_.Name -and $_.Path -like '*Pester.dll' }).Count | Should -BeGreaterThan 0
    }
}

Describe 'Get-DFUnreadToolRecord' {
    It 'names records that were not loaded, and user records the shipped one stands in for' {
        $shipped = (New-Item -ItemType Directory (Join-Path $TestDrive 'shipped')).FullName
        $user = (New-Item -ItemType Directory (Join-Path $TestDrive 'user')).FullName
        foreach ($name in 'good', 'broken', 'shadowed') { Set-Content (Join-Path $shipped "$name.json") '{}' }
        foreach ($name in 'mine', 'shadowed') { Set-Content (Join-Path $user "$name.json") '{}' }
        $db = @{ good = [pscustomobject]@{ source = 'builtin' }; shadowed = [pscustomobject]@{ source = 'builtin' }; mine = [pscustomobject]@{ source = 'user' } }
        Get-DFUnreadToolRecord -ToolDb $db -ToolsPath $shipped -UserToolsPath $user | Should -Be @('broken', 'shadowed')
    }
    It 'finds nothing wrong with the shipped records' {
        Get-DFUnreadToolRecord -ToolDb (Import-DFToolDb -ToolsPath "$PSScriptRoot/../Tools") -UserToolsPath '' | Should -BeNullOrEmpty
    }
}
