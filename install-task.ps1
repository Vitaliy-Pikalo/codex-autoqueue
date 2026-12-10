<#
.SYNOPSIS
    Register a Windows scheduled task that runs codex-autoqueue every few minutes.
.DESCRIPTION
    Runs as the current user, only while you are signed in (a locked screen is fine).
    No admin rights and no stored password needed.
    -Wake lets the task wake the PC from sleep. Off by default: on a laptop that means
    waking every interval all night. It also needs "Allow wake timers" enabled in your power plan.
.EXAMPLE
    .\install-task.ps1                     # every 10 minutes
    .\install-task.ps1 -IntervalMinutes 5 -Wake
#>
param(
    [ValidateRange(1, 1440)][int]$IntervalMinutes = 10,
    [switch]$Wake,
    [string]$TaskName = 'codex-autoqueue'
)
$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot 'codex-autoqueue.ps1'
$psArgs = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`""

# conhost --headless (Windows 10 1903+, build 18362) runs PowerShell with no console window,
# so nothing flashes on screen every interval. It does not pass the exit code through, so the
# task's "Last Run Result" will always read 0 - check logs\autoqueue.log instead.
$conhost = Join-Path $env:SystemRoot 'System32\conhost.exe'
if ([Environment]::OSVersion.Version.Build -ge 18362 -and (Test-Path $conhost)) {
    $action = New-ScheduledTaskAction -Execute $conhost -Argument "--headless powershell.exe $psArgs" -WorkingDirectory $PSScriptRoot
} else {
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $psArgs -WorkingDirectory $PSScriptRoot
}

$every = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes $IntervalMinutes)
$logon = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 5) -WakeToRun:$Wake
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited

Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $every, $logon -Settings $settings `
    -Principal $principal -Description 'Runs queued Codex tasks when the usage limit resets (github.com/Vitaliy-Pikalo/codex-autoqueue)' -Force | Out-Null

Write-Host "Registered scheduled task '$TaskName': every $IntervalMinutes min, at logon, wake=$([bool]$Wake)"
Write-Host "Queue: $env:USERPROFILE\.codex-autoqueue\pending   Log: $env:USERPROFILE\.codex-autoqueue\logs\autoqueue.log"
