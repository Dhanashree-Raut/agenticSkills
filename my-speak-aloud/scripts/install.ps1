# install.ps1 - Install or uninstall the "speak" read-aloud commands for Claude Code (Windows).
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1              # install / update
#   powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1 -Uninstall   # remove
#   ... -Check                                                                    # report only, change nothing
#
# What it does:
#   - copies speak.ps1 and speak-hook.sh (next to this file) into ~/.claude/
#   - adds ONE UserPromptSubmit hook to ~/.claude/settings.json:  bash "$HOME/.claude/speak-hook.sh"
#     (merges with existing settings; never removes other hooks; backs the file up first)
#   - removes the older automatic "speak after every reply" Stop hook if an earlier version added it
param([switch]$Uninstall, [switch]$Check)
$ErrorActionPreference = 'Stop'

$here     = Split-Path -Parent $PSCommandPath
$claude   = Join-Path $env:USERPROFILE '.claude'
$settings = Join-Path $claude 'settings.json'
$hookCmd  = 'bash "$HOME/.claude/speak-hook.sh"'
$oldCmd   = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$HOME/.claude/speak.ps1"'
$utf8     = New-Object Text.UTF8Encoding $false

function Say([string]$m) { Write-Output $m }

# ---------- Prerequisite checks ----------
$voices = @()
try {
    Add-Type -AssemblyName System.Speech
    $s = New-Object System.Speech.Synthesis.SpeechSynthesizer
    $voices = @($s.GetInstalledVoices() | Where-Object { $_.Enabled } | ForEach-Object { $_.VoiceInfo.Name })
    $s.Dispose()
} catch { }
$bash = Get-Command bash -ErrorAction SilentlyContinue
Say ("Voices : " + $(if ($voices) { $voices -join ', ' } else { 'NONE (install a voice in Settings > Time & language > Speech)' }))
Say ("bash   : " + $(if ($bash) { $bash.Source } else { 'NOT FOUND (install Git for Windows; Claude Code uses Git Bash for hooks)' }))

# ---------- Settings helpers ----------
function Read-Settings {
    if (Test-Path $settings) {
        $raw = [IO.File]::ReadAllText($settings, $utf8)
        if ($raw.Trim()) { return ($raw | ConvertFrom-Json) }   # throws on invalid JSON: we never overwrite a file we cannot parse
    }
    return [pscustomobject]@{}
}

function Get-HookCommands($obj, [string]$event) {
    if (-not $obj.hooks -or -not $obj.hooks.$event) { return @() }
    return @($obj.hooks.$event | ForEach-Object { $_.hooks } | ForEach-Object { $_.command })
}

function Remove-HookCommand($obj, [string]$event, [string]$cmd) {
    # Removes only hooks whose command is exactly $cmd; keeps every other hook in the same entry.
    if (-not $obj.hooks -or -not $obj.hooks.PSObject.Properties[$event]) { return $false }
    $changed = $false; $out = @()
    foreach ($e in @($obj.hooks.$event)) {
        if ($null -eq $e) { continue }
        $all = @($e.hooks)
        $kept = @($all | Where-Object { $_.command -ne $cmd })
        if ($kept.Count -ne $all.Count) { $changed = $true }
        if ($kept.Count -eq 0) { continue }
        $e.hooks = $kept
        $out += $e
    }
    if ($out.Count -eq 0) { $obj.hooks.PSObject.Properties.Remove($event) } else { $obj.hooks.$event = $out }
    return $changed
}

function Save-Settings($obj) {
    if (Test-Path $settings) {
        $bak = "$settings.speak-backup-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
        Copy-Item $settings $bak
        Say "Backup : $bak"
    }
    $json = $obj | ConvertTo-Json -Depth 50
    $null = $json | ConvertFrom-Json        # sanity check before writing
    [IO.File]::WriteAllText($settings, $json + "`n", $utf8)
}

$cfg = Read-Settings
$installed = (Get-HookCommands $cfg 'UserPromptSubmit') -contains $hookCmd
$oldPresent = (Get-HookCommands $cfg 'Stop') -contains $oldCmd

if ($Check) {
    Say ("Hook   : " + $(if ($installed) { 'installed' } else { 'not installed' }))
    Say ("Scripts: speak.ps1=" + (Test-Path (Join-Path $claude 'speak.ps1')) + "  speak-hook.sh=" + (Test-Path (Join-Path $claude 'speak-hook.sh')))
    if ($oldPresent) { Say 'Note   : old automatic Stop hook is present (install will remove it)' }
    exit 0
}

if ($Uninstall) {
    $speak = Join-Path $claude 'speak.ps1'
    if (Test-Path $speak) { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $speak -Stop }
    foreach ($f in 'txt', 'pos', 'src', 'file', 'ctl', 'pid') {
        Remove-Item -LiteralPath (Join-Path $env:TEMP "claude-speak.$f") -Force -ErrorAction SilentlyContinue
    }
    $c1 = Remove-HookCommand $cfg 'UserPromptSubmit' $hookCmd
    $c2 = Remove-HookCommand $cfg 'Stop' $oldCmd
    if ($c1 -or $c2) { Save-Settings $cfg; Say 'Removed the speak hook from settings.json.' } else { Say 'No speak hook found in settings.json.' }
    foreach ($f in 'speak.ps1', 'speak-hook.sh') {
        $p = Join-Path $claude $f
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force; Say "Deleted: $p" }
    }
    Say 'Uninstalled. Restart Claude Code (or open /hooks) for it to take effect.'
    exit 0
}

# ---------- Install / update ----------
if (-not $voices) { throw 'No speech voice is available on this machine.' }
New-Item -ItemType Directory -Force -Path $claude | Out-Null
foreach ($f in 'speak.ps1', 'speak-hook.sh') {
    $src = Join-Path $here $f
    if (-not (Test-Path $src)) { throw "Missing $src" }
    # Write with LF line endings for the bash script.
    $text = [IO.File]::ReadAllText($src, $utf8)
    if ($f -like '*.sh') { $text = $text -replace "`r`n", "`n" }
    [IO.File]::WriteAllText((Join-Path $claude $f), $text, $utf8)
    Say "Copied : $f -> $claude"
}

$changed = $false
if ($oldPresent) { $null = Remove-HookCommand $cfg 'Stop' $oldCmd; $changed = $true; Say 'Removed the old automatic Stop hook.' }
if (-not $installed) {
    if (-not $cfg.PSObject.Properties['hooks']) { $cfg | Add-Member -NotePropertyName hooks -NotePropertyValue ([pscustomobject]@{}) }
    $entry = [pscustomobject]@{ hooks = @([pscustomobject]@{ type = 'command'; command = $hookCmd; timeout = 15 }) }
    if ($cfg.hooks.PSObject.Properties['UserPromptSubmit']) { $cfg.hooks.UserPromptSubmit = @($cfg.hooks.UserPromptSubmit) + $entry }
    else { $cfg.hooks | Add-Member -NotePropertyName UserPromptSubmit -NotePropertyValue @($entry) }
    $changed = $true
}
if ($changed) { Save-Settings $cfg; Say 'Hook   : added UserPromptSubmit -> bash "$HOME/.claude/speak-hook.sh"' }
else { Say 'Hook   : already installed (scripts updated)' }
Say 'Done. Type "speak" in Claude Code to hear the last reply. New sessions pick it up automatically.'
