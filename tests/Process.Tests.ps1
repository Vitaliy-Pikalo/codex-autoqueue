. (Join-Path $PSScriptRoot '_assert.ps1')
Import-Module (Join-Path $PSScriptRoot '..\src\CodexAutoQueue.psm1') -Force

Write-Host 'Invoke-CodexProcess (fake codex)'
$d = New-TestDir
$env:CODEX_AUTOQUEUE_CODEX_BIN = Join-Path $PSScriptRoot 'fake-codex.cmd'
$env:FAKE_CODEX_LOG = Join-Path $d 'call'

$env:FAKE_CODEX_MODE = 'ok'
$prompt = "line one with ""quotes""`nline two & pipes | here"
$r = Invoke-CodexProcess -Arguments @('exec', '--cd', 'C:\Some Folder', '-') -Prompt $prompt -WorkingDirectory $d
Assert-Equal 0 $r.exit_code 'ok run exits 0'
Assert-Equal 'completed' (Get-CodexRunOutcome $r.exit_code $r.output).state 'ok run classified completed'
$stdin = (Get-Content "$($env:FAKE_CODEX_LOG).stdin" -Raw -Encoding UTF8).Trim() -replace "`r", ''
Assert-Equal $prompt $stdin 'multi-line prompt with quotes and & | arrives intact on stdin'
$argLine = (Get-Content "$($env:FAKE_CODEX_LOG).args" -Raw).Trim()
Assert-Equal 'exec --cd "C:\Some Folder" -' $argLine 'path with space is quoted'

$env:FAKE_CODEX_MODE = 'limit'
$r = Invoke-CodexProcess -Arguments @('exec', '-') -Prompt 'x' -WorkingDirectory $d
$o = Get-CodexRunOutcome $r.exit_code $r.output
Assert-Equal 'limited' $o.state 'limit run classified limited'
Assert-Equal 'fake-thread-1' $o.thread_id 'thread id read from real process output'

$env:FAKE_CODEX_MODE = 'fail'
$r = Invoke-CodexProcess -Arguments @('exec', '-') -Prompt 'x' -WorkingDirectory $d
Assert-Equal 'failed' (Get-CodexRunOutcome $r.exit_code $r.output).state 'fail run classified failed'

Remove-Item Env:\CODEX_AUTOQUEUE_CODEX_BIN, Env:\FAKE_CODEX_LOG, Env:\FAKE_CODEX_MODE
Complete-Tests
