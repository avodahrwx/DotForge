BeforeAll {
    . "$PSScriptRoot/TestSupport.ps1"
    foreach ($f in Get-DFTestModuleFile) { . $f }
}

# The banner's background jobs run while tools load; collecting them never
# waits on one that isn't done.
Describe 'Banner background work' {
    It 'runs jobs in parallel and returns each finished result by name' {
        # Each job waits for the other to start: only jobs that overlap both finish. No time limit to miss on a slow PC.
        $startedA = [Threading.ManualResetEventSlim]::new(); $startedB = [Threading.ManualResetEventSlim]::new()
        $handle = Start-DFBannerWork -Work @(
            @{ Name = 'a'; ScriptBlock = { param($x, $mine, $other) $mine.Set(); if ($other.Wait(10000)) { "a$x" } else { 'alone' } }; ArgumentList = @(1, $startedA, $startedB) }
            @{ Name = 'b'; ScriptBlock = { param($mine, $other) $mine.Set(); if ($other.Wait(10000)) { 'b' } else { 'alone' } }; ArgumentList = @($startedB, $startedA) })
        $results = Receive-DFBannerWork -Handle $handle -WaitMs 25000
        $results['a'] | Should -Be 'a1'
        $results['b'] | Should -Be 'b'
    }
    It 'leaves out a job that is not done within the wait, without waiting for it' {
        $handle = Start-DFBannerWork -Work @(@{ Name = 'slow'; ScriptBlock = { Start-Sleep -Seconds 5; 'x' }; ArgumentList = @() })
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $results = Receive-DFBannerWork -Handle $handle -WaitMs 100
        $sw.ElapsedMilliseconds | Should -BeLessThan 1000
        $results.ContainsKey('slow') | Should -BeFalse
    }
    It 'leaves out a job that throws' {
        $handle = Start-DFBannerWork -Work @(@{ Name = 'bad'; ScriptBlock = { throw 'boom' }; ArgumentList = @() })
        (Receive-DFBannerWork -Handle $handle -WaitMs 3000).ContainsKey('bad') | Should -BeFalse
    }
    It 'handles no work at all' {
        (Receive-DFBannerWork -Handle (Start-DFBannerWork -Work @()) -WaitMs 100).Count | Should -Be 0
    }
}

Describe 'Partial results' {
    It 'returns what a job marked Partial emitted before the wait ran out' {
        $handle = Start-DFBannerWork -Work @(@{ Name = 'p'; Partial = $true; ArgumentList = @(); ScriptBlock = { 'first'; Start-Sleep -Seconds 5; 'second' } })
        Start-Sleep -Milliseconds 300
        $results = Receive-DFBannerWork -Handle $handle -WaitMs 100
        $results['p'] | Should -Be @('first')
    }
    It 'returns nothing for an unfinished job not marked Partial' {
        $handle = Start-DFBannerWork -Work @(@{ Name = 'w'; ArgumentList = @(); ScriptBlock = { 'first'; Start-Sleep -Seconds 5 } })
        Start-Sleep -Milliseconds 300
        (Receive-DFBannerWork -Handle $handle -WaitMs 100).ContainsKey('w') | Should -BeFalse
    }
}
