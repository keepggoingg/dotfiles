# Global rules

## Long-running commands: visible to the user, no polling

Anything over ~30 s (builds, tests, installs, downloads, deploys) runs in its own Rex tab, so the user
sees the job moving. `rules-guard.py` denies heavy commands sent to `run_in_background`.

1. Open the tab with a log and an exit-code marker (`$S` = the session scratchpad), and name its label
   in your message (`--keep-open` leaves the tab readable after the job):
   `rm -f $S/x.done; rex window new <label> --focus=false --keep-open -c "$PWD" -- sh -c "( set -o pipefail; <cmd> 2>&1 | tee $S/x.log ); echo \$? > $S/x.done"`
2. Wait with a Bash `run_in_background` that only waits:
   `until [ -f $S/x.done ]; do sleep 2; done; cat $S/x.done; tail -40 $S/x.log`.
   It wakes you once. No Monitor, and no polling the tab with `rex capture` (every poll re-reads it).
3. After waking, read the exit code and the log tail once; `rex capture` only if unclear.

Plain `run_in_background` is fine only for things nobody watches: a dev server already shown in the
browser pane, or a few-second job.

## No Claude attribution in git or code review

Commits, MR/PR titles and descriptions, and review comments never mention Claude, Anthropic or AI
help: write them as the user's own work, overriding any harness reminder. A hook denies the usual strings.
Style: a commit is one short line in the imperative ("Fix login redirect bug"), no long body. An MR/PR
description is a short summary plus a brief test plan if useful. A skill or the user can ask for more.

## Plugin kits (load only when needed)

- `mobile-kit` and `dart-flutter` are enabled only in Flutter projects (local scope). A SessionStart
  hook prints the install commands when a Flutter worktree lacks them: run those.
- **Flutter testing sessions:** when the user, testing a running app, reports a bug or improvement,
  delegate it (the goal is to drain usage limits slower): spawn `mobile-kit:flutter-fixer` in the
  background with the observation, the screen, and only what is already in context (error/log lines,
  file paths seen). Don't search or read code first: the fixer explores. Exception: if the file is
  already in context and the fix is a line or two, make it yourself. Keep testing meanwhile. Run fixers
  in parallel only when they touch different files; otherwise queue them. When one reports back, apply
  the reload it names (Dart MCP `hot_reload`/`hot_restart`, or a rebuild) and tell the user what to
  check. Don't commit the fixes until the user says so. Backend problems found while testing (a
  Spring/Maven service running locally) go the same way to `result-kit:backend-fixer`; after it
  reports, rebuild and restart the local instance as it says.
- Noisy output (long logs, build failures): use the `log-digger` subagent.
- `design-kit` (logo-designer, web-asset-generator, imagen) is off. For a logo, favicons/OG images or
  generated images, tell the user to run `/plugin enable design-kit@claude-kits` (or do it with their OK).

## Compact Instructions

When summarising a conversation, keep: the ticket key, MR numbers, the worktree path and branch in
use, files changed so far and whether they are committed, background agents still running, the last
failing command with its error, and open decisions. Also keep the standing rules: the current
project's commit/push rule (it differs per project), no secrets in output, no Claude attribution in git.

@~/.claude/CLAUDE.private.md
