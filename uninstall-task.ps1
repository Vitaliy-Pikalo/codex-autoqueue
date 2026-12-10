<#
.SYNOPSIS
    Remove the codex-autoqueue scheduled task. Your queue and logs in ~\.codex-autoqueue are kept.
#>
param([string]$TaskName = 'codex-autoqueue')
$ErrorActionPreference = 'Stop'
if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
    Write-Host "Removed scheduled task '$TaskName'. Queue and logs left in $env:USERPROFILE\.codex-autoqueue"
} else {
    Write-Host "No scheduled task named '$TaskName'."
}
