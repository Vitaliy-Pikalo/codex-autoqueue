. (Join-Path $PSScriptRoot '_assert.ps1')
Import-Module (Join-Path $PSScriptRoot '..\src\CodexAutoQueue.psm1') -Force

function Reset-Queue {
    $script:q = New-TestDir
    $env:CODEX_AUTOQUEUE_HOME = $script:q
    $env:FAKE_CODEX_LOG = Join-Path $script:q 'call'
    Get-AutoQueueHome | Out-Null
}
function Add-T([string]$Name, [string]$Body) { Set-Content (Join-Path $script:q "pending\$Name") $Body -Encoding UTF8 }
function Count([string]$Sub, [string]$Filter = '*.task') { @(Get-ChildItem (Join-Path $script:q $Sub) -Filter $Filter -File).Count }

$env:CODEX_AUTOQUEUE_CODEX_BIN = Join-Path $PSScriptRoot 'fake-codex.cmd'

Write-Host 'Invoke-AutoQueue: happy path'
Reset-Queue; $env:FAKE_CODEX_MODE = 'ok'
Add-T '01-a.task' 'first'; Add-T '02-b.task' 'second'
$s = Invoke-AutoQueue
Assert-Equal 2 $s.completed 'both tasks completed'
Assert-Equal 0 (Count 'pending') 'pending empty'
Assert-Equal 2 (Count 'done') 'both moved to done'
Assert-Equal 2 (Count 'logs' '*.jsonl') 'a transcript per run'

Write-Host 'Invoke-AutoQueue: limit still active'
Reset-Queue; $env:FAKE_CODEX_MODE = 'limit'
Add-T '01-a.task' 'first'; Add-T '02-b.task' 'second'
$s = Invoke-AutoQueue
Assert-Equal 1 $s.limited 'stops after first limit hit'
Assert-Equal 2 (Count 'pending') 'both stay pending'
Assert-Equal 'first' (Read-CodexTask (Join-Path $q 'pending\01-a.task')).prompt 'empty thread is NOT converted to resume'

Write-Host 'Invoke-AutoQueue: limit hit mid-run'
Reset-Queue; $env:FAKE_CODEX_MODE = 'limit-mid'
Add-T '01-a.task' 'big refactor'
Invoke-AutoQueue | Out-Null
$t = Read-CodexTask (Join-Path $q 'pending\01-a.task')
Assert-Equal 'resume' $t.mode 'task switched to resume'
Assert-Equal 'fake-thread-1' $t.session 'resumes the interrupted thread'
$env:FAKE_CODEX_MODE = 'ok'
Invoke-AutoQueue | Out-Null
$argLine = (Get-Content "$($env:FAKE_CODEX_LOG).args" -Raw).Trim()
Assert-Equal $true ($argLine -like '*resume fake-thread-1 -') 'next run calls codex exec resume <thread>'
Assert-Equal 1 (Count 'done') 'resumed task completes'

Write-Host 'Invoke-AutoQueue: failures and bad files'
Reset-Queue; $env:FAKE_CODEX_MODE = 'fail'
Add-T '01-a.task' "max_attempts: 2`n---`nx"; Add-T '02-bad.task' "mode: nope`n---`nx"
Invoke-AutoQueue | Out-Null
Assert-Equal 1 (Read-CodexTask (Join-Path $q 'pending\01-a.task')).attempts 'attempt counted'
Assert-Equal 1 (Count 'failed') 'invalid file moved to failed'
Assert-Equal 1 (Count 'failed' '*.error.txt') 'invalid file gets an error note'
Invoke-AutoQueue | Out-Null
Assert-Equal 0 (Count 'pending') 'gives up after max_attempts'
Assert-Equal 2 (Count 'failed') 'failed task moved'

Write-Host 'Invoke-AutoQueue: dry run'
Reset-Queue; Add-T '01-a.task' 'x'
$s = Invoke-AutoQueue -DryRun
Assert-Equal 1 $s.skipped 'dry run skips'
Assert-Equal 1 (Count 'pending') 'dry run leaves queue untouched'

Remove-Item Env:\CODEX_AUTOQUEUE_HOME, Env:\CODEX_AUTOQUEUE_CODEX_BIN, Env:\FAKE_CODEX_LOG, Env:\FAKE_CODEX_MODE -ErrorAction SilentlyContinue
Complete-Tests
