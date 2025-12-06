<#
.SYNOPSIS
Monitors Steam downloads and initiates a forced system shutdown when all downloads have completed.
.DESCRIPTION
This script monitors all Steam downloads, tracks their progress via Steam's registry and appmanifest files,
and forces a shutdown even if other users are logged in. It also shows a popup warning before shutting down.
#>

param (
    [int] $loopSleepSeconds = 60,
    [int] $shutdownDelaySeconds = 60,  # Warning delay in seconds
    [int] $noDownloadActivityThreshold = 5
)

# Registry paths to locate Steam
$STEAM_REG_PATHS = @(
    'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam',
    'HKLM:\SOFTWARE\Valve\Steam'
)
$STEAM_APPS_REG_PATH = "HKCU:\Software\Valve\Steam\Apps\*"
$STEAM_PROCESS_NAME = "steam"
$ACF_FILE_PATTERN = "appmanifest_{0}.acf"

function Get-SteamPath {
    foreach ($path in $STEAM_REG_PATHS | Where-Object {Test-Path $_}) {
        $installPath = (Get-ItemProperty -Path $path -Name "InstallPath" -ErrorAction SilentlyContinue).InstallPath
        if (Test-Path -Path $installPath) { return $installPath }
    }
    throw "No Steam installation path detected."
}

function Get-ActiveDownloads {
    return Get-ItemProperty -Path $STEAM_APPS_REG_PATH -Name "Updating" -ErrorAction SilentlyContinue | Where-Object {$_.Updating -eq 1}
}

function Confirm-DownloadComplete {
    param ([Parameter(Mandatory=$true)][string] $acfPath)
    if (!(Test-Path -Path $acfPath)) { return $false }
    $acfContent = Get-Content -Path $acfPath
    if ($acfContent) {
        $bytesToDownloadMatch = $acfContent | Select-String -Pattern "`"BytesToDownload`"\s+`"(\d+)`""
        $bytesDownloadedMatch = $acfContent | Select-String -Pattern "`"BytesDownloaded`"\s+`"(\d+)`""
        if($bytesToDownloadMatch -and $bytesDownloadedMatch) {
            $bytesToDownload = [int64] $bytesToDownloadMatch.Matches[0].Groups[1].Value
            $bytesDownloaded = [int64] $bytesDownloadedMatch.Matches[0].Groups[1].Value
            return ($bytesToDownload -eq $bytesDownloaded)
        }
    }
    return $false
}

$steamPath = Get-SteamPath
$loopState = "WaitingForSteam"
$i = 0

while ($true) {

    Clear-Host

    switch ($loopState) {

        "WaitingForSteam" {
            Write-Output "Looking for Steam process..."
            if (Get-Process $STEAM_PROCESS_NAME -ErrorAction SilentlyContinue) {
                Write-Output "Steam process detected!"
                $loopState = "WaitingForDownloads"
            } else {
                Start-Sleep -Seconds 3
            }
        }

        "WaitingForDownloads" {
            $activeDownloads = Get-ActiveDownloads
            if ($activeDownloads) {
                Write-Output "Active downloads detected!"
                $loopState = "MonitoringDownloads"
                $i = 0
            } else {
                Write-Output "Waiting for downloads to begin..."
                Start-Sleep -Seconds 3
            }
        }

        "MonitoringDownloads" {
            $activeDownloads = Get-ActiveDownloads
            $allComplete = $true

            if ($activeDownloads) {
                foreach ($download in $activeDownloads) {
                    $acfPath = Join-Path $steamPath ("steamapps\" + ($ACF_FILE_PATTERN -f $download.PSChildName))
                    if (-not (Confirm-DownloadComplete -acfPath $acfPath)) {
                        $allComplete = $false
                        break
                    }
                }
                if ($allComplete) {
                    Write-Output "All downloads appear complete."
                    $i++
                } else {
                    Write-Output "Downloads still in progress."
                    $i = 0
                }
            } else {
                Write-Output "No active downloads found."
                $i++
            }

            if ($i -ge $noDownloadActivityThreshold) {
                # Popup warning
                msg * "Steam downloads are complete. System will shut down in $shutdownDelaySeconds seconds. Save your work!"
                Start-Sleep -Seconds $shutdownDelaySeconds
                # Force shutdown
                shutdown /s /f /t 0
                break
            }

            Write-Output "Next check: ~$((Get-Date).AddSeconds($loopSleepSeconds).ToString('HH:mm:ss'))"
            Start-Sleep -Seconds $loopSleepSeconds
        }
    }
}


#powershell -ExecutionPolicy Bypass -File "C:\Users\nnamd\scripts\shutdown_after_steam.ps1"