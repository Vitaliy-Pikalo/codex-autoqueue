@echo off
rem Stand-in for codex.cmd in tests. Behaviour is picked with FAKE_CODEX_MODE: ok | limit | fail
rem Records its args to %FAKE_CODEX_LOG%.args and its stdin to %FAKE_CODEX_LOG%.stdin
echo %*> "%FAKE_CODEX_LOG%.args"
more > "%FAKE_CODEX_LOG%.stdin"
echo {"type":"thread.started","thread_id":"fake-thread-1"}
if "%FAKE_CODEX_MODE%"=="limit-mid" (
  echo {"type":"item.completed","item":{"type":"agent_message","text":"halfway"}}
  echo {"type":"error","message":"You've hit your usage limit."}
  exit /b 1
)
if "%FAKE_CODEX_MODE%"=="limit" (
  echo {"type":"error","message":"You've hit your usage limit. Try again after 07:30."}
  exit /b 1
)
if "%FAKE_CODEX_MODE%"=="fail" (
  echo {"type":"turn.failed","error":{"message":"sandbox denied write"}}
  exit /b 1
)
echo {"type":"turn.completed"}
exit /b 0
