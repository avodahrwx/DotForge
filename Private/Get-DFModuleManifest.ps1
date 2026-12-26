#Requires -Version 7.2

function Get-DFModuleFolder {
    <#
    .SYNOPSIS
        The folders PowerShell looks for modules in: your own, the all-users one, then the rest of PSModulePath. Tests replace this function.
    .DESCRIPTION
        The first two are worked out the way PSResourceGet does for -Scope
        (Utils.cs, GetStandardPlatformPaths), so a module found there is the one
        that a removal with that scope would delete. Only builds paths; it reads nothing.
    .OUTPUTS
        PSCustomObject per folder: Scope (CurrentUser, AllUsers, or empty for the rest), Path.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    if ([OperatingSystem]::IsWindows()) {
        $userRoot = [IO.Path]::Combine([Environment]::GetFolderPath('MyDocuments'), 'PowerShell')
        $sharedRoot = [IO.Path]::Combine([Environment]::GetFolderPath('ProgramFiles'), 'PowerShell')
    } else {
        $userRoot = [IO.Path]::Combine($HOME, '.local', 'share', 'powershell')
        $sharedRoot = '/usr/local/share/powershell'
    }
    # Newer PowerShell versions say where your own content is.
    $userContent = [string](Get-Variable -Name PSUserContentPath -ValueOnly -ErrorAction Ignore)
    if (-not [string]::IsNullOrWhiteSpace($userContent)) { $userRoot = $userContent }
    $scoped = [ordered]@{ CurrentUser = [IO.Path]::Combine($userRoot, 'Modules'); AllUsers = [IO.Path]::Combine($sharedRoot, 'Modules') }
    foreach ($scope in $scoped.Keys) { [pscustomobject]@{ Scope = $scope; Path = $scoped[$scope] } }
    foreach ($entry in "$Env:PSModulePath" -split [IO.Path]::PathSeparator) {
        if ($entry.Trim() -and $entry -cnotin $scoped.Values) { [pscustomobject]@{ Scope = ''; Path = $entry.Trim() } }
    }
}

function Get-DFLoadedModule {
    <#
    .SYNOPSIS
        Lists what this shell has loaded: modules, nested ones included, and assemblies. Tests replace this function.
    .DESCRIPTION
        Assemblies count because a removed module's stay in use until the shell
        closes, so Windows would delete the rest of its folder and keep them.
    .OUTPUTS
        PSCustomObject: Name and Version (empty for an assembly), Path (the module's folder or the assembly's file; may be empty).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    foreach ($module in Microsoft.PowerShell.Core\Get-Module -All) {
        [pscustomobject]@{ Name = $module.Name; Version = [string]$module.Version; Path = [string]$module.ModuleBase }
    }
    foreach ($assembly in [AppDomain]::CurrentDomain.GetAssemblies()) {
        if (-not $assembly.IsDynamic -and $assembly.Location) { [pscustomobject]@{ Name = ''; Version = ''; Path = $assembly.Location } }
    }
}

function Expand-DFManifestValue {
    <#
    .SYNOPSIS
        Reads one value of a module manifest without running it: its items, or an Unclear object for a part that has to be run.
    .DESCRIPTION
        A manifest may choose with if ($PSEdition ...); every branch is read.
    .PARAMETER Value
        The value's syntax tree.
    .OUTPUTS
        Strings and hashtables; for each unclear part a PSCustomObject: Unclear (its text), Built (it could contain names the text doesn't show).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Management.Automation.Language.Ast]$Value)
    if ($Value -is [System.Management.Automation.Language.IfStatementAst]) {
        $branches = @(foreach ($clause in $Value.Clauses) { $clause.Item2 }) + @(if ($Value.ElseClause) { $Value.ElseClause })
        foreach ($branch in $branches) { foreach ($statement in $branch.Statements) { Expand-DFManifestValue -Value $statement } }
        return
    }
    try {
        foreach ($item in @($Value.SafeGetValue())) { if ($null -ne $item) { $item } }
    } catch {
        $comparisons = 'Ieq', 'Ine', 'Igt', 'Ige', 'Ilt', 'Ile', 'Ceq', 'Cne', 'And', 'Or'
        $known = 'PSScriptRoot', 'PSEdition', 'PSVersionTable', 'IsWindows', 'IsLinux', 'IsMacOS', 'true', 'false', 'null'
        $builder = $Value.Find({
            param($node)
            ($node -is [System.Management.Automation.Language.BinaryExpressionAst] -and "$($node.Operator)" -notin $comparisons) -or
            ($node -is [System.Management.Automation.Language.VariableExpressionAst] -and $node.VariablePath.UserPath -notin $known) -or
            $node -is [System.Management.Automation.Language.CommandAst] -or $node -is [System.Management.Automation.Language.InvokeMemberExpressionAst]
        }, $true)
        [pscustomobject]@{ Unclear = $Value.Extent.Text; Built = [bool]$builder }
    }
}

function ConvertTo-DFModuleNeed {
    <#
    .SYNOPSIS
        Turns one RequiredModules or NestedModules item into what it asks for, or nothing when any version will do.
    .PARAMETER Item
        A string, a hashtable, or Expand-DFManifestValue's Unclear object.
    .PARAMETER Folder
        The manifest's folder. A path to something inside it is the module's own file, not a need.
    .PARAMETER By
        Who asks, for messages: "Zeta 1.0.0".
    .OUTPUTS
        PSCustomObject: By, Name, Minimum, Maximum, Required, Guid (each empty when not asked for), Unclear (text that can't be
        interpreted: every version of a module named there may be needed), Any (nothing says which module it is).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)]$Item, [Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$By)
    $need = [pscustomobject]@{ By = $By; Name = ''; Minimum = ''; Maximum = ''; Required = ''; Guid = ''; Unclear = ''; Any = $false }
    if ($Item.PSObject.Properties['Unclear']) {
        $need.Unclear = $Item.Unclear
        $need.Any = $Item.Built
        return $need
    }
    $isTable = $Item -is [System.Collections.IDictionary]
    $name = if ($isTable) { [string]$Item['ModuleName'] } elseif ($Item -is [string]) { $Item } else { '' }
    if ([string]::IsNullOrWhiteSpace($name)) { $need.Any = $true; return $need }
    if ($name -match '[\\/:@{}$*?]|\.(psd1|psm1|ps1|dll|cdxml|exe)$') {
        $own = [IO.Path]::GetFullPath($Folder) + [IO.Path]::DirectorySeparatorChar
        $target = [IO.Path]::GetFullPath(($name -replace '[\\/]', [IO.Path]::DirectorySeparatorChar), $own)
        if ($target.StartsWith($own, [StringComparison]::OrdinalIgnoreCase)) {
            foreach ($extension in '', '.psd1', '.psm1', '.dll') {
                if ([IO.File]::Exists("$target$extension") -or [IO.Directory]::Exists("$target$extension")) { return }
            }
        }
        $need.Unclear = $name
        return $need
    }
    if (-not $isTable) { return }

    $need.Name = $name
    foreach ($key in $Item.Keys) {
        $text = "$($Item[$key])".Trim()
        switch ($key) {
            'ModuleName' { }
            'ModuleVersion' { $need.Minimum = $text }
            'RequiredVersion' { $need.Required = $text }
            'MaximumVersion' {
                # 1.* means any 1.x: PowerShell fills in the largest numbers (ModuleCmdletBase.cs, GetMaximumVersion).
                if ($text -match '^(\d{1,9}\.){1,3}\*$') { $text = (@($text.Substring(0, $text.Length - 2) -split '\.') + @('999999999') * 3)[0..3] -join '.' }
                $need.Maximum = $text
            }
            'GUID' {
                $guid = [guid]::Empty
                if ([guid]::TryParse($text, [ref]$guid)) { $need.Guid = "$guid" } else { $need.Unclear = $name }
            }
            default { $need.Unclear = $name }
        }
    }
    foreach ($limit in $need.Minimum, $need.Maximum, $need.Required) { if ($limit -and -not (Test-DFVersionNumber $limit)) { $need.Unclear = $name } }
    if ($need.Required -and ($need.Minimum -or $need.Maximum)) { $need.Unclear = $name }
    if ($need.Unclear -or $need.Minimum -or $need.Maximum -or $need.Required -or $need.Guid) { $need }
}

function Test-DFVersionNumber {
    <#
    .SYNOPSIS
        Whether a text is two to four numbers with dots, which Compare-DFModuleVersion can compare.
    .PARAMETER Text
        The text.
    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Position = 0)][string]$Text)
    $Text -match '^[0-9]{1,9}(\.[0-9]{1,9}){1,3}$'
}

function Read-DFModuleManifest {
    <#
    .SYNOPSIS
        Reads one .psd1 file as a module manifest, without running it.
    .DESCRIPTION
        Neither Import-PowerShellDataFile nor Test-ModuleManifest fits: the first
        refuses a manifest with an if in it, and the second drops maximum versions.
    .PARAMETER Path
        The file. One not named after its folder counts only when it mentions required modules: most are translations.
    .OUTPUTS
        PSCustomObject: Path, Name, Folder, Version (as written), Guid, Needs (ConvertTo-DFModuleNeed), Problem (why it couldn't be
        read, or empty). Nothing for a file that isn't a manifest.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Path)
    $folder = [IO.Path]::GetDirectoryName($Path)
    $name = [IO.Path]::GetFileNameWithoutExtension($Path)
    $parent = [IO.Path]::GetFileName($folder)
    if (Test-DFVersionNumber $parent) { $parent = [IO.Path]::GetFileName([IO.Path]::GetDirectoryName($folder)) }
    $isModule = $name -eq $parent
    $manifest = [pscustomobject]@{ Path = $Path; Name = $name; Folder = $folder; Version = ''; Guid = ''; Needs = @(); Problem = '' }
    try {
        $text = [IO.File]::ReadAllText($Path)
        if (-not $isModule -and $text -notmatch 'RequiredModules|NestedModules') { return }
        $tokens = $errors = $null
        $tree = [System.Management.Automation.Language.Parser]::ParseInput($text, $Path, [ref]$tokens, [ref]$errors)
        $statements = @(if ($tree.EndBlock) { $tree.EndBlock.Statements })
        $table = if ($statements.Count -eq 1 -and $statements[0] -is [System.Management.Automation.Language.PipelineAst]) { $statements[0].GetPureExpression() }
        if ($errors.Count -or $table -isnot [System.Management.Automation.Language.HashtableAst]) {
            # A file that isn't named like a module (a template, say) can only need what it mentions.
            if ($isModule) { $manifest.Problem = "$Path isn't a readable module manifest" }
            else { $manifest.Needs = @(ConvertTo-DFModuleNeed -Item ([pscustomobject]@{ Unclear = $text; Built = $false }) -Folder $folder -By $Path) }
            return $manifest
        }
        $values = @{}
        foreach ($pair in $table.KeyValuePairs) { $values[[string]$pair.Item1.SafeGetValue()] = $pair.Item2 }
        foreach ($field in @{ Key = 'ModuleVersion'; Property = 'Version' }, @{ Key = 'GUID'; Property = 'Guid' }) {
            $found = @(if ($values.ContainsKey($field.Key)) { Expand-DFManifestValue -Value $values[$field.Key] })
            if ($found.Count -eq 1 -and -not $found[0].PSObject.Properties['Unclear']) { $manifest.($field.Property) = "$($found[0])".Trim() }
        }
        $manifest.Needs = @(foreach ($key in 'RequiredModules', 'NestedModules') {
            if (-not $values.ContainsKey($key)) { continue }
            foreach ($item in Expand-DFManifestValue -Value $values[$key]) { ConvertTo-DFModuleNeed -Item $item -Folder $folder -By "$name $($manifest.Version)".Trim() }
        })
    } catch {
        $manifest.Problem = "$Path can't be read: $($_.Exception.Message)"
    }
    $manifest
}

function Get-DFModuleManifest {
    <#
    .SYNOPSIS
        Reads the manifest of every module PowerShell can find: where each version is, and which versions of other modules it needs.
    .DESCRIPTION
        Includes modules without a gallery record, such as ones another program
        installed, and modules inside other modules. Reads files only; nothing is imported.
    .OUTPUTS
        PSCustomObject: Copies (one per version in a scope's own folder: Name, Scope, Version as written, Guid, Folder, Obstacle, which is
        why PowerShell could remove something else with it, or empty), Needs (ConvertTo-DFModuleNeed), Problems (what couldn't be read).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()
    $copies = [System.Collections.Generic.List[object]]::new()
    $needs = [System.Collections.Generic.List[object]]::new()
    $problems = [System.Collections.Generic.List[string]]::new()
    $realFolders = @{}
    foreach ($place in Get-DFModuleFolder) {
        $content = Get-DFModuleFolderContent -Place $place
        if ($content.Problem) { $problems.Add($content.Problem) }
        if ($place.Scope) { $realFolders[$place.Scope] = $content.RealFolder }
        foreach ($file in $content.Files) {
            $manifest = Read-DFModuleManifest -Path $file
            if (-not $manifest) { continue }
            if ($manifest.Problem) { $problems.Add($manifest.Problem); continue }
            foreach ($need in $manifest.Needs) { $needs.Add($need) }
            # Only <module>\<version>\<module>.psd1 is a version PSResourceGet can remove.
            $parts = @([IO.Path]::GetRelativePath($content.Root, $file) -split '[\\/]')
            if (-not $place.Scope -or $parts.Count -ne 3 -or $parts[0] -ne $manifest.Name) { continue }
            $isLink = [IO.DirectoryInfo]::new($manifest.Folder).LinkTarget -or [IO.DirectoryInfo]::new([IO.Path]::Combine($content.Root, $parts[0])).LinkTarget
            $obstacle = if ($isLink) { 'its folder is a link to another place' }
            elseif ($manifest.Name -in $content.Scripts) { 'a script with the same name is installed, and PowerShell could remove that too' }
            else { '' }
            $copies.Add([pscustomobject]@{
                Name = $manifest.Name; Scope = $place.Scope; Version = $manifest.Version; Guid = $manifest.Guid; Folder = $manifest.Folder; Obstacle = $obstacle
            })
        }
    }
    if ($realFolders.Count -eq 2 -and $realFolders.CurrentUser -and $realFolders.CurrentUser -eq $realFolders.AllUsers) {
        $problems.Add('your modules and the all-users modules are in the same folder')
    }
    [pscustomobject]@{ Copies = $copies.ToArray(); Needs = $needs.ToArray(); Problems = $problems.ToArray() }
}

function Get-DFModuleFolderContent {
    <#
    .SYNOPSIS
        Lists the .psd1 files under one module folder, and the scripts installed beside it.
    .PARAMETER Place
        One of Get-DFModuleFolder's results.
    .OUTPUTS
        PSCustomObject: Root, RealFolder (for a scope's folder: Root with links followed), Files, Scripts (names), Problem (why it couldn't be read, or
        empty). A folder that isn't there has no files and no problem.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$Place)
    $content = [pscustomobject]@{ Root = $Place.Path; RealFolder = ''; Files = @(); Scripts = @(); Problem = '' }
    $options = [IO.EnumerationOptions]@{ RecurseSubdirectories = $true; MaxRecursionDepth = 30; IgnoreInaccessible = $false; AttributesToSkip = 0; MatchCasing = 'CaseInsensitive' }
    try {
        $isFull = $Place.Path -match '^~([\\/]|$)' -or [IO.Path]::IsPathFullyQualified($Place.Path)
        if (-not $isFull) { $content.Problem = "the module folder '$($Place.Path)' isn't a full path"; return $content }
        $root = $content.Root = ConvertTo-DFPath $Place.Path
        if (-not [IO.Directory]::Exists($root)) {
            # Not there means empty; a drive that isn't there, or a folder that can't be opened, means unknown.
            if (-not [IO.Directory]::Exists([IO.Path]::GetPathRoot($root))) { $content.Problem = "the module folder '$root' can't be reached"; return $content }
            try { $null = [IO.File]::GetAttributes($root) } catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] { return $content }
        }
        if ($Place.Scope) { $content.RealFolder = Resolve-DFFolderLink -Path $root }
        $content.Files = [IO.Directory]::GetFiles($root, '*.psd1', $options)
        $scriptFolder = [IO.Path]::Combine([string][IO.Path]::GetDirectoryName($root), 'Scripts')
        if ($Place.Scope -and [IO.Directory]::Exists($scriptFolder)) {
            $content.Scripts = @(foreach ($file in [IO.Directory]::GetFiles($scriptFolder)) { [IO.Path]::GetFileNameWithoutExtension($file) })
        }
    } catch {
        $content.Problem = "the module folder '$($Place.Path)' can't be read: $($_.Exception.Message)"
    }
    $content
}

function Resolve-DFFolderLink {
    <#
    .SYNOPSIS
        A folder's real path, with links followed in it and in the folders above it.
    .PARAMETER Path
        An absolute path to a folder that exists.
    .OUTPUTS
        System.String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    # A drive's root has no parent, and can't be asked for a link target.
    $parent = [IO.Path]::GetDirectoryName($Path)
    if (-not $parent) { return $Path }
    $target = [IO.Directory]::ResolveLinkTarget($Path, $true)
    if ($target) { return ConvertTo-DFPath $target.FullName }
    [IO.Path]::Combine((Resolve-DFFolderLink -Path $parent), [IO.Path]::GetFileName($Path))
}
