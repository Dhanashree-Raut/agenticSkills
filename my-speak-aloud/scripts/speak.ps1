# speak.ps1 - Read Claude's last reply aloud, on demand (Claude Code UserPromptSubmit hook, Windows).
#
# Type one of these as the WHOLE message. It is blocked: it never reaches Claude and costs no tokens.
#   speak                  read the last reply aloud (about 500 characters at a time)
#   speak pause            pause
#   speak resume           continue from where it paused
#   speak restart          read the last reply again from the beginning (also: speak again)
#   speak back [N]         go back N characters (default 100) from where it is or stopped, and read on.
#                          N = -1, or N bigger than what has been read so far, starts from the beginning.
#   speak from <text>      read from the 1st place <text> appears in the last reply
#   speak from N <text>    read from the Nth place <text> appears
#   speak stop             stop
#
# Script modes:
#   (default)   hook mode: reads the hook JSON (prompt, transcript_path) on stdin
#   -Speaker    internal: the hidden background process that does the speaking
#   -Stop       stop any speech
#   -DryRun     hook mode, but print what would be read instead of speaking
param(
    [switch]$Speaker, [int]$Start = 0, [int]$End = -1,
    [switch]$Stop, [switch]$DryRun,
    [int]$MaxChars = 500, [int]$DefaultBack = 100
)

$ErrorActionPreference = 'SilentlyContinue'
$PidFile  = Join-Path $env:TEMP 'claude-speak.pid'   # background speaker process id
$CtlFile  = Join-Path $env:TEMP 'claude-speak.ctl'   # "pause" / "resume" request for the speaker
$TextFile = Join-Path $env:TEMP 'claude-speak.txt'   # full cleaned text of the reply being read
$PosFile  = Join-Path $env:TEMP 'claude-speak.pos'   # character position reached in $TextFile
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

    $t = $text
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

function Start-Speaker([string]$full, [int]$from, [string]$message) {
    if ($from -lt 0) { $from = 0 }
    if ($from -gt $full.Length) { $from = $full.Length }
    while ($from -gt 0 -and $full[$from - 1] -ne ' ') { $from-- }          # snap to start of word
    $to = [Math]::Min($full.Length, $from + $MaxChars)
    if ($to -lt $full.Length) {                                              # end on a word boundary
        $sp = $full.LastIndexOf(' ', $to)
        if ($sp -gt $from + $MaxChars * 0.6) { $to = $sp }
    }
    if ($from -ge $to) { Block 'Nothing left to read.' }
    if ($DryRun) { Write-Output "READ [$from..$to] $($full.Substring($from, $to - $from))"; exit 0 }

    [IO.File]::WriteAllText($TextFile, $full, $Utf8)
    [IO.File]::WriteAllText($PosFile, "$from")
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

# =============================== Hook mode ===============================
$raw = [Console]::In.ReadToEnd()
if (-not $raw) { exit 0 }
$hook = $raw | ConvertFrom-Json
$p = [regex]::Replace(("" + $hook.prompt), '\s+', ' ').Trim()
$lp = $p.ToLower()

if ($lp -notmatch '^speak( |$)') { exit 0 }   # not ours: let the prompt through untouched

if ($lp -eq 'speak stop') { Stop-PreviousSpeech; Block 'Stopped speaking.' }

if ($lp -eq 'speak pause' -or $lp -eq 'speak resume') {
    if (-not (Get-Speaker)) { Block 'Nothing is playing. Type "speak" to read the last reply.' }
    $verb = $lp.Split(' ')[1]
    Set-Content -Path $CtlFile -Value $verb -Encoding ASCII
    if ($verb -eq 'pause') { Block 'Paused. Type "speak resume" to continue.' } else { Block 'Resumed.' }
}

if ($lp -eq 'speak' -or $lp -eq 'speak restart' -or $lp -eq 'speak again') {
    Stop-PreviousSpeech
    $full = Get-LastReply $hook.transcript_path
    if (-not $full) { Block 'Nothing to read: no reply with text yet.' }
    Start-Speaker $full 0 'Reading last reply aloud. Type "speak stop" to stop.'
}

if ($lp -match '^speak back(?: (-?\d{1,9}))?$') {
    $n = if ($Matches[1]) { [int]$Matches[1] } else { $DefaultBack }
    if (-not (Test-Path $TextFile) -or -not (Test-Path $PosFile)) { Block 'Nothing has been read yet. Type "speak" first.' }
    Stop-PreviousSpeech
    $full = [IO.File]::ReadAllText($TextFile, $Utf8)
    $pos = 0; [void][int]::TryParse((Get-Content $PosFile -Raw).Trim(), [ref]$pos)
    if ($pos -gt $full.Length) { $pos = $full.Length }
    if ($n -lt 0 -or $n -ge $pos) { Start-Speaker $full 0 'Went back to the beginning.' }
    Start-Speaker $full ($pos - $n) "Went back $n characters."
}

if ($p -match '^(?i)speak from (.+)$') {
    $query = $Matches[1].Trim()
    Stop-PreviousSpeech
    $full = Get-LastReply $hook.transcript_path
    if (-not $full) { Block 'Nothing to read: no reply with text yet.' }
    $norm = Get-Normalized $full

    # "speak from 2 <text>" = 2nd occurrence. If <text> itself starts with a number, the whole query is tried too.
    $tries = @()
    if ($query -match '^(\d{1,4}) (.+)$') { $tries += ,@([int]$Matches[1], $Matches[2]) }
    $tries += ,@(1, $query)

    $found = $null; $note = ''; $countMsg = ''

    # Pass 1: exact match (ignoring case, punctuation and spacing).
    foreach ($t in $tries) {
        $nth = [Math]::Max(1, $t[0])
        $needle = (Get-Normalized $t[1]).Text.Trim()
        $hits = @(Find-All $norm.Text $needle)
        if ($hits.Count -ge $nth) { $found = $norm.Map[$hits[$nth - 1]]; break }
        if ($hits.Count -gt 0 -and -not $countMsg) { $countMsg = "That text appears only $($hits.Count) time(s) in the last reply." }
    }

    # Pass 2: near match, word by word (for typos and dictation): "1" = "one", and a word matches
    # when one is the start of the other (product / production). Needs 60% of the words to match.
    if ($null -eq $found -and -not $countMsg) {
        $numWords = @{ zero='0'; one='1'; two='2'; three='3'; four='4'; five='5'; six='6'; seven='7'; eight='8'; nine='9'; ten='10' }
        function Get-Canon([string]$w) { if ($numWords.ContainsKey($w)) { $numWords[$w] } else { $w } }
        # Words of the reply, with where each starts in the normalized text.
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
                $found = $norm.Map[$ts[$c[0]]]
                $note = " (closest match: $($c[1]) of $($qw.Count) words)"
                break
            }
        }
    }
    if ($null -eq $found) {
        if ($countMsg) { Block $countMsg }
        Block "Could not find that text in the last reply. Code blocks and links are not read, so they cannot be found."
    }
    Start-Speaker $full $found "Reading from there$note."
}

# "speak <something else>": not a command, let it through to Claude.
exit 0
