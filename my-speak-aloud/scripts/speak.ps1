# speak.ps1 - Read Claude's last reply aloud, on demand (Claude Code UserPromptSubmit hook, Windows).
#
# Type one of these as the WHOLE message. It is blocked: it never reaches Claude and costs no tokens.
#   speak                  read the last reply aloud, to the end
#   speak pause            pause
#   speak resume           continue from where it paused
#   speak restart          read the last reply again from the beginning (also: speak again)
#   speak back [N]         go back N characters (default 100) from where it is or stopped, and read on.
#                          N = -1, or N bigger than what has been read so far, starts from the beginning.
#   speak from <text>      read from the 1st place <text> appears in the last reply
#   speak from N <text>    read from the Nth place <text> appears
#   speak stop             stop
#
# The same commands with "file" read a markdown file instead of the last reply:
#   speak file <name|path> read that file from the beginning (a name without extension gets .md;
#                          it is looked for in the session folder, then its subfolders)
#   speak file             read the last named file again from the beginning (also: restart / again)
#   speak file back [N]    go back N characters in the file
#   speak file from [N] <text>  read the file from the Nth place <text> appears
#   speak file pause|resume|stop   same as without "file" (there is only one voice)
# Without "file", a command always uses the most recent reply. Every command that starts reading
# stops whatever is already being spoken first. If a command fails, the current speech keeps going.
#
# Script modes:
#   (default)   hook mode: reads the hook JSON (prompt, transcript_path, cwd) on stdin
#   -Speaker    internal: the hidden background process that does the speaking
#   -Stop       stop any speech
#   -DryRun     hook mode, but print what would be read instead of speaking
param(
    [switch]$Speaker, [int]$Start = 0, [int]$End = -1,
    [switch]$Stop, [switch]$DryRun,
    [int]$DefaultBack = 100
)

$ErrorActionPreference = 'SilentlyContinue'
$PidFile  = Join-Path $env:TEMP 'claude-speak.pid'   # background speaker process id
$CtlFile  = Join-Path $env:TEMP 'claude-speak.ctl'   # "pause" / "resume" request for the speaker
$TextFile = Join-Path $env:TEMP 'claude-speak.txt'   # full cleaned text of the reply being read
$PosFile  = Join-Path $env:TEMP 'claude-speak.pos'   # character position reached in $TextFile
$SrcFile  = Join-Path $env:TEMP 'claude-speak.src'   # what $TextFile holds: "reply" or a file's full path
$LastFile = Join-Path $env:TEMP 'claude-speak.file'  # full path of the last file named with "speak file"
$MaxFileBytes = 512KB
$Utf8     = New-Object Text.UTF8Encoding $false

function Get-Speaker {
    if (-not (Test-Path $PidFile)) { return $null }
    if ((Get-Content $PidFile -Raw) -match '^\s*(\d+)\s*$') {
        $p = Get-Process -Id ([int]$Matches[1]) -ErrorAction SilentlyContinue
        if ($p -and $p.ProcessName -eq 'powershell') { return $p }
    }
    return $null
}

function Stop-PreviousSpeech {
    Remove-Item $CtlFile -Force
    $p = Get-Speaker
    if ($p) { Stop-Process -Id $p.Id -Force; $p.WaitForExit(2000) | Out-Null }
    Remove-Item $PidFile -Force
}

function Block([string]$reason) {
    # Tell Claude Code to swallow the prompt (no model call) and show $reason.
    if ($DryRun) { Write-Output "BLOCK: $reason" }
    else { Write-Output (@{ decision = 'block'; reason = $reason } | ConvertTo-Json -Compress) }
    exit 0
}

# =============================== Background speaker ===============================
if ($Speaker) {
    $full = [IO.File]::ReadAllText($TextFile, $Utf8)
    if ($End -lt 0 -or $End -gt $full.Length) { $End = $full.Length }
    if ($Start -lt 0) { $Start = 0 }
    if ($Start -ge $End) { exit 0 }

    Add-Type -AssemblyName System.Speech
    $speechDll = [System.Speech.Synthesis.SpeechSynthesizer].Assembly.Location
    # Records the character position after every word, so "speak back" knows where we are.
    Add-Type -ReferencedAssemblies $speechDll -TypeDefinition @'
using System; using System.IO; using System.Speech.Synthesis;
public static class ClaudeSpeakProgress {
    public static void Track(SpeechSynthesizer s, string posFile, int offset) {
        s.SpeakProgress += (o, e) => {
            try { File.WriteAllText(posFile, (offset + e.CharacterPosition).ToString()); } catch { }
        };
    }
}
'@
    $synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
    [IO.File]::WriteAllText($PosFile, "$Start")
    [ClaudeSpeakProgress]::Track($synth, $PosFile, $Start)
    $job = $synth.SpeakAsync($full.Substring($Start, $End - $Start))

    # Poll the control file so "speak pause" / "speak resume" can reach this process.
    while (-not $job.IsCompleted) {
        $want = if (Test-Path $CtlFile) { (Get-Content $CtlFile -Raw).Trim() } else { '' }
        if ($want -eq 'pause'  -and $synth.State -eq 'Speaking') { $synth.Pause() }
        if ($want -eq 'resume' -and $synth.State -eq 'Paused')   { $synth.Resume() }
        Start-Sleep -Milliseconds 150
    }
    $synth.Dispose()

    if ((Get-Content $PidFile -Raw) -match "^\s*$PID\s*$") {
        [IO.File]::WriteAllText($PosFile, "$End")
        Remove-Item $PidFile, $CtlFile -Force
    }
    exit 0
}

if ($Stop) { Stop-PreviousSpeech; exit 0 }

# =============================== Helpers ===============================
function Get-LastReply([string]$transcript) {
    # Full cleaned text of the last assistant message that has text, or $null.
    if (-not $transcript -or -not (Test-Path -LiteralPath $transcript)) { return $null }
    $lines = @(Get-Content -LiteralPath $transcript -Encoding UTF8)
    $text = $null
    for ($i = $lines.Count - 1; $i -ge 0 -and -not $text; $i--) {
        if ($lines[$i] -notmatch '"assistant"') { continue }
        $entry = $lines[$i] | ConvertFrom-Json
        if (-not $entry -or $entry.type -ne 'assistant') { continue }
        $content = $entry.message.content
        if ($content -is [string]) { $text = $content; continue }
        $parts = @($content | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text })
        if ($parts.Count -gt 0) { $text = $parts -join "`n" }
    }
    if (-not $text) { return $null }
    return (Clean-Markdown $text)
}

function Clean-Markdown([string]$t) {
    # Markdown -> plain text to read aloud. Used for both replies and files. Returns $null if nothing is left.
    if (-not $t) { return $null }
    $t = [regex]::Replace($t, '(?s)```.*?```', ' ')               # fenced code blocks
    $t = [regex]::Replace($t, '(?s)```.*$', ' ')                  # unterminated fence
    $t = [regex]::Replace($t, '!?\[([^\]]*)\]\([^)]*\)', '$1')    # [text](url) -> text
    $t = [regex]::Replace($t, '(https?|ftp)://\S+|www\.\S+', ' ') # bare URLs
    $t = [regex]::Replace($t, '(?m)^[\s|:\-]+$', ' ')            # table divider rows |---|---|
    $t = $t -replace '`', ''                                      # inline backticks (keep the word)
    $t = $t -replace '[#*_]', ''                                  # markdown symbols
    $t = [regex]::Replace($t, '(?m)^\s*(>|-|\+|\|)\s*', '')       # quote/list/table line starts
    $t = $t -replace '\|', ' '                                    # table pipes
    $t = [regex]::Replace($t, '\s+', ' ').Trim()
    if (-not $t) { return $null }
    return $t
}

function Get-FileText([string]$path) {
    # Cleaned text of a markdown file, or $null. Also drops YAML front matter and HTML comments.
    $raw = [IO.File]::ReadAllText($path, $Utf8)
    if (-not $raw) { return $null }
    $raw = [regex]::Replace($raw, '^﻿?\s*---\r?\n.*?\r?\n---[ \t]*(\r?\n|$)', '', 'Singleline')  # front matter
    $raw = [regex]::Replace($raw, '(?s)<!--.*?-->', ' ')                                              # HTML comments
    return (Clean-Markdown $raw)
}

function Resolve-SpeakFile([string]$arg, [string]$base) {
    # Turns what D typed after "speak file" into one full path.
    # Returns @{ Path = ... } or @{ Error = ... }.
    $name = $arg.Trim().Trim('"', "'").Trim()
    if (-not $name) { return @{ Error = 'Give a file name: speak file <name or path>' } }
    if (-not $base -or -not (Test-Path -LiteralPath $base -PathType Container)) { $base = (Get-Location).Path }

    $names = @($name)
    if (-not [IO.Path]::GetExtension($name)) { $names = @("$name.md", $name) }

    # 1. A full path, or a path relative to the session folder.
    foreach ($n in $names) {
        $p = if ([IO.Path]::IsPathRooted($n)) { $n } else { Join-Path $base $n }
        if (Test-Path -LiteralPath $p -PathType Leaf) { return @{ Path = (Resolve-Path -LiteralPath $p).ProviderPath } }
    }

    # 2. A bare name: search the subfolders (skips hidden folders and node_modules; 8 levels deep at most).
    if ($name -match '[\\/]') { return @{ Error = "File not found: $name" } }
    $hits = New-Object 'Collections.Generic.List[string]'
    $queue = New-Object 'Collections.Generic.Queue[object]'
    $queue.Enqueue(@($base, 0))
    while ($queue.Count -gt 0 -and $hits.Count -lt 20) {
        $item = $queue.Dequeue(); $dir = $item[0]; $depth = $item[1]
        foreach ($n in $names) {
            $p = Join-Path $dir $n
            if ($depth -gt 0 -and (Test-Path -LiteralPath $p -PathType Leaf)) { $hits.Add($p); break }
        }
        if ($depth -ge 8) { continue }
        foreach ($d in @(Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue)) {
            if ($d.Name.StartsWith('.') -or $d.Name -eq 'node_modules') { continue }
            $queue.Enqueue(@($d.FullName, ($depth + 1)))
        }
    }
    if ($hits.Count -eq 1) { return @{ Path = $hits[0] } }
    if ($hits.Count -gt 1) {
        $list = ($hits | Select-Object -First 5 | ForEach-Object { $_.Substring($base.Length).TrimStart('\', '/') }) -join ', '
        return @{ Error = "Several files are called $name ($list). Type the path, for example: speak file $($hits[0].Substring($base.Length).TrimStart('\', '/'))" }
    }
    return @{ Error = "File not found: $name (looked in $base and its subfolders)" }
}

function Load-File([string]$path) {
    # Cleaned text of $path, or Block with the reason. Remembers $path as the last named file.
    $info = Get-Item -LiteralPath $path
    if ($info.Length -gt $MaxFileBytes) { Block "$($info.Name) is too big to read aloud ($([int]($info.Length / 1KB)) KB; limit $([int]($MaxFileBytes / 1KB)) KB)." }
    $text = Get-FileText $path
    if (-not $text) { Block "$($info.Name) has nothing to read (it is empty or only code)." }
    [IO.File]::WriteAllText($LastFile, $path, $Utf8)
    return $text
}

function Get-LoadedSource {
    # What the saved text ($TextFile) came from: "reply", a file's full path, or $null.
    if (-not (Test-Path $SrcFile) -or -not (Test-Path $TextFile) -or -not (Test-Path $PosFile)) { return $null }
    return ([IO.File]::ReadAllText($SrcFile, $Utf8)).Trim()
}

function Start-Speaker([string]$full, [int]$from, [string]$message, [string]$src = 'reply') {
    # Stops any speech that is playing, then reads $full from $from to the end in a hidden process.
    # $src ("reply" or a file's full path) is saved so "back" knows what is loaded.
    if ($from -lt 0) { $from = 0 }
    if ($from -gt $full.Length) { $from = $full.Length }
    while ($from -gt 0 -and $full[$from - 1] -ne ' ') { $from-- }          # snap to start of word
    $to = $full.Length                                                       # read to the end of the text
    if ($from -ge $to) { Block 'Nothing left to read.' }
    if ($DryRun) { Write-Output "READ [$from..$to] $($full.Substring($from, $to - $from))"; exit 0 }

    Stop-PreviousSpeech
    [IO.File]::WriteAllText($TextFile, $full, $Utf8)
    [IO.File]::WriteAllText($PosFile, "$from")
    [IO.File]::WriteAllText($SrcFile, $src, $Utf8)
    $proc = Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -PassThru -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"",
        '-Speaker', '-Start', "$from", '-End', "$to"
    )
    if ($proc) { Set-Content -Path $PidFile -Value $proc.Id -Encoding ASCII }
    Block $message
}

function Get-Normalized([string]$s) {
    # Lowercase letters/digits, every other run of characters becomes one space.
    # Map[i] = index in $s of normalized character i.
    $sb = New-Object Text.StringBuilder
    $map = New-Object 'Collections.Generic.List[int]'
    for ($i = 0; $i -lt $s.Length; $i++) {
        $c = $s[$i]
        if ([char]::IsLetterOrDigit($c)) { [void]$sb.Append([char]::ToLowerInvariant($c)); $map.Add($i) }
        elseif ($sb.Length -gt 0 -and $sb[$sb.Length - 1] -ne ' ') { [void]$sb.Append(' '); $map.Add($i) }
    }
    return @{ Text = $sb.ToString(); Map = $map }
}

function Find-All([string]$hay, [string]$needle) {
    # Start positions of $needle in $hay that begin at a word start.
    $hits = @()
    if (-not $needle) { return $hits }
    $i = $hay.IndexOf($needle, [StringComparison]::Ordinal)
    while ($i -ge 0) {
        if ($i -eq 0 -or $hay[$i - 1] -eq ' ') { $hits += $i }
        $i = $hay.IndexOf($needle, $i + 1, [StringComparison]::Ordinal)
    }
    return $hits
}

function Find-Position([string]$full, [string]$query) {
    # Where "speak from [N] <text>" should start reading in $full.
    # Returns @{ Pos = <index in $full>; Note = <text for the message> } or @{ Error = <message> }.
    $norm = Get-Normalized $full

    # "from 2 <text>" = 2nd occurrence. If <text> itself starts with a number, the whole query is tried too.
    $tries = @()
    if ($query -match '^(\d{1,4}) (.+)$') { $tries += ,@([int]$Matches[1], $Matches[2]) }
    $tries += ,@(1, $query)

    $countMsg = ''

    # Pass 1: exact match (ignoring case, punctuation and spacing).
    foreach ($t in $tries) {
        $nth = [Math]::Max(1, $t[0])
        $needle = (Get-Normalized $t[1]).Text.Trim()
        $hits = @(Find-All $norm.Text $needle)
        if ($hits.Count -ge $nth) { return @{ Pos = $norm.Map[$hits[$nth - 1]]; Note = '' } }
        if ($hits.Count -gt 0 -and -not $countMsg) { $countMsg = "That text appears only $($hits.Count) time(s)." }
    }
    if ($countMsg) { return @{ Error = $countMsg } }

    # Pass 2: near match, word by word (for typos and dictation): "1" = "one", and a word matches
    # when one is the start of the other (product / production). Needs 60% of the words to match.
    $numWords = @{ zero='0'; one='1'; two='2'; three='3'; four='4'; five='5'; six='6'; seven='7'; eight='8'; nine='9'; ten='10' }
    function Get-Canon([string]$w) { if ($numWords.ContainsKey($w)) { $numWords[$w] } else { $w } }
    # Words of the text, with where each starts in the normalized text.
    $tw = @(); $ts = @(); $pos = 0
    foreach ($w in $norm.Text.Split(' ')) { if ($w) { $tw += (Get-Canon $w); $ts += $pos }; $pos += $w.Length + 1 }
    foreach ($t in $tries) {
        $nth = [Math]::Max(1, $t[0])
        $qw = @((Get-Normalized $t[1]).Text.Trim().Split(' ') | Where-Object { $_ } | ForEach-Object { Get-Canon $_ })
        if ($qw.Count -lt 2) { continue }
        $need = [Math]::Max(2, [Math]::Ceiling(0.6 * $qw.Count))
        $cands = @(); $last = -999
        for ($s = 0; $s -le $tw.Count - 1; $s++) {
            $score = 0
            for ($j = 0; $j -lt $qw.Count -and ($s + $j) -lt $tw.Count; $j++) {
                $a = $qw[$j]; $b = $tw[$s + $j]
                if ($a -eq $b -or ([Math]::Min($a.Length, $b.Length) -ge 4 -and ($a.StartsWith($b) -or $b.StartsWith($a)))) { $score++ }
            }
            if ($score -ge $need -and $s -ge $last + $qw.Count) { $cands += ,@($s, $score); $last = $s }
        }
        if ($cands.Count -ge $nth) {
            $c = $cands[$nth - 1]
            return @{ Pos = $norm.Map[$ts[$c[0]]]; Note = " (closest match: $($c[1]) of $($qw.Count) words)" }
        }
    }
    return @{ Error = 'Could not find that text. Code blocks and links are not read, so they cannot be found.' }
}

# =============================== Hook mode ===============================
$raw = [Console]::In.ReadToEnd()
if (-not $raw) { exit 0 }
$hook = $raw | ConvertFrom-Json
$p = [regex]::Replace(("" + $hook.prompt), '\s+', ' ').Trim()

if ($p -notmatch '^(?i)speak( |$)') { exit 0 }   # not ours: let the prompt through untouched

# "speak file ..." works on a file; plain "speak ..." always works on the most recent reply.
$rest = $p.Substring(5).Trim()
$useFile = $false
if ($rest -match '^(?i)file( |$)') { $useFile = $true; $rest = $rest.Substring(4).Trim() }
$cmd = $rest.ToLower()

function Get-LastFilePath {
    # Full path of the last file named with "speak file <name>", or Block.
    $last = if (Test-Path $LastFile) { ([IO.File]::ReadAllText($LastFile, $Utf8)).Trim() } else { '' }
    if (-not $last) { Block 'No file named yet. Type: speak file <name or path>' }
    if (-not (Test-Path -LiteralPath $last -PathType Leaf)) { Block "The last file is no longer there: $last" }
    return $last
}

function Get-Source([string]$fileArg) {
    # The text a command works on: the named file, the last named file, or the most recent reply.
    # Returns @{ Text; Src ("reply" or a full path); Name (for messages) }. Blocks if there is nothing.
    if ($useFile) {
        if ($fileArg) {
            $r = Resolve-SpeakFile $fileArg $hook.cwd
            if ($r.Error) { Block $r.Error }
            $path = $r.Path
        } else { $path = Get-LastFilePath }
        return @{ Text = (Load-File $path); Src = $path; Name = [IO.Path]::GetFileName($path) }
    }
    $text = Get-LastReply $hook.transcript_path
    if (-not $text) { Block 'Nothing to read: no reply with text yet.' }
    return @{ Text = $text; Src = 'reply'; Name = 'the last reply' }
}

# --- Control whatever is playing (same with or without "file": there is only one voice) ---
if ($cmd -eq 'stop') { Stop-PreviousSpeech; Block 'Stopped speaking.' }

if ($cmd -eq 'pause' -or $cmd -eq 'resume') {
    if (-not (Get-Speaker)) { Block 'Nothing is playing. Type "speak" (last reply) or "speak file <name>".' }
    Set-Content -Path $CtlFile -Value $cmd -Encoding ASCII
    if ($cmd -eq 'pause') { Block 'Paused. Type "speak resume" to continue.' } else { Block 'Resumed.' }
}

# --- Read from the beginning ---
if ($cmd -eq '' -or $cmd -eq 'restart' -or $cmd -eq 'again') {
    $s = Get-Source ''
    Start-Speaker $s.Text 0 "Reading $($s.Name) aloud. Type `"speak stop`" to stop." $s.Src
}

# --- Go back N characters ---
if ($cmd -match '^back(?: (-?\d{1,9}))?$') {
    $n = if ($Matches[1]) { [int]$Matches[1] } else { $DefaultBack }
    $want = if ($useFile) { Get-LastFilePath } else { 'reply' }
    $loaded = Get-LoadedSource
    if ($loaded -and $loaded -ieq $want) {
        # The text that was being read is still saved: go back from where it got to.
        $full = [IO.File]::ReadAllText($TextFile, $Utf8)
        $pos = 0; [void][int]::TryParse((Get-Content $PosFile -Raw).Trim(), [ref]$pos)
        if ($pos -gt $full.Length) { $pos = $full.Length }
        if ($n -lt 0 -or $n -ge $pos) { Start-Speaker $full 0 'Went back to the beginning.' $loaded }
        Start-Speaker $full ($pos - $n) "Went back $n characters." $loaded
    }
    # Something else was being read, so there is no place to go back from: start at the beginning.
    $s = Get-Source ''
    Start-Speaker $s.Text 0 "Reading $($s.Name) from the beginning (it was not being read, so there was no place to go back to)." $s.Src
}

# --- Read from the Nth place some text appears ---
if ($rest -match '^(?i)from (.+)$') {
    $query = $Matches[1].Trim()
    $s = Get-Source ''
    $r = Find-Position $s.Text $query
    if ($r.Error) { Block "$($r.Error) (searched $($s.Name))" }
    Start-Speaker $s.Text $r.Pos "Reading $($s.Name) from there$($r.Note)." $s.Src
}

# --- "speak file <name or path>": read that file from the beginning ---
if ($useFile) {
    $s = Get-Source $rest
    Start-Speaker $s.Text 0 "Reading $($s.Name) aloud. Type `"speak stop`" to stop." $s.Src
}

# "speak <something else>": not a command, let it through to Claude.
exit 0
