#Requires -Version 7.2
# A small PC for the tests of uninstalling: programs in folders, and stand-ins for package managers that list and uninstall them.
# Dot-source it after the module's files. Start-TestUninstall goes in BeforeEach, Stop-TestUninstall in AfterEach.

function New-TestProgram([string]$Path) { $file = Join-Path $script:Pc $Path; $null = [IO.Directory]::CreateDirectory((Split-Path $file)); [IO.File]::WriteAllText($file, "program $Path"); ConvertTo-DFPath $file }
# The empty files Windows makes for a program of an app: one in apps-alias, and one in a folder named after each app.
function New-TestApp([string]$File, [string[]]$App) {
    foreach ($folder in @('') + $App) { $path = Join-Path $script:Pc "apps-alias/$folder/$File"; $null = [IO.Directory]::CreateDirectory((Split-Path $path)); [IO.File]::WriteAllText($path, '') }
}
function Get-TestHome([string]$Path) { Format-DFHomePath (ConvertTo-DFPath (Join-Path $script:Pc $Path)) }
# An empty PC with five package managers and one tool. A test may start over with it: what was there before the first start is what Stop-TestUninstall puts back.
$script:PcStarted = $false
function Initialize-TestPc {
    if ($script:PcStarted) { Stop-TestUninstall }
    $script:SavedPath = $Env:Path; $script:SavedModules = $Env:PSModulePath; $script:PcStarted = $true
    Get-ChildItem $TestDrive -Recurse -Force -Attributes ReparsePoint -ErrorAction Ignore | ForEach-Object { $_.Delete() }
    Remove-Item (Join-Path $TestDrive '*') -Recurse -Force -ErrorAction Ignore
    Set-DFTestXdg; Reset-DFTestSession; Set-DFTestConfig @{}
    $script:Pc = Join-Path $TestDrive 'pc'; $null = New-Item -ItemType Directory $script:Pc
    $script:Listed = @{ store = @{}; wing = @{}; crate = @{}; gallery = @{} }
    $script:Db = @{}
    # A folder for each package; ordinary installers; one folder for all its programs; modules; a version manager.
    Add-TestTool '{ "name": "store", "executable": "store.exe", "packages": {}, "installs": { "from": "store", "install": ["store", "install", "{id}"], "remove": ["store", "uninstall", "{id}"], "list": "Get-StoreList", "putsIn": ["PC/apps/{id}"], "feeds": { "list": ["store", "feeds"], "add": ["store", "add", "{name}"], "id": "{feed}/{id}" } } }'
    Add-TestTool '{ "name": "wing", "executable": "wing.exe", "packages": {}, "installs": { "from": "wing", "install": ["wing", "install", "{id}"], "remove": ["wing", "uninstall", "--id", "{id}"], "list": "Get-WingList", "putsIn": ["PC/portable/{id}_*"] } }'
    Add-TestTool '{ "name": "crate", "executable": "crate.exe", "packages": {}, "installs": { "from": "crates", "install": ["crate", "install", "{id}"], "remove": ["crate", "uninstall", "{id}"], "list": "Get-CrateList", "putsIn": ["PC/crate/bin"], "foundAfterLoad": true } }'
    Add-TestTool '{ "name": "gallery", "executable": "gallery.exe", "packages": {}, "installs": { "from": "psgallery", "install": ["gallery", "{id}"], "remove": ["gallery", "remove", "{id}"], "list": "Get-GalleryList", "putsIn": ["PC/mine/Modules/{id}"] } }'
    Add-TestTool '{ "name": "vers", "executable": "vers.exe", "packages": {}, "installs": { "from": "vers", "install": ["vers", "{id}"], "putsIn": ["PC/versions"], "foundAfterLoad": true } }'
    Add-TestTool '{ "name": "jq", "executable": "jq.exe", "packages": { "store": "jq", "wing": "Test.jq", "crates": "jq-rs" } }'
    foreach ($name in 'store', 'wing', 'crate', 'gallery', 'vers') { $null = New-TestProgram "managers/$name.exe" }
    Set-TestPath managers, apps/jq/current, windows
    $null = New-Item -ItemType Directory (Join-Path $script:Pc 'windows')
}
# Folders this shell looks in, in that order.
function Set-TestPath([string[]]$Folder) { $Env:Path = @($Folder | ForEach-Object { Join-Path $script:Pc $_ }) -join [IO.Path]::PathSeparator }
function Add-TestTool([string]$Json) { $record = ConvertTo-DFToolRecord ($Json.Replace('PC', $script:Pc.Replace('\', '/')) | ConvertFrom-Json); $script:Db[$record.name] = $record }
function Set-TestEntry([string]$Name, [hashtable]$Field) { Update-DFMachineRecord { param([hashtable]$Tools) $entry = [ordered]@{}; foreach ($key in $Field.Keys) { $entry[$key] = $Field[$key] }; $Tools[$Name] = $entry } }
# What each package manager lists: manager -> id -> version.
function Get-TestListed([string]$Manager) { foreach ($id in $script:Listed[$Manager].Keys) { [pscustomobject]@{ Id = $id; Installed = $script:Listed[$Manager][$id]; Available = $null } } }
function Get-StoreList { Get-TestListed store }
function Get-WingList { Get-TestListed wing }
function Get-CrateList { Get-TestListed crate }
function Get-GalleryList { Get-TestListed gallery }
function Get-TestPlan([string]$Name = 'jq') { Get-DFUninstallPlan -Tool $script:Db[$Name] -Lookup (New-DFInventoryLookup -ToolDb $script:Db) -Cache @{} }
function Get-TestAnswer([string]$Name = 'jq', [string]$For = 'Remove') { $answer = Get-DFUninstallAnswer -Plan (Get-TestPlan $Name) -For $For; "$(if ($answer.Go) { 'goes' } else { 'stays' }): $($answer.Text)" }
function Get-TestLines([string[]]$Name = 'jq') { @(Write-DFUninstallPlan -Plan @($Name | ForEach-Object { Get-TestPlan $_ }) 6>&1 | ForEach-Object { "$_".TrimEnd() }) }

# A PC where jq is there twice, store's and the one in windows, and rg once. The first folder in PATH is windows.
function Start-TestUninstall {
    Initialize-TestPc
    Add-TestTool '{ "name": "rg", "executable": "rg.exe", "packages": { "store": "rg" } }'
    Add-TestTool '{ "name": "plug", "executable": "plug.exe", "requires": ["jq"], "packages": { "store": "plug", "wing": "Test.plug" } }'
    foreach ($name in 'jq', 'rg') { $null = New-TestProgram "apps/$name/current/$name.exe"; $script:Listed.store[$name] = '1.0' }
    $null = New-TestProgram 'windows/jq.exe'
    Set-TestPath managers, windows, apps/jq/current, apps/rg/current, apps/plug/current, other
    $script:Ran = [System.Collections.Generic.List[string]]::new()
    $script:Shown = [System.Collections.Generic.List[string]]::new()
    $script:Then = @{}   # package -> what else happens while its manager uninstalls it
    Mock Import-DFManagerOps { }
    Mock Get-DFRegistryPath { '' }
    Mock Import-DFToolDb { $script:Db }
    Mock Write-Host { $script:Shown.Add([string]$Object) }
    # A package manager that uninstalls what it lists.
    Mock Invoke-DFManagerCommand {
        $script:Ran.Add($Argv -join ' ')
        $id = $Argv[-1]; $manager = $Argv[0]
        $script:Listed[$manager].Remove($id)
        $folder = Join-Path $script:Pc "apps/$id"
        if ($manager -eq 'store' -and (Test-Path $folder)) { [IO.Directory]::Delete($folder, $true) }
        if ($script:Then[$id]) { & $script:Then[$id] }
        [pscustomobject]@{ ExitCode = 0; Output = '' }
    }
}
function Stop-TestUninstall { $script:PcStarted = $false; $Env:Path = $script:SavedPath; $Env:PSModulePath = $script:SavedModules; Set-DFTestConfig $null; Restore-DFTestXdg }
function Remove-Test([string[]]$Name, [hashtable]$With = @{}) { @(Remove-DFTool -Name $Name -Confirm:$false @With | ForEach-Object { "$($_.Tool) $($_.Result)$(if ($_.Result -ne 'Removed') { ": $($_.Detail)" })" }) }
