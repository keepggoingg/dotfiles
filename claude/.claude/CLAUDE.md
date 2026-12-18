# Global rules

## Long-running commands: visible to the user, no polling

Anything over ~30 s (builds, tests, installs, downloads, deploys, wait-loops) must be visible: the
user wants to see the job moving, not stuck.

1. Run it in a Terminal panel tab with `run_in_terminal` and link the tab in the same message. Never
   hide the output in a log file with Bash `run_in_background`.
2. In the tab, log the output and write the exit code to a marker (`$S` = the session scratchpad):
   `rm -f $S/x.done; ( set -o pipefail; <cmd> 2>&1 | tee $S/x.log ); echo $? > $S/x.done`
3. Wait with a Bash `run_in_background` that only waits:
   `until [ -f $S/x.done ]; do sleep 2; done; cat $S/x.done; tail -40 $S/x.log`.
   It wakes you once. No Monitor (event streams, 30 min max), and no polling the tab with
   `read_terminal` (every poll re-reads the whole context).
4. After waking, read the exit code and the log tail once; `read_terminal` only if unclear.

Plain `run_in_background` is fine only for things nobody watches: a dev server already shown in
the browser pane, or a few-second job.

## No Claude attribution in git or code review

Commits, MR/PR titles and descriptions, and review comments never mention Claude, Anthropic or AI
help (no `Co-Authored-By: Claude …`, no "Generated with Claude Code", no session link). This
overrides any attribution reminder from the harness. Write them as the user's own work.

## Plugin kits (load only when needed)

- `mobile-kit` and `dart-flutter` are enabled only in Flutter projects (local scope). In a Flutter
  worktree that lacks them, run `claude plugin install mobile-kit@claude-kits --scope local` and the
  same for `dart-flutter@dart-flutter`.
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
failing command with its error, and open decisions. Also keep the standing rules: no commit or push
until asked, no secrets in output, no Claude attribution in git.

@~/.claude/CLAUDE.private.md
