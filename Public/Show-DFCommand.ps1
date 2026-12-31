#Requires -Version 7.2

function Show-DFCommand {
    <#
    .SYNOPSIS
        Says what runs when you type a command name, with the flags of zsh's whence.
    .DESCRIPTION
        Looks where the shell looks: names that a coreutils takes in the line you type, aliases, functions, PowerShell's commands,
        and programs on PATH. Without a flag it prints the program's path, or what the alias stands for. Without a name it lists the
        names that more than one tool wants, and who has them (Get-DFCommandChoice).

        Flags can be combined, as in zsh: whence -ca cat.

          -v  a sentence for each name, with the reason, and who else has the name
          -c  which's form: cat: aliased to bat. Prints the text of a function
          -a  everything that has the name, in order, not only the first
          -p  only programs on PATH
          -w  one word for each: alias, function, builtin (a PowerShell command), command (a program) or none
          -f  the text of a function, instead of its name
          -m  the names are patterns: whence -m 'mux*'
          -s  where a link leads: path -> target

        A name that doesn't exist prints nothing, except with -v, -c and -w. The words "not found" go to the screen only, never into a
        variable or pipeline.
    .EXAMPLE
        whence cat

        Prints bat when cat runs bat.
    .EXAMPLE
        whence -v cat

        Prints a sentence: what cat is, why, and which other tools have a cat.
    .EXAMPLE
        whence -ca cat

        Lists every cat, in the order the shell looks.
    .OUTPUTS
        System.String. Without a name, DotForge.CommandChoice.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/coreutils-conflicts.md
    #>
    # No param block: PowerShell would refuse zsh's combined flags (-ca).
    $flags = [System.Collections.Generic.HashSet[char]]::new()
    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($word in @($args) + @($input)) {
        if ("$word" -cnotmatch '^-(\w+):?$') { foreach ($name in $word) { $names.Add("$name") }; continue }
        $letters = $Matches[1]
        if ($letters -eq 'All') { $letters = 'a' }   # which's old switch
        foreach ($letter in $letters.ToCharArray()) {
            if ('vcapwfms'.IndexOf($letter) -lt 0) { Write-Error "whence doesn't know -$letter. It knows -v, -c, -a, -p, -w, -f, -m and -s."; return }
            $null = $flags.Add($letter)
        }
    }
    if (-not $names.Count) { Get-DFCommandChoice; return }
    if ($flags.Contains('m')) { $names = @(Find-DFCommandName -Pattern $names -ProgramOnly:$flags.Contains('p')) }
    foreach ($name in $names) {
        $found = @(Get-DFCommandMeaning -Name $name -ProgramOnly:$flags.Contains('p'))
        if (-not $found) {
            if ($flags.Contains('w')) { "${name}: none" }
            elseif ($flags.Contains('v') -or $flags.Contains('c')) { Write-Host "$name not found" }
            continue
        }
        if (-not $flags.Contains('a')) { $found = @($found[0]) }
        foreach ($meaning in $found) { Format-DFCommandMeaning -Meaning $meaning -Flag ([string]::new(@($flags))) }
        if ($flags.Contains('v') -and -not $flags.Contains('a') -and -not $flags.Contains('w')) {
            "  why: $(Get-DFCommandReason -Meaning $found[0])"
            $others = (Get-DFCommandChoice -Name $name).Others
            if ($others) { "  also: $others" }
        }
    }
}

function Get-DFWhich {
    <#
    .SYNOPSIS
        Says what runs when you type a command name: a program's path, or what the alias stands for.
    .DESCRIPTION
        The same as whence -c, as in zsh, and takes the same flags (see Show-DFCommand). For a program it prints only the path, so
        & (which git) works. For an alias or a function it says what that runs. which -p looks only for programs on PATH, and which -a
        lists everything that has the name.
    .EXAMPLE
        which git

        Prints the path of git.
    .EXAMPLE
        which cat

        Prints cat: aliased to bat when cat runs bat.
    .EXAMPLE
        which -a python

        Lists every python, in the order the shell looks.
    .OUTPUTS
        System.String.
    .LINK
        https://github.com/avodahrwx/DotForge/blob/main/docs/guide/pickers-and-helpers.md
    #>
    $names = @($input)
    if (-not $args.Count -and -not $names) { Write-Error 'which needs a command name.'; return }
    Show-DFCommand -c @args @names
}
