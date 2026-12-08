# agenticSkills

A collection of my Claude Code skills. Each skill lives in its own folder with a `SKILL.md` and any scripts it needs.

## Index

| Skill | Platform | What it does |
|---|---|---|
| [my-speak-aloud](my-speak-aloud/) | Windows | Type `speak` in Claude Code to hear the last reply read aloud. Supports pause, resume, restart, stop, `speak back N` and `speak from <text>`. `speak file <name>` reads a markdown file aloud, with the same commands after `speak file`. The commands never reach Claude, so they use no tokens. |
| [dev-squad](dev-squad/) | Any | Type `/dev-squad <feature>` to take a feature from requirements to reviewed, tested code. A squad of agents, each in a fresh context, handles requirements, codebase context, an architecture-first plan, an Opus plan review, tests written before code, Haiku and Sonnet coders, hands-on Playwright/curl testing with evidence, bug fixing, and an Opus code and security review. Everything is tracked in `.dev-squad/<feature>/`. Use `/dev-squad lite` for small changes. |

## Installing a skill

1. Copy the skill's folder into `~/.claude/skills/` (on Windows: `C:\Users\<you>\.claude\skills\`).
2. Open a new Claude Code session. The skill then shows up in the skills list.
3. Some skills need a setup step, which is described in their `SKILL.md`.

### my-speak-aloud setup

After copying the folder, run this in PowerShell:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.claude\skills\my-speak-aloud\scripts\install.ps1"
```

This adds one `UserPromptSubmit` hook to `~/.claude/settings.json` and backs up the file first. To update an existing install, copy the new folder over the old one and run the same command again: it replaces the two scripts and leaves the hook as it is. Add `-Check` to see the current state without changing anything, or `-Uninstall` to remove the hook.

## Adding a new skill

1. Create a folder named after the skill, containing a `SKILL.md`.
2. Add a row for it to the index table above.
