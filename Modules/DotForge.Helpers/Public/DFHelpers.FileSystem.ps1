#Requires -Version 7.2

function New-DFFile {
    <#
    .SYNOPSIS
        Creates a file or updates its timestamp if it already exists (touch equivalent).
    .PARAMETER Path
        One or more file paths to create or touch.
    .DESCRIPTION
        Mimics the Unix touch command: creates an empty file if it doesn't exist,
        or updates LastWriteTime to the current time if it does. Accepts multiple
        paths and pipeline input.
    .EXAMPLE
        New-DFFile readme.md

        Creates readme.md or updates its timestamp if it already exists.
    .EXAMPLE
        touch foo.txt bar.txt

        Touches multiple files at once using the touch alias.
    .OUTPUTS
        None
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/pickers-and-helpers.md
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromRemainingArguments)]
        [string[]]$Path
    )
    process {
        foreach ($p in $Path) {
            if (Test-Path $p) {
                (Get-Item $p).LastWriteTime = Get-Date
            } else {
                New-Item -ItemType File -Path $p | Out-Null
            }
        }
    }
}
function Get-DFAllItem {
    <#
    .SYNOPSIS
        Lists a folder with its hidden files (la).
    .DESCRIPTION
        Get-ChildItem -Force. DotForge names it la when neither eza, lsd nor a
        coreutils gives you a better one.
    .PARAMETER Path
        The folders or files to list. Default: the current folder.
    .EXAMPLE
        Get-DFAllItem

        Lists everything in the current folder, hidden files included.
    .EXAMPLE
        la $HOME

        Lists your home folder, using the la alias.
    .OUTPUTS
        System.IO.FileInfo and System.IO.DirectoryInfo.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/pickers-and-helpers.md
    #>
    [CmdletBinding()]
    param([Parameter(Position = 0, ValueFromRemainingArguments)][string[]]$Path = '.')
    Get-ChildItem -Path $Path -Force
}
function Get-DFWhich {
    <#
    .SYNOPSIS
        Returns the full path of an executable on the PATH (which equivalent).
    .PARAMETER Name
        Name of the executable to locate.
    .PARAMETER All
        Return every matching executable on PATH, in PATH order, instead of just
        the first.
    .DESCRIPTION
        Finds an executable on PATH, as Get-Command -CommandType Application does,
        and returns only its full path. Without -All it returns the first match in
        PATH order, which is the one that runs when you type the name. Use -All to
        list every match, including shadowed copies, to diagnose PATH ordering.
        Matches any extension in PATHEXT (.exe, .cmd, .bat, ...). Aliases and
        functions are not considered; use Get-Command for those. Returns nothing
        when there is no match.
    .EXAMPLE
        Get-DFWhich git

        Returns the full path of the git executable found first on PATH.
    .EXAMPLE
        which python -All

        Returns all python executables on PATH using the which alias, useful for
        diagnosing which interpreter would be used.
    .OUTPUTS
        System.String — the full path of the matching executable(s).
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/pickers-and-helpers.md
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline)]
        [string]$Name,
        [switch]$All
    )
    process {
        # Get-Command -CommandType Application already returns every PATH match,
        # in PATH order, with or without -All, so take the first one ourselves.
        $found = Get-Command -Name $Name -CommandType Application -ErrorAction Ignore |
            Select-Object -ExpandProperty Source
        if ($All) { $found } else { $found | Select-Object -First 1 }
    }
}
function Open-DFItem {
    <#
    .SYNOPSIS
        Opens a file or URL using the system default application (open equivalent).
    .PARAMETER Path
        One or more file paths or URLs to open.
    .DESCRIPTION
        Provides a familiar open command consistent with macOS and Linux
        conventions. Each path is opened with the OS-registered default handler:
        files and directories through Invoke-Item (so wildcards work), and URLs
        (anything starting with scheme://) through Start-Process. A path that
        doesn't exist writes a non-terminating error and the rest still open.
    .EXAMPLE
        Open-DFItem report.pdf

        Opens report.pdf in the default PDF viewer.
    .EXAMPLE
        open https://example.com

        Opens the URL in the default browser using the open alias.
    .OUTPUTS
        None
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/pickers-and-helpers.md
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromRemainingArguments)]
        [string[]]$Path
    )
    process {
        foreach ($p in $Path) {
            # Invoke-Item reads 'https:' as a PowerShell drive name and fails, so a
            # URI scheme goes to the shell's protocol handler instead.
            if ($p -match '^[a-z][a-z0-9+.-]+://') { Start-Process -FilePath $p }
            else { Invoke-Item $p }
        }
    }
}
function Remove-DFItemRecurseForce {
    <#
    .SYNOPSIS
        Deletes files and folders with everything in them, for good and without asking (rm -rf equivalent).
    .PARAMETER Path
        One or more files or folders to delete. Wildcards work; a path that exists
        exactly as written is never treated as a wildcard.
    .DESCRIPTION
        Deletes each path permanently, including hidden and read-only items; nothing
        goes to the Recycle Bin (use Move-DFItemToRecycleBin, trash, for that). A path
        that doesn't exist is skipped silently, as rm -f does. A junction or symbolic
        link is removed without touching what it points to. Use -WhatIf to see what
        would be deleted.

        Refuses, with an error, to delete a drive root, your home folder, the current
        folder, or any folder that contains one of those. Only file system paths are
        accepted.
    .EXAMPLE
        Remove-DFItemRecurseForce node_modules -WhatIf

        Names the folder that would be deleted and deletes nothing.
    .EXAMPLE
        rmrf dist, build, *.log

        Deletes two folders and every .log file here, using the rmrf alias.
    .OUTPUTS
        None
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/pickers-and-helpers.md
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromRemainingArguments)]
        [string[]]$Path
    )
    process {
        foreach ($match in $Path | ForEach-Object { Resolve-DFDeletionTarget $_ }) {
            if ($match.Problem) { Write-Error $match.Problem; continue }
            if ($PSCmdlet.ShouldProcess($match.Target, 'Delete permanently')) {
                Remove-Item -LiteralPath $match.Target -Recurse -Force -Confirm:$false
            }
        }
    }
}
function Move-DFItemToRecycleBin {
    <#
    .SYNOPSIS
        Moves files and folders to the Windows Recycle Bin, where you can restore them.
    .PARAMETER Path
        One or more files or folders to recycle. Wildcards work; a path that exists
        exactly as written is never treated as a wildcard.
    .DESCRIPTION
        Sends each path to the Recycle Bin without asking, including hidden and
        read-only items. An item that can't be recycled (on a network drive, for
        example) is left where it is with an error, never deleted for good. A path
        that doesn't exist is an error too. A junction or symbolic link is recycled
        without touching what it points to. Use -WhatIf to see what would go.

        Refuses, with an error, a drive root, your home folder, the current folder,
        or any folder that contains one of those. Windows only. To delete
        permanently, use Remove-DFItemRecurseForce (rmrf).
    .EXAMPLE
        Move-DFItemToRecycleBin old-notes -WhatIf

        Names the folder that would be recycled and moves nothing.
    .EXAMPLE
        trash draft.md, *.bak

        Recycles one file and every .bak file here, using the trash alias.
    .OUTPUTS
        None
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/pickers-and-helpers.md
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromRemainingArguments)]
        [string[]]$Path
    )
    process {
        if (-not $IsWindows) { Write-Error 'trash needs the Windows Recycle Bin; nothing was moved.'; return }
        foreach ($p in $Path) {
            $found = @(Resolve-DFDeletionTarget $p)
            if (-not $found) { Write-Error "No file or folder matches '$p'."; continue }

            foreach ($match in $found) {
                if ($match.Problem) { Write-Error $match.Problem; continue }
                $target = $match.Target
                if (-not $PSCmdlet.ShouldProcess($target, 'Move to the Recycle Bin')) { continue }
                $result = try { Send-DFItemToRecycleBin $target } catch { $_.Exception.Message }
                switch ($result) {
                    'Recycled' { }
                    'NoRecycleBin' { Write-Error "Windows can't recycle '$target', so it was left where it is. rmrf deletes it for good." }
                    default { Write-Error "Couldn't recycle '$target'; it may be open in another program or need administrator rights ($result)." }
                }
            }
        }
    }
}
