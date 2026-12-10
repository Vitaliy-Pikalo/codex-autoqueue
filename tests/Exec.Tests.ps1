. (Join-Path $PSScriptRoot '_assert.ps1')
Import-Module (Join-Path $PSScriptRoot '..\src\CodexAutoQueue.psm1') -Force

Write-Host 'Get-CodexExecArgs'
$base = [pscustomobject]@{ mode = 'new'; sandbox = 'workspace-write'; cwd = 'C:\repo'; model = $null; session = $null }
Assert-Equal 'exec --json --skip-git-repo-check --sandbox workspace-write --cd C:\repo -' ((Get-CodexExecArgs $base) -join ' ') 'new task'
$r = $base.PSObject.Copy(); $r.mode = 'resume-last'
Assert-Equal 'exec --json --skip-git-repo-check --sandbox workspace-write --cd C:\repo resume --last -' ((Get-CodexExecArgs $r) -join ' ') 'resume-last puts options before subcommand'
$s = $base.PSObject.Copy(); $s.mode = 'resume'; $s.session = 'abc-123'; $s.model = 'gpt-5.5'
Assert-Equal 'exec --json --skip-git-repo-check --sandbox workspace-write --cd C:\repo --model gpt-5.5 resume abc-123 -' ((Get-CodexExecArgs $s) -join ' ') 'resume by id with model'

$auto = $base.PSObject.Copy(); $auto | Add-Member approvals 'auto'
Assert-Equal 'exec --json --skip-git-repo-check --sandbox workspace-write --cd C:\repo --approve-for-me -' ((Get-CodexExecArgs $auto) -join ' ') 'approvals: auto adds --approve-for-me'

Write-Host 'Get-CodexRunOutcome'
$ok = '{"type":"thread.started","thread_id":"t-1"}' + "`n" + '{"type":"turn.completed"}'
$o = Get-CodexRunOutcome -ExitCode 0 -Output $ok
Assert-Equal 'completed' $o.state 'exit 0 -> completed'
Assert-Equal 't-1' $o.thread_id 'thread id captured'

$lim = '{"type":"thread.started","thread_id":"t-2"}' + "`n" + '{"type":"error","message":"You''ve hit your usage limit. Try again after Dec 10, 07:30."}'
$o = Get-CodexRunOutcome -ExitCode 1 -Output $lim
Assert-Equal 'limited' $o.state 'usage limit error event -> limited'
Assert-Equal 't-2' $o.thread_id 'thread id kept on limit hit'

Assert-Equal 'limited' (Get-CodexRunOutcome -ExitCode 1 -Output 'ERROR: usage_limit_exceeded').state 'plain stderr limit -> limited'

$content = '{"type":"item.completed","item":{"type":"agent_message","text":"I added rate limiting middleware"}}' + "`n" + '{"type":"turn.failed","error":{"message":"sandbox denied write"}}'
Assert-Equal 'failed' (Get-CodexRunOutcome -ExitCode 1 -Output $content).state 'rate limit in agent text is NOT a limit hit'
Assert-Equal 'completed' (Get-CodexRunOutcome -ExitCode 0 -Output 'usage limit').state 'exit 0 always completed'
Assert-Equal 'failed' (Get-CodexRunOutcome -ExitCode 2 -Output 'error: unexpected argument').state 'other errors -> failed'

Complete-Tests
