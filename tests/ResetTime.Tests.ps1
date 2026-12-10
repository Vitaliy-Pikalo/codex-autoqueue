. (Join-Path $PSScriptRoot '_assert.ps1')
Import-Module (Join-Path $PSScriptRoot '..\src\CodexAutoQueue.psm1') -Force

Write-Host 'reset hint extraction (real codex 0.175 message)'
$real = '{"type":"error","message":"You' + [char]0x2019 + 've hit your usage limit. Upgrade to Pro (https://chatgpt.com/explore/pro), visit https://chatgpt.com/settings/usage to purchase more credits or try again at 3:57 PM."}'
$o = Get-CodexRunOutcome -ExitCode 1 -Output $real
Assert-Equal 'limited' $o.state 'real message (curly apostrophe) -> limited'
Assert-Equal '3:57 PM' $o.reset_hint 'hint extracted'
$o = Get-CodexRunOutcome -ExitCode 1 -Output 'ERROR: You have reached your usage limit. Try again after Aug 27, 00:08.'
Assert-Equal 'Aug 27, 00:08' $o.reset_hint 'date+time hint extracted'

Write-Host 'ConvertTo-ResetTime'
$now = Get-Date '2026-12-10T02:30:00'
Assert-Equal (Get-Date '2026-12-10T15:57:00') (ConvertTo-ResetTime '3:57 PM' -Now $now) 'later today'
Assert-Equal (Get-Date '2026-12-11T01:00:00') (ConvertTo-ResetTime '1:00 AM' -Now $now) 'earlier time -> tomorrow'
Assert-Equal (Get-Date '2026-12-12T07:30:00') (ConvertTo-ResetTime 'Dec 12, 07:30' -Now $now) 'month day time'
Assert-Equal (Get-Date '2027-01-02T09:00:00') (ConvertTo-ResetTime 'Jan 2, 09:00' -Now (Get-Date '2026-12-30T10:00')) 'rolls into next year'
Assert-Equal (Get-Date '2026-12-10T03:15:00') (ConvertTo-ResetTime '45 minutes' -Now $now) 'relative minutes'
Assert-Equal $null (ConvertTo-ResetTime 'whenever' -Now $now) 'garbage -> null'

Write-Host 'Invoke-AutoQueue waits until the reset time'
$q = New-TestDir
$env:CODEX_AUTOQUEUE_HOME = $q
$env:CODEX_AUTOQUEUE_CODEX_BIN = Join-Path $PSScriptRoot 'fake-codex.cmd'
$env:FAKE_CODEX_LOG = Join-Path $q 'call'
Get-AutoQueueHome | Out-Null
Set-Content (Join-Path $q 'pending\a.task') 'x' -Encoding UTF8
$env:FAKE_CODEX_MODE = 'limit'   # fake says "Try again after 07:30."
$s = Invoke-AutoQueue
Assert-Equal $true ($null -ne $s.waiting_until) 'reset time saved'
Assert-Equal $true (Test-Path (Join-Path $q 'next-try.txt')) 'next-try.txt written'
$env:FAKE_CODEX_MODE = 'ok'
$s = Invoke-AutoQueue
Assert-Equal 0 $s.completed 'does not call codex before the reset time'
$s = Invoke-AutoQueue -Force
Assert-Equal 1 $s.completed '-Force runs anyway'
Assert-Equal $false (Test-Path (Join-Path $q 'next-try.txt')) 'next-try cleared after -Force run'

Remove-Item Env:\CODEX_AUTOQUEUE_HOME, Env:\CODEX_AUTOQUEUE_CODEX_BIN, Env:\FAKE_CODEX_LOG, Env:\FAKE_CODEX_MODE -ErrorAction SilentlyContinue
Complete-Tests
