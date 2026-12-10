<#
.SYNOPSIS
    Queue a Codex task to run when your usage limit resets.
.EXAMPLE
    .\Add-CodexTask.ps1 "add unit tests for the quote parser" -Cwd C:\code\rfq-engine
.EXAMPLE
    .\Add-CodexTask.ps1 -Continue -Cwd C:\code\rfq-engine      # resume the latest session there
.EXAMPLE
    .\Add-CodexTask.ps1 -Session 019a-... "finish the migration"  # resume a specific session
#>
[CmdletBinding(DefaultParameterSetName = 'New')]
param(
    [Parameter(Position = 0)][string]$Prompt,
    [string]$Cwd = $PWD.Path,
    [Parameter(ParameterSetName = 'Continue')][switch]$Continue,
    [Parameter(ParameterSetName = 'Session')][string]$Session,
    [ValidateSet('read-only', 'workspace-write', 'danger-full-access')][string]$Sandbox = 'workspace-write',
    [string]$Model,
    [switch]$AutoApprove,   # pass --approve-for-me: codex's reviewer answers approval requests instead of rejecting them
    [int]$MaxAttempts = 3,
    [string]$Name
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'src\CodexAutoQueue.psm1') -Force

$mode = 'new'
if ($Continue) { $mode = 'resume-last' }
if ($Session) { $mode = 'resume' }
if ($mode -eq 'new' -and -not $Prompt) { throw 'Give a prompt, or use -Continue / -Session.' }
$Cwd = (Resolve-Path -LiteralPath $Cwd).Path

if (-not $Name) {
    $slug = if ($Prompt) { ($Prompt -replace '[^A-Za-z0-9]+', '-').Trim('-').ToLower() } else { $mode }
    if ($slug.Length -gt 40) { $slug = $slug.Substring(0, 40).Trim('-') }
    $Name = (Get-Date -Format 'yyyyMMdd-HHmmss') + "-$slug"
}
$path = Join-Path (Get-AutoQueueHome) "pending\$Name.task"
$task = [pscustomobject]@{
    path = $path; mode = $mode; cwd = $Cwd; sandbox = $Sandbox; session = $Session
    model = $Model; approvals = $(if ($AutoApprove) { 'auto' } else { 'manual' }); max_attempts = $MaxAttempts; attempts = 0; prompt = $Prompt
}
Write-CodexTask $task
Read-CodexTask $path | Out-Null   # validate what we wrote
Write-Host "Queued: $path"
