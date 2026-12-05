---
name: my-speak-aloud
description: Install, update, check, troubleshoot or uninstall the "speak" read-aloud commands for Claude Code on Windows. Typing "speak" as a whole message reads Claude's last reply aloud, with pause, resume, restart, stop, "speak back N" (go back N characters) and "speak from [N] <text>" (read from the Nth place that text appears). The commands never reach Claude and cost no tokens. Use when D asks to "set up read aloud", "install speak", "text to speech for Claude", "add speak to this machine", "speak is not working", "remove read aloud", or runs /my-speak-aloud.
metadata:
  author: D
  version: "1.0.0"
  platform: Windows 10/11 (PowerShell 5.1+, System.Speech, Git Bash)
---

# Speak aloud for Claude Code (Windows)

Adds on-demand text-to-speech to Claude Code. Nothing is spoken automatically: D types a
`speak` command as the **whole message**. A `UserPromptSubmit` hook catches it, blocks it (so it
never reaches Claude and costs no tokens) and controls a hidden background speaker.

## Commands (type as the whole message)

| Command | What it does |
|---|---|
| `speak` | Read the last reply aloud (about 500 characters at a time) |
| `speak pause` | Pause |
| `speak resume` | Continue from where it paused |
| `speak restart` / `speak again` | Read the last reply again from the beginning |
| `speak back N` | Go back N characters from where it is (or stopped) and read on. No N = 100. `-1`, or N bigger than what was read, starts from the beginning |
| `speak from <text>` | Read from the 1st place `<text>` appears in the last reply |
| `speak from N <text>` | Read from the Nth place `<text>` appears |
| `speak stop` | Stop |

`speak from` ignores case, punctuation and spacing. If there is no exact match it uses the closest
word-by-word match (needs 60% of the words; `1` = `one`; `product` matches `production`), so
dictated or slightly wrong text still works. Code blocks and links are not read, so text inside
them cannot be found. Any other message (even one starting with "speak") goes to Claude as normal.

## Files

| File | Purpose |
|---|---|
| `scripts/speak.ps1` | Everything: command parsing, reading the transcript, cleaning text, the background speaker, pause/resume, position tracking, `back`/`from` search |
| `scripts/speak-hook.sh` | Fast bash pre-check run on every prompt; only starts PowerShell for a speak command |
| `scripts/install.ps1` | Copies the two scripts to `~/.claude/` and merges the hook into `~/.claude/settings.json` (`-Uninstall`, `-Check`) |

Runtime state lives in `%TEMP%`: `claude-speak.pid` (speaker process), `claude-speak.ctl`
(pause/resume request), `claude-speak.txt` (cleaned text being read), `claude-speak.pos`
(character position, updated after every word).

## Workflow

### 1. Check the machine

- Confirm Windows (`$env:OS` is `Windows_NT`). On macOS/Linux, stop and tell D this skill is
  Windows-only; offer to port it (`say` / `espeak` with SIGSTOP/SIGCONT for pause) as a separate task.
- Run the installer in check mode and show D the result:
  ```
  powershell -NoProfile -ExecutionPolicy Bypass -File "<skill dir>/scripts/install.ps1" -Check
  ```
  It lists the voices, whether `bash` is found, and whether the hook is already installed.
  Needs at least one voice and `bash` (Git for Windows).

### 2. Show D the change, then install

Tell D what will change (two files copied to `~/.claude/`, one `UserPromptSubmit` hook added to
`~/.claude/settings.json`, existing settings kept, backup written) and wait for a yes. Then:

```
powershell -NoProfile -ExecutionPolicy Bypass -File "<skill dir>/scripts/install.ps1"
```

Re-running it is safe: it updates the scripts and never adds the hook twice. It also removes the
older "speak after every reply" Stop hook if an earlier version installed it.

### 3. Test

Dry run (prints what would be read, no sound). Use a sample transcript line such as
`{"type":"assistant","message":{"content":[{"type":"text","text":"Hello. Read aloud is working."}]}}`:

```bash
echo '{"prompt":"speak","transcript_path":"<sample.jsonl>"}' \
  | powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$HOME/.claude/speak.ps1" -DryRun
```

Expected: `READ [0..29] Hello. Read aloud is working.` Then try `speak from 2 <text>` and
`speak back 10` the same way. For a real test pipe the same JSON into
`bash "$HOME/.claude/speak-hook.sh"`; it prints `{"decision":"block",...}` and speaks.
When testing, point `TEMP` at an empty scratch folder so D's real state files are untouched.

### 4. Tell D how to turn it off

- Stop the current speech: `speak stop`
- Remove it: `install.ps1 -Uninstall` (removes the hook and the two scripts, keeps a settings backup),
  or delete the `UserPromptSubmit` entry for `speak-hook.sh` in `~/.claude/settings.json` / `/hooks`.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `speak` goes to Claude as a normal message | Hook not loaded: run `install.ps1 -Check`; restart Claude Code or open `/hooks`; make sure `bash` is on PATH |
| "Nothing to read" | No assistant text yet in this session, or the last reply was only code |
| `speak pause` says nothing is playing | The speech already finished; use `speak back N` or `speak restart` |
| Each command takes about 2 s | Normal: PowerShell start-up. Normal prompts only pay for the bash check (well under 1 s) |
| A window flashes | Hidden-window start of PowerShell; harmless |
| `speak from` finds the wrong place | Paste more words, or add the occurrence number: `speak from 2 <text>` |

## Rules

- Never overwrite `settings.json` wholesale; always merge through `install.ps1` (it backs up and
  refuses to write if the file is not valid JSON).
- Do not change the trigger words without updating both `speak.ps1` and the regex in `speak-hook.sh`.
- Do not add attribution or mention Claude in any commit made for this skill.
