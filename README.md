# codex-autoqueue

Run Codex CLI tasks automatically when your ChatGPT/Codex usage limit resets. Windows-first (PowerShell + Task Scheduler).

Two things it does:

1. **Pre-fire anything**: drop a prompt into a queue. When your limit resets, it runs with `codex exec`.
2. **Continue**: queue a `resume-last` task and it runs `codex exec resume --last "continue"` once usage is back.

> Work in progress. See commits for the build-up step by step.

## License

MIT
