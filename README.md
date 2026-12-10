# codex-autoqueue

[![tests](https://github.com/Vitaliy-Pikalo/codex-autoqueue/actions/workflows/tests.yml/badge.svg)](https://github.com/Vitaliy-Pikalo/codex-autoqueue/actions/workflows/tests.yml)

Queue Codex CLI tasks and have them run on their own when your ChatGPT/Codex usage limit resets.
Windows-first: plain PowerShell 5.1 + Task Scheduler, no admin rights, no dependencies beyond the Codex CLI.

- **Pre-fire anything**: queue a prompt tonight, it runs with `codex exec` the moment usage is back.
- **Continue**: queue `-Continue` and it runs `codex exec resume --last` in that project.
- **Cut off mid-task?** If a queued task hits the limit halfway, the next run resumes that same thread instead of starting over.
- **No blind polling**: Codex's limit message says when to try again (`try again at 3:57 PM`). The runner stores that time and doesn't call Codex before it, so your history doesn't fill with empty threads.

## Install

Requires Windows 10 1903+ and the [Codex CLI](https://developers.openai.com/codex/cli) signed in with your ChatGPT account.

```powershell
npm install -g @openai/codex
codex login                      # once; uses your ChatGPT plan's limits
git clone https://github.com/Vitaliy-Pikalo/codex-autoqueue.git
cd codex-autoqueue
.\install-task.ps1               # checks the queue every 10 minutes while you're signed in
```

`install-task.ps1` options: `-IntervalMinutes 5`, `-Wake` (wake the PC from sleep to run; also needs "Allow wake timers" in your power plan). Remove with `.\uninstall-task.ps1`.

## Use

```powershell
# a new task in a project
.\Add-CodexTask.ps1 "add unit tests for the quote parser and make them pass" -Cwd C:\code\rfq-engine

# continue the latest session in a project
.\Add-CodexTask.ps1 -Continue -Cwd C:\code\rfq-engine

# resume a specific session
.\Add-CodexTask.ps1 -Session 01a25edf-... "finish the migration" -Cwd C:\code\app
```

Useful flags: `-Sandbox read-only|workspace-write|danger-full-access` (default `workspace-write`), `-Model`, `-AutoApprove`, `-MaxAttempts`.

Check on things:

```powershell
Get-Content ~\.codex-autoqueue\logs\autoqueue.log -Tail 20   # what ran, what's waiting
.\codex-autoqueue.ps1 -DryRun                                  # what would run now
.\codex-autoqueue.ps1 -Force                                   # run now, ignoring the saved reset time
```

## How it works

```
~\.codex-autoqueue\
  pending\   *.task files, run oldest first (by file name)
  done\      finished tasks
  failed\    tasks that failed max_attempts times, or invalid files (+ .error.txt)
  logs\      autoqueue.log + a full JSONL transcript of every run
  next-try.txt   reset time read from the last limit message
```

Each scheduled run takes the oldest pending task and runs `codex exec --json` with the prompt on stdin:

| result | what happens |
|---|---|
| exit 0 | task moves to `done\` |
| usage limit | task stays in `pending\`, the run stops, and the reset time is saved. If the agent had already made progress, the task is rewritten to resume that thread. |
| other error | `attempts` goes up; after `max_attempts` (default 3) the task moves to `failed\` |

A limit hit is only detected from Codex's own error events and stderr, never from agent messages, so a task like "add rate limiting to the API" can't be mistaken for a limit.

## Task file format

You can drop `.task` files into `pending\` by hand. See [`examples/`](examples).

```
mode: new                 # new | resume-last | resume
cwd: C:\code\my-project
sandbox: workspace-write  # read-only | workspace-write | danger-full-access
approvals: auto           # manual (default) | auto -> --approve-for-me
session: <id>             # needed for mode: resume
model: <model>            # optional
max_attempts: 3
---
The prompt. Any number of lines.
```

A file with no `---` line is treated as a plain prompt for a new task.

## Safety

- Tasks run unattended with the sandbox you pick. `workspace-write` (default) lets Codex edit files inside `cwd` only.
- `codex exec` can't stop to ask you for approval; it rejects approval requests. `approvals: auto` routes them to Codex's automatic reviewer instead. Neither option skips the sandbox.
- Nothing here uses `--dangerously-bypass-approvals-and-sandbox`.
- Your PC has to be on and you have to be signed in (a locked screen is fine). Use `-Wake` if it sleeps.
- `-Wake` also needs wake timers on: `powercfg /setacvalueindex SCHEME_CURRENT SUB_SLEEP RTCWAKE 1` (and `/setdcvalueindex` for battery), then `powercfg /setactive SCHEME_CURRENT`.
- Most newer laptops use Modern Standby (`powercfg /a` shows "S0 Low Power Idle"). There, a sleeping PC may not wake on schedule at all. The reliable fix is to keep it awake while plugged in (Settings > System > Power > "When plugged in, put my device to sleep after: Never").

## Codex desktop app

codex-autoqueue drives the CLI. To auto-continue sessions you started in the **desktop app**, use [unsnooze](https://github.com/saaranshM/unsnooze): its daemon watches the files the app writes and revives a session when the limit resets. `.\install-unsnooze-daemon.ps1` installs it and starts the daemon at every logon (`-Uninstall` to remove).

## Tests

```powershell
.\tests\run-all.ps1
```

No Pester needed. The tests use a fake `codex` launcher, so they never touch your account. CI runs them on `windows-latest`.

## License

MIT
