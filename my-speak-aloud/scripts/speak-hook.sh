#!/usr/bin/env bash
# Claude Code UserPromptSubmit hook for read-aloud.
# Only starts PowerShell when the prompt is a speak command, so normal prompts are not slowed down:
#   speak | speak stop|pause|resume|restart|again | speak back [N] | speak from [N] <text>
#   and the same with "file": speak file [<name>] | speak file back [N] | speak file from [N] <text> | ...
input=$(cat)
if printf '%s' "$input" | grep -Eqi '"prompt"[[:space:]]*:[[:space:]]*"[[:space:]]*speak([[:space:]]*"|[[:space:]]+(stop|pause|resume|restart|again)[[:space:]]*"|[[:space:]]+(back|from|file)([[:space:]]|\\n|"))'; then
  printf '%s' "$input" | powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$HOME/.claude/speak.ps1"
fi
exit 0
