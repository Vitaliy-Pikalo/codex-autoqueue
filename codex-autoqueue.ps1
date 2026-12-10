<#
.SYNOPSIS
    Run pending codex-autoqueue tasks once. Task Scheduler calls this every few minutes.
.EXAMPLE
    .\codex-autoqueue.ps1            # process the queue
    .\codex-autoqueue.ps1 -DryRun    # show what would run, change nothing
    .\codex-autoqueue.ps1 -Force     # ignore the saved reset time (e.g. after you redeemed a banked reset)
#>
param(
    [int]$TimeoutMinutes = 240,
    [switch]$DryRun,
    [switch]$Force
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'src\CodexAutoQueue.psm1') -Force

# One runner at a time: a long task can outlast the scheduler interval.
$mutex = New-Object System.Threading.Mutex($false, 'Local\codex-autoqueue')
try { $acquired = $mutex.WaitOne(0) }
catch [System.Threading.AbandonedMutexException] { $acquired = $true }  # previous run crashed; we own it now
if (-not $acquired) { Write-Host 'Another codex-autoqueue run is in progress, exiting.'; exit 0 }
try {
    $summary = Invoke-AutoQueue -TimeoutMinutes $TimeoutMinutes -DryRun:$DryRun -Force:$Force
    $total = $summary.completed + $summary.limited + $summary.failed + $summary.skipped
    if ($total -gt 0) {
        Write-AutoQueueLog ("RUN   completed={0} limited={1} failed={2} skipped={3}" -f $summary.completed, $summary.limited, $summary.failed, $summary.skipped)
    }
}
catch {
    Write-AutoQueueLog "ERROR $($_.Exception.Message)"
    exit 1
}
finally {
    $mutex.ReleaseMutex(); $mutex.Dispose()
}
