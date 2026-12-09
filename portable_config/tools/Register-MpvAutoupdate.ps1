<#
.SYNOPSIS
    Registers the updater as a logon Scheduled Task. Run once.
.NOTES
    No admin needed for a new per-user task. If the task already exists and Windows denies the update, run this
    once from an elevated PowerShell.
#>

# Single quotes do not expand $PSScriptRoot, so build the path first (absolute path is stored: re-register after moving the folder).
$UpdaterScript = Join-Path $PSScriptRoot 'Update-MpvEnvironment.ps1'
$Action = New-ScheduledTaskAction -Execute 'powershell.exe' `
    -Argument ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}"' -f $UpdaterScript)

$Trigger = New-ScheduledTaskTrigger -AtLogOn
$Trigger.Delay = 'PT1M'

$Settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -DontStopOnIdleEnd -ExecutionTimeLimit (New-TimeSpan -Minutes 15) -MultipleInstances IgnoreNew

try {
    Register-ScheduledTask -TaskName 'mpv-autoupdate' `
        -Action $Action -Trigger $Trigger -Settings $Settings `
        -Description 'Daily check/update for mpv, hdr-toys, thumbfast, and animebuild (see Update-MpvEnvironment.ps1)' `
        -Force -ErrorAction Stop | Out-Null
} catch {
    Write-Error "Could not register 'mpv-autoupdate': $($_.Exception.Message)"
    exit 1
}

Write-Host "Registered. Test it immediately with:  Start-ScheduledTask -TaskName 'mpv-autoupdate'"
Write-Host "Then check the log at $PSScriptRoot\update-log.txt"
