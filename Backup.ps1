# C:\MinecraftServer\scripts\Backup.ps1

. "$PSScriptRoot\config.ps1"

$BackupRoot = "$ServerDir\backups"
$HourlyDir = "$BackupRoot\hourly"
$StagingRoot = "$BackupRoot\staging"

# OneDrive daily backups
# NOTE:
# If this script runs from Task Scheduler as SYSTEM, $env:USERPROFILE will NOT be your user profile.
# In that case, use an explicit path instead, like:
# $DailyDir = "C:\Users\ltolkkinen\OneDrive\MinecraftDailyBackups"
$DailyDir = "$env:USERPROFILE\OneDrive\MinecraftDailyBackups"

$LogDir = "$ServerDir\logs"

$KeepHourly = 20
$KeepDaily = 5

# Backups created at/after this hour become that day's daily backup.
# Before this hour, the script may create a catch-up backup for yesterday if it is missing.
$DailyBackupHour = 21

$Timestamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"

$HourlyZip = "$HourlyDir\Minecraft_hourly_$Timestamp.zip"
$StagingDir = "$StagingRoot\Minecraft_$Timestamp"
$LogFile = "$LogDir\backup.log"

New-Item -ItemType Directory -Force -Path $HourlyDir | Out-Null
New-Item -ItemType Directory -Force -Path $DailyDir | Out-Null
New-Item -ItemType Directory -Force -Path $StagingRoot | Out-Null
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

function Log($Message) {
    $Now = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "$Now  $Message" | Tee-Object -FilePath $LogFile -Append
}

function Invoke-Rcon($Command) {
    if (!(Test-Path $Mcrcon)) {
        throw "mcrcon.exe not found at $Mcrcon"
    }

    $EscapedCommand = $Command.Replace('"', '\"')

    & $Mcrcon `
        -H $RconHost `
        -P $RconPort `
        -p $RconPassword `
        $EscapedCommand | Out-Null

    if ($LASTEXITCODE -ne 0) {
        throw "RCON command failed: $Command"
    }
}

function Copy-WorldFolder($Source, $Destination) {
    if (!(Test-Path $Source)) {
        Log "Skipping missing folder: $Source"
        return
    }

    Log "Copying $Source to staging."

    robocopy $Source $Destination /E /R:2 /W:1 /XF session.lock | Out-Null

    if ($LASTEXITCODE -gt 7) {
        throw "Robocopy failed for $Source. Exit code: $LASTEXITCODE"
    }
}

function Update-DailyBackup($HourlyZipPath) {
    $Now = Get-Date

    if ($Now.Hour -ge $DailyBackupHour) {
        $TargetDate = $Now.Date
        $Reason = "current backup is at or after daily backup hour"
        $ShouldWriteDaily = $true
    }
    else {
        $TargetDate = $Now.Date.AddDays(-1)
        $Reason = "catch-up check for yesterday because current hour $($Now.Hour) is before $DailyBackupHour"

        $ExistingYesterdayDailyZip = Join-Path $DailyDir ("Minecraft_daily_{0}.zip" -f $TargetDate.ToString("yyyy-MM-dd"))

        if (Test-Path $ExistingYesterdayDailyZip) {
            Log "Skipping daily OneDrive backup. Yesterday's daily already exists: $ExistingYesterdayDailyZip"
            return
        }

        $ShouldWriteDaily = $true
    }

    if ($ShouldWriteDaily) {
        $DayStamp = $TargetDate.ToString("yyyy-MM-dd")
        $DailyZip = Join-Path $DailyDir "Minecraft_daily_$DayStamp.zip"

        Log "Updating OneDrive daily backup: $DailyZip"
        Log "Daily backup reason: $Reason"

        Copy-Item `
            -Path $HourlyZipPath `
            -Destination $DailyZip `
            -Force

        $DailySizeMB = [math]::Round((Get-Item $DailyZip).Length / 1MB, 2)
        Log "OneDrive daily backup updated. Size: $DailySizeMB MB"
    }
}

$SaveWasDisabled = $false

try {
    Log "Starting backup."

    if (Test-Path $StagingDir) {
        Remove-Item $StagingDir -Recurse -Force
    }

    New-Item -ItemType Directory -Force -Path $StagingDir | Out-Null

    Invoke-Rcon 'say §6[Server] Creating backup... You may notice a brief pause.'
    Invoke-Rcon "save-off"
    $SaveWasDisabled = $true

    Invoke-Rcon "save-all flush"
    Start-Sleep -Seconds 2

    Copy-WorldFolder "$ServerDir\world" "$StagingDir\world"
    Copy-WorldFolder "$ServerDir\world_nether" "$StagingDir\world_nether"
    Copy-WorldFolder "$ServerDir\world_the_end" "$StagingDir\world_the_end"

    $ConfigFiles = @(
        "server.properties",
        "bukkit.yml",
        "spigot.yml",
        "paper-global.yml",
        "paper-world-defaults.yml"
    )

    foreach ($File in $ConfigFiles) {
        $Source = "$ServerDir\$File"
        if (Test-Path $Source) {
            Copy-Item $Source "$StagingDir\$File" -Force
        }
    }

    Invoke-Rcon "save-on"
    $SaveWasDisabled = $false
    Log "Minecraft saving re-enabled after staging copy."

    Log "Creating hourly backup: $HourlyZip"

    Compress-Archive `
        -Path "$StagingDir\*" `
        -DestinationPath $HourlyZip `
        -CompressionLevel Optimal `
        -Force

    $HourlySizeMB = [math]::Round((Get-Item $HourlyZip).Length / 1MB, 2)
    Log "Hourly backup created. Size: $HourlySizeMB MB"

    Update-DailyBackup $HourlyZip

    Get-ChildItem $HourlyDir -Filter "*.zip" |
        Sort-Object LastWriteTime -Descending |
        Select-Object -Skip $KeepHourly |
        ForEach-Object {
            Log "Deleting old hourly backup: $($_.Name)"
            Remove-Item $_.FullName -Force
        }

    Get-ChildItem $DailyDir -Filter "*.zip" |
        Sort-Object LastWriteTime -Descending |
        Select-Object -Skip $KeepDaily |
        ForEach-Object {
            Log "Deleting old OneDrive daily backup: $($_.Name)"
            Remove-Item $_.FullName -Force
        }

    Log "Backup complete."
    Invoke-Rcon 'say §a[Server] Backup complete.'
}
catch {
    Log "BACKUP FAILED: $($_.Exception.Message)"

    try {
        Invoke-Rcon 'say §c[Server] Backup failed. Check backup.log.'
    }
    catch {
        Log "Could not notify server of backup failure: $($_.Exception.Message)"
    }

    exit 1
}
finally {
    if ($SaveWasDisabled) {
        try {
            Invoke-Rcon "save-on"
            Log "Minecraft saving re-enabled."
        }
        catch {
            Log "CRITICAL: Failed to re-enable Minecraft saving: $($_.Exception.Message)"
        }
    }

    if (Test-Path $StagingDir) {
        Remove-Item $StagingDir -Recurse -Force
        Log "Cleaned staging directory."
    }
}