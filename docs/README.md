# Skill docs

One guide per skill: what it is for, how to install it, how to use it, and how it works inside. The skill's own `SKILL.md` is written for Claude; these guides are written for people.

| Skill | Guide | Platform | In one line |
|---|---|---|---|
| my-speak-aloud | [my-speak-aloud.md](my-speak-aloud.md) | Windows | Type `speak` to hear Claude's last reply (or a markdown file) read aloud, with no tokens used. |
| dev-squad | [dev-squad.md](dev-squad.md) | Any | Type `/dev-squad <feature>` to take a feature from requirements to reviewed, tested code with a squad of agents. |

## How skills work (the short version)

- A skill is a folder with a `SKILL.md` file. The top of that file (the `name` and `description`) is always visible to Claude; the rest is loaded only when the skill is used.
- Claude uses a skill when your request matches its description, or when you call it by name as a slash command (for example `/dev-squad`).
- Extra files in the folder (`scripts/`, `references/`, `templates/`) are read or run only when the skill needs them, so a large skill doesn't cost tokens until it's used.

## Installing any skill

1. Copy the skill's folder into `~/.claude/skills/` (on Windows: `C:\Users\<you>\.claude\skills\`).
2. Open a new Claude Code session. The skill shows up in the skills list.
3. If the skill needs a setup step, its guide here says so.

## Adding a guide for a new skill

Create `docs/<skill-name>.md` with these sections, then add a row to the table above:

1. What it does
2. When to use it (and when not to)
3. Requirements
4. Install and setup
5. How to use it (commands or prompts, with examples)
6. How it works (flow, files, where state is kept)
7. Troubleshooting
8. Changing or removing it
