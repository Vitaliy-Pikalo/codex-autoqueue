<#
.SYNOPSIS
    Optional: keep the unsnooze daemon running so Codex DESKTOP APP sessions that stop on a
    usage limit get continued automatically. (codex-autoqueue itself only drives the CLI.)
.DESCRIPTION
    unsnooze (https://github.com/saaranshM/unsnooze) is a separate open-source tool. Its daemon
    watches the session files the desktop app writes and revives a limit-stopped session when the
    limit resets. On Windows nothing starts it at logon, so this registers a scheduled task that does.
    Installs unsnooze with npm if missing. Undo with: .\install-unsnooze-daemon.ps1 -Uninstall
#>
param([switch]$Uninstall, [string]$TaskName = 'unsnooze-daemon')
$ErrorActionPreference = 'Stop'

if ($Uninstall) {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Write-Host "Removed '$TaskName'. To remove unsnooze itself: unsnooze uninstall; npm uninstall -g unsnooze"
    return
}

$bin = Get-Command unsnooze.cmd -ErrorAction SilentlyContinue
if (-not $bin) {
    Write-Host 'Installing unsnooze from npm...'
    npm install -g unsnooze | Out-Null
    $bin = Get-Command unsnooze.cmd -ErrorAction Stop
}

$conhost = Join-Path $env:SystemRoot 'System32\conhost.exe'
$action = New-ScheduledTaskAction -Execute $conhost -Argument "--headless `"$($bin.Source)`" daemon"
$trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 5)
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal `
    -Description 'Keeps the unsnooze daemon running to auto-continue limit-stopped Codex desktop sessions' -Force | Out-Null
Write-Host "Registered '$TaskName' (runs 'unsnooze daemon' at logon). Check it with: unsnooze status / unsnooze logs"
