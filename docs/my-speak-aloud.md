# my-speak-aloud

Skill folder: [`my-speak-aloud/`](../my-speak-aloud/) · Platform: Windows 10/11 · Version: 1.1.0

## 1. What it does

Adds on-demand read-aloud to Claude Code. You type `speak` as your whole message and Claude's last reply is read out by Windows' built-in voice. You can pause, resume, jump back, jump to a phrase, or read a markdown file instead of the reply.

The speak commands never reach Claude, so they use **no tokens** and don't add anything to the conversation.

## 2. When to use it

- Listening to a long answer while you look at something else.
- Proofreading a draft or a markdown doc by ear.
- Resting your eyes.

Nothing is read automatically. If you want silence, just don't type `speak`.

## 3. Requirements

- Windows 10 or 11 with PowerShell 5.1 or later.
- At least one installed Windows voice (System.Speech).
- `bash` on PATH, which comes with Git for Windows.
- Claude Code.

## 4. Install and setup

1. Copy the `my-speak-aloud` folder into `C:\Users\<you>\.claude\skills\`.
2. Run the installer in PowerShell:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.claude\skills\my-speak-aloud\scripts\install.ps1"
   ```
3. Restart Claude Code (or open `/hooks`) so the new hook is loaded.

What the installer changes:
- Copies `speak.ps1` and `speak-hook.sh` to `~/.claude/`.
- Adds one `UserPromptSubmit` hook to `~/.claude/settings.json`. Your other settings are kept and a backup is written first.

Useful flags:
- `-Check` shows the voices, whether `bash` is found and whether the hook is installed, without changing anything.
- `-Uninstall` removes the hook and the two scripts (a settings backup is kept).

To update, copy the new folder over the old one and run the installer again. It replaces the scripts and never adds the hook twice.

You can also ask Claude: "install speak", "set up read aloud" or `/my-speak-aloud`, and it will run the check, show you the change and install after you say yes.

## 5. How to use it

Type each command as the **whole message**.

### Reading the last reply

| Command | What it does |
|---|---|
| `speak` | Read the last reply to the end |
| `speak pause` | Pause |
| `speak resume` | Continue from where it paused |
| `speak restart` or `speak again` | Start the last reply again from the beginning |
| `speak back N` | Go back N characters and read on. No N means 100. `-1`, or more than has been read, means the beginning |
| `speak from <text>` | Read from the first place `<text>` appears |
| `speak from N <text>` | Read from the Nth place `<text>` appears |
| `speak stop` | Stop |

### Reading a markdown file

Put `file` after `speak`:

| Command | What it does |
|---|---|
| `speak file <name or path>` | Read that file from the beginning |
| `speak file` or `speak file restart` | Read the last named file again |
| `speak file back N` | Go back N characters in that file |
| `speak file from [N] <text>` | Read the file from the Nth place `<text>` appears |
| `speak file pause` / `resume` / `stop` | Same as without `file` |

The rule to remember: **with `file` a command uses the file; without `file` it uses the latest reply.**

Examples:
- `speak file notes` finds `notes.md` in the session folder or its subfolders.
- `speak file "C:\docs\my plan.md"` reads a file with spaces in its path.
- `speak from 2 error handling` reads from the second place "error handling" appears.

### Good to know

- Starting any new read stops whatever is playing. If a command fails (file or text not found), the current speech keeps going.
- `speak from` ignores case, punctuation and spacing. If there's no exact match, it uses the closest word-by-word match (60% of the words), so dictated text still works.
- Code blocks, links, HTML comments and front matter are skipped when reading, so text inside them can't be found with `from`.
- Files over 512 KB are refused.
- Any other message, even one starting with "speak", goes to Claude as normal.

## 6. How it works

```
You type "speak ..."  →  UserPromptSubmit hook (speak-hook.sh)
                            │  quick regex check, under 1 s
                            ├─ not a speak command → message goes to Claude as normal
                            └─ speak command → speak.ps1
                                   ├─ reads the transcript (last reply) or the markdown file
                                   ├─ cleans the text (drops code, links, markdown symbols)
                                   ├─ starts or controls a hidden background speaker process
                                   └─ returns {"decision":"block"} so Claude never sees the message
```

| File | Role |
|---|---|
| `scripts/speak-hook.sh` | Runs on every prompt. A fast bash regex decides whether it's a speak command, so normal prompts aren't slowed down. Only then starts PowerShell. |
| `scripts/speak.ps1` | Does everything else: parses the command, reads the transcript or file, finds the file, cleans the text, runs the background speaker, tracks the position, handles `back` and `from`. |
| `scripts/install.ps1` | Copies the scripts and merges the hook into `settings.json` safely (`-Check`, `-Uninstall`). |

State is kept in `%TEMP%`:

| File | Holds |
|---|---|
| `claude-speak.pid` | Background speaker process id |
| `claude-speak.ctl` | Pause or resume request |
| `claude-speak.txt` | Cleaned text being read |
| `claude-speak.pos` | Character position reached, updated after every word |
| `claude-speak.src` | Whether the text is the reply or a file path |
| `claude-speak.file` | The last file named with `speak file` |

The position file is what makes `back` and `resume` work: the speaker writes its position after every word, and a new command reads it to know where to continue.

## 7. Troubleshooting

| Symptom | Fix |
|---|---|
| `speak` goes to Claude as a normal message | The hook isn't loaded. Run `install.ps1 -Check`, restart Claude Code or open `/hooks`, and make sure `bash` is on PATH. |
| "Nothing to read" | There's no reply text yet in this session, or the last reply was only code. |
| `speak pause` says nothing is playing | The speech already finished. Use `speak back N` or `speak restart`. |
| Each command takes about 2 seconds | Normal: that's PowerShell starting. Normal prompts only pay for the quick bash check. |
| A window flashes | PowerShell starting hidden. Harmless. |
| "File not found" | Give a full path, or check the name (`.md` is added only when there's no extension). |
| "Several files are called …" | Type the path it suggests, e.g. `speak file docs/notes.md`. |
| `speak from` finds the wrong place | Use more words, or add the occurrence number: `speak from 2 <text>`. |

## 8. Changing or removing it

- Stop the current speech: `speak stop`.
- Remove it: run `install.ps1 -Uninstall`, or delete the `UserPromptSubmit` entry for `speak-hook.sh` in `~/.claude/settings.json`.
- If you change the trigger words (including `file`), update both `speak.ps1` and the regex in `speak-hook.sh`, or the hook and the script will disagree.
