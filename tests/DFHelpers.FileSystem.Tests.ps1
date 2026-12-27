BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
}

Describe 'New-DFFile' {
    It 'creates a new empty file when path does not exist' {
        $path = Join-Path $TestDrive 'newfile.txt'
        touch $path
        Test-Path $path | Should -BeTrue
        (Get-Item $path).Length | Should -Be 0
    }

    It 'updates LastWriteTime when file already exists' {
        $path = Join-Path $TestDrive 'existing.txt'
        New-Item -ItemType File -Path $path | Out-Null
        $oldTime = (Get-Item $path).LastWriteTime
        Start-Sleep -Milliseconds 100
        touch $path
        (Get-Item $path).LastWriteTime | Should -BeGreaterThan $oldTime
    }

    It 'accepts multiple paths' {
        $a = Join-Path $TestDrive 'a.txt'
        $b = Join-Path $TestDrive 'b.txt'
        touch $a $b
        Test-Path $a | Should -BeTrue
        Test-Path $b | Should -BeTrue
    }
}

Describe 'Get-DFWhich' {
    It 'returns the full path of a known executable' {
        $result = which pwsh
        $result | Should -Not -BeNullOrEmpty
        $result | Should -Match '(?i)\.exe$'
    }

    It 'returns nothing silently for an unknown command' {
        $result = which nonexistent-command-xyz-df
        $result | Should -BeNullOrEmpty
    }

    It '-All does not throw' {
        { which pwsh -All } | Should -Not -Throw
    }

    It '-All returns all matches when multiple exist' {
        $results = which pwsh -All
        $results | Should -Not -BeNullOrEmpty
    }

    Context 'with the same command in two PATH folders' {
        BeforeAll {
            # Get-Command -CommandType Application lists every PATH match even
            # without -All, so which has to pick the first one itself.
            $script:savedPath = $Env:PATH
            $script:first  = Join-Path $TestDrive 'first'
            $script:second = Join-Path $TestDrive 'second'
            foreach ($d in $script:first, $script:second) {
                New-Item -ItemType Directory -Path $d -Force | Out-Null
                Set-Content -Path (Join-Path $d 'dfwhichprobe.cmd') -Value '@echo off'
            }
            $Env:PATH = $script:first + [IO.Path]::PathSeparator + $script:second +
                        [IO.Path]::PathSeparator + $Env:PATH
        }
        AfterAll { $Env:PATH = $script:savedPath }

        It 'returns only the first match, the one that runs' {
            @(which dfwhichprobe) | Should -Be @(Join-Path $script:first 'dfwhichprobe.cmd')
        }

        It 'returns every match in PATH order with -All' {
            @(which dfwhichprobe -All) | Should -Be @(
                (Join-Path $script:first 'dfwhichprobe.cmd'),
                (Join-Path $script:second 'dfwhichprobe.cmd'))
        }
    }
}

Describe 'Open-DFItem' {
    It 'calls Invoke-Item for a single path' {
        Mock Invoke-Item { }
        open 'somefile.txt'
        Should -Invoke Invoke-Item -Times 1 -ParameterFilter { $Path -eq 'somefile.txt' }
    }

    It 'calls Invoke-Item once per path for multiple paths' {
        Mock Invoke-Item { }
        open 'a.txt' 'b.txt'
        Should -Invoke Invoke-Item -Times 2
    }

    It 'opens a URL with Start-Process, not Invoke-Item' {
        # Invoke-Item treats 'https:' as a PowerShell drive and fails.
        Mock Invoke-Item { }
        Mock Start-Process { }
        open 'https://example.com'
        Should -Invoke Start-Process -Times 1 -ParameterFilter { $FilePath -eq 'https://example.com' }
        Should -Invoke Invoke-Item -Times 0
    }
}

Describe 'Remove-DFItemRecurseForce' {
    BeforeEach {
        $script:work = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:work | Out-Null
        Push-Location $script:work
    }
    AfterEach { Pop-Location }

    It 'deletes several paths, with hidden and read-only contents' {
        New-Item -ItemType Directory -Path 'a/b', 'c' | Out-Null
        New-Item -ItemType File -Path 'a/b/locked.txt', 'a/hidden.txt' | Out-Null
        (Get-Item 'a/b/locked.txt').IsReadOnly = $true
        (Get-Item 'a/hidden.txt').Attributes = 'Hidden'
        rmrf a c
        Get-ChildItem -Force | Should -BeNullOrEmpty
    }

    It 'expands wildcards' {
        New-Item -ItemType File -Path 'x.log', 'y.log', 'keep.txt' | Out-Null
        rmrf *.log
        (Get-ChildItem).Name | Should -Be 'keep.txt'
    }

    It 'takes an existing name with brackets literally' {
        New-Item -ItemType File -Path '[ab]', 'a' | Out-Null
        rmrf '[ab]'
        (Get-ChildItem).Name | Should -Be 'a'
    }

    It 'accepts pipeline input' {
        New-Item -ItemType File -Path 'one', 'two' | Out-Null
        Get-ChildItem | rmrf
        Get-ChildItem | Should -BeNullOrEmpty
    }

    It 'skips a missing path silently' {
        { rmrf missing -ErrorAction Stop } | Should -Not -Throw
    }

    It 'deletes nothing with -WhatIf' {
        New-Item -ItemType File -Path 'keep.txt' | Out-Null
        rmrf keep.txt -WhatIf
        'keep.txt' | Should -Exist
    }

    It 'removes a junction, <Case>, but not what it points to' -ForEach @(
        @{ Case = 'given directly'; Target = 'link' }
        @{ Case = 'given with a trailing separator'; Target = 'link\' }
        @{ Case = 'inside a deleted folder'; Target = 'parent' }
    ) {
        New-Item -ItemType Directory -Path 'real', 'parent' | Out-Null
        New-Item -ItemType File -Path 'real/data.txt' | Out-Null
        $link = if ($Target -eq 'parent') { 'parent/link' } else { 'link' }
        New-Item -ItemType Junction -Path $link -Target (Join-Path $script:work 'real') | Out-Null
        rmrf $Target
        $link | Should -Not -Exist
        'real/data.txt' | Should -Exist
    }

    # Remove-Item is mocked, so a broken guard can't delete anything real.
    It 'refuses <Case>' -ForEach @(
        @{ Case = 'the current folder'; Get = { '.' } }
        @{ Case = 'the parent folder'; Get = { '..' } }
        @{ Case = 'the home folder'; Get = { $HOME } }
        @{ Case = 'a parent of the home folder'; Get = { Split-Path $HOME } }
        @{ Case = 'a drive root'; Get = { [IO.Path]::GetPathRoot($HOME) } }
    ) {
        Mock Remove-Item { }
        rmrf (& $Get) -ErrorAction SilentlyContinue -ErrorVariable problem
        "$problem" | Should -Match 'Refusing to delete'
        Should -Invoke Remove-Item -Times 0 -Exactly
    }

    It 'refuses a path outside the file system' {
        Mock Remove-Item { }
        rmrf 'Env:\PATH' -ErrorAction SilentlyContinue -ErrorVariable problem
        "$problem" | Should -Match 'Not a file system path'
        Should -Invoke Remove-Item -Times 0 -Exactly
    }
}

# Send-DFItemToRecycleBin is mocked, so no test puts anything in the real Recycle Bin.
Describe 'Move-DFItemToRecycleBin' {
    BeforeEach {
        $script:work = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:work | Out-Null
        Push-Location $script:work
        New-Item -ItemType File -Path 'a.bak', 'b.bak', 'keep.txt' | Out-Null
        Mock Send-DFItemToRecycleBin { 'Recycled' }
    }
    AfterEach { Pop-Location }

    It 'recycles every match, without errors' {
        trash *.bak -ErrorVariable problem
        $problem | Should -BeNullOrEmpty
        Should -Invoke Send-DFItemToRecycleBin -Times 2 -Exactly
        foreach ($name in 'a.bak', 'b.bak') {
            $expected = Join-Path $script:work $name
            Should -Invoke Send-DFItemToRecycleBin -Times 1 -Exactly -ParameterFilter { $Path -eq $expected }
        }
    }

    It 'reports a missing path and still recycles the rest' {
        trash missing keep.txt -ErrorAction SilentlyContinue -ErrorVariable problem
        "$problem" | Should -Match "matches 'missing'"
        Should -Invoke Send-DFItemToRecycleBin -Times 1 -Exactly
    }

    It 'moves nothing with -WhatIf' {
        trash keep.txt -WhatIf
        Should -Invoke Send-DFItemToRecycleBin -Times 0 -Exactly
    }

    It 'refuses the current folder' {
        trash . -ErrorAction SilentlyContinue -ErrorVariable problem
        "$problem" | Should -Match 'Refusing to delete'
        Should -Invoke Send-DFItemToRecycleBin -Times 0 -Exactly
    }

    It 'reports <Result> and never deletes the item itself' -ForEach @(
        @{ Result = 'NoRecycleBin'; Message = "can't recycle" }
        @{ Result = 'Failed 0x80270027'; Message = '0x80270027' }
    ) {
        Mock Send-DFItemToRecycleBin { $Result }
        Mock Remove-Item { }
        trash keep.txt -ErrorAction SilentlyContinue -ErrorVariable problem
        "$problem" | Should -Match $Message
        'keep.txt' | Should -Exist
        Should -Invoke Remove-Item -Times 0 -Exactly
    }
}

Describe 'Send-DFItemToRecycleBin' {
    It 'leaves a file that is in use where it is' -Skip:(-not $IsWindows) {
        # The real shell call; the lock keeps the file out of the real Recycle Bin.
        $path = Join-Path $TestDrive 'locked.txt'
        $stream = [IO.File]::Open($path, 'Create', 'ReadWrite', 'None')
        try {
            Send-DFItemToRecycleBin $path | Should -Match '^(Failed 0x|NoRecycleBin)'
            $path | Should -Exist
        } finally { $stream.Dispose() }
    }
}
