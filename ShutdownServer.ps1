# C:\MinecraftServer\scripts\LoadBackup.ps1

param(
    [ValidateRange(0, 3600)]
    [int]$ShutdownWaitSeconds = 30,

    [ValidateRange(10, 600)]
    [int]$ServiceStopTimeoutSeconds = 120,

    [ValidateRange(10, 600)]
    [int]$ServiceStartTimeoutSeconds = 120,

    [ValidateRange(10, 600)]
    [int]$RconStartTimeoutSeconds = 120
)

# --------------------------------------------------------------------------
# Administrator elevation
# --------------------------------------------------------------------------

$CurrentIdentity =
    [Security.Principal.WindowsIdentity]::GetCurrent()

$CurrentPrincipal =
    [Security.Principal.WindowsPrincipal]::new($CurrentIdentity)

$IsAdministrator =
    $CurrentPrincipal.IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )

if (!$IsAdministrator) {
    Write-Host "Administrator access is required to restore a backup."
    Write-Host "Opening an elevated PowerShell window."

    $ArgumentList = @(
        "-NoProfile"
        "-ExecutionPolicy"
        "Bypass"
        "-File"
        "`"$PSCommandPath`""
        "-ShutdownWaitSeconds"
        $ShutdownWaitSeconds
        "-ServiceStopTimeoutSeconds"
        $ServiceStopTimeoutSeconds
        "-ServiceStartTimeoutSeconds"
        $ServiceStartTimeoutSeconds
        "-RconStartTimeoutSeconds"
        $RconStartTimeoutSeconds
    )

    try {
        Start-Process `
            -FilePath "powershell.exe" `
            -ArgumentList $ArgumentList `
            -Verb RunAs `
            -ErrorAction Stop
    }
    catch {
        Write-Host "Unable to request administrator access."
        Write-Host $_.Exception.Message
        exit 1
    }

    exit 0
}

. "$PSScriptRoot\config.ps1"

# --------------------------------------------------------------------------
# Paths and restore configuration
# --------------------------------------------------------------------------

$ServiceName = "MinecraftServer"

$BackupRoot = Join-Path $ServerDir "backups"
$HourlyDir = Join-Path $BackupRoot "hourly"
$DailyDir = Join-Path $BackupRoot "daily"
$RestoreStagingRoot = Join-Path $BackupRoot "staging\restore"
$LogDir = Join-Path $ServerDir "logs"
$LogFile = Join-Path $LogDir "restore.log"

$WorldFolders = @(
    "world",
    "world_nether",
    "world_the_end"
)

$ConfigFiles = @(
    "server.properties",
    "bukkit.yml",
    "spigot.yml",
    "paper-global.yml",
    "paper-world-defaults.yml"
)

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
New-Item -ItemType Directory -Force -Path $RestoreStagingRoot | Out-Null

# --------------------------------------------------------------------------
# Logging
# --------------------------------------------------------------------------

function Write-Log {
    param(
        [Parameter(Mandatory)]
        [string]$Message
    )

    $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $Line = "$Timestamp  $Message"

    Write-Host $Line
    $Line | Out-File -FilePath $LogFile -Append -Encoding utf8
}

# --------------------------------------------------------------------------
# RCON communication
# --------------------------------------------------------------------------

function Invoke-Rcon {
    param(
        [Parameter(Mandatory)]
        [string]$Command,

        [switch]$IgnoreFailure
    )

    if (!(Test-Path $Mcrcon -PathType Leaf)) {
        if ($IgnoreFailure) {
            return $false
        }

        throw "mcrcon.exe was not found at: $Mcrcon"
    }

    $EscapedCommand = $Command.Replace('"', '\"')

    try {
        [string[]]$Response = @(
            & $Mcrcon `
                -H $RconHost `
                -P $RconPort `
                -p $RconPassword `
                $EscapedCommand 2>&1
        )

        if ($LASTEXITCODE -ne 0) {
            if ($IgnoreFailure) {
                return $false
            }

            $ResponseText = $Response -join [Environment]::NewLine

            throw "RCON command failed: $Command`n$ResponseText"
        }

        return $true
    }
    catch {
        if ($IgnoreFailure) {
            return $false
        }

        throw
    }
}

function Test-RconConnection {
    return Invoke-Rcon `
        -Command "list" `
        -IgnoreFailure
}

function Wait-ForRconConnection {
    param(
        [Parameter(Mandatory)]
        [int]$TimeoutSeconds
    )

    Write-Log "Waiting for the Minecraft RCON interface to become available."

    $Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    while ($Stopwatch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        if (Test-RconConnection) {
            Write-Log "Minecraft RCON interface is available."
            return
        }

        Start-Sleep -Seconds 2
    }

    throw "Minecraft started, but RCON did not become available within $TimeoutSeconds seconds."
}

function Send-RestoreMessage {
    param(
        [Parameter(Mandatory)]
        [string]$Message,

        [ValidateSet(
            "black",
            "dark_blue",
            "dark_green",
            "dark_aqua",
            "dark_red",
            "dark_purple",
            "gold",
            "gray",
            "dark_gray",
            "blue",
            "green",
            "aqua",
            "red",
            "light_purple",
            "yellow",
            "white"
        )]
        [string]$Color = "gray",

        [switch]$Bold,

        [switch]$IgnoreFailure
    )

    $BoldJson = $Bold.IsPresent.ToString().ToLowerInvariant()

    $Command = @"
tellraw @a [{"text":"[Backup Restore] ","color":"dark_aqua","bold":true},{"text":"$Message","color":"$Color","bold":$BoldJson}]
"@

    if ($IgnoreFailure) {
        Invoke-Rcon `
            -Command $Command `
            -IgnoreFailure |
            Out-Null

        return
    }

    Invoke-Rcon -Command $Command | Out-Null
}

function Send-RestoreTitle {
    param(
        [Parameter(Mandatory)]
        [string]$Title,

        [Parameter(Mandatory)]
        [string]$Subtitle,

        [string]$TitleColor = "gold",

        [string]$SubtitleColor = "gray",

        [ValidateRange(0, 200)]
        [int]$FadeInTicks = 10,

        [ValidateRange(1, 1200)]
        [int]$StayTicks = 80,

        [ValidateRange(0, 200)]
        [int]$FadeOutTicks = 20,

        [switch]$IgnoreFailure
    )

    $Commands = @(
        "title @a times $FadeInTicks $StayTicks $FadeOutTicks"
        "title @a title {`"text`":`"$Title`",`"color`":`"$TitleColor`",`"bold`":true}"
        "title @a subtitle {`"text`":`"$Subtitle`",`"color`":`"$SubtitleColor`"}"
    )

    foreach ($Command in $Commands) {
        if ($IgnoreFailure) {
            Invoke-Rcon `
                -Command $Command `
                -IgnoreFailure |
                Out-Null
        }
        else {
            Invoke-Rcon -Command $Command | Out-Null
        }
    }
}

function Format-WaitTime {
    param(
        [Parameter(Mandatory)]
        [int]$Seconds
    )

    if ($Seconds -eq 0) {
        return "now"
    }

    if ($Seconds -eq 1) {
        return "1 second"
    }

    if ($Seconds -lt 60) {
        return "$Seconds seconds"
    }

    if (($Seconds % 60) -eq 0) {
        $Minutes = [int]($Seconds / 60)

        if ($Minutes -eq 1) {
            return "1 minute"
        }

        return "$Minutes minutes"
    }

    $Minutes = [math]::Floor($Seconds / 60)
    $RemainingSeconds = $Seconds % 60

    if ($Minutes -eq 1) {
        return "1 minute and $RemainingSeconds seconds"
    }

    return "$Minutes minutes and $RemainingSeconds seconds"
}

function Start-RestoreCountdown {
    param(
        [Parameter(Mandatory)]
        [int]$WaitSeconds
    )

    if ($WaitSeconds -le 0) {
        return
    }

    $WaitText = Format-WaitTime -Seconds $WaitSeconds

    Send-RestoreTitle `
        -Title "Backup Restore Scheduled" `
        -Subtitle "The server will restart in $WaitText." `
        -TitleColor "gold" `
        -SubtitleColor "yellow" `
        -StayTicks 100

    Send-RestoreMessage `
        -Message "An administrator has started an official backup restore operation." `
        -Color "gold" `
        -Bold

    Send-RestoreMessage `
        -Message "The server will restart in $WaitText. Please finish what you are doing and move to a safe location." `
        -Color "yellow"

    $RemainingSeconds = $WaitSeconds

    while ($RemainingSeconds -gt 0) {
        $NextDelay = 0

        if ($RemainingSeconds -gt 60) {
            $NextDelay = $RemainingSeconds - 60
        }
        elseif ($RemainingSeconds -gt 30) {
            $NextDelay = $RemainingSeconds - 30
        }
        elseif ($RemainingSeconds -gt 10) {
            $NextDelay = $RemainingSeconds - 10
        }
        elseif ($RemainingSeconds -gt 5) {
            $NextDelay = $RemainingSeconds - 5
        }
        else {
            $NextDelay = 1
        }

        Start-Sleep -Seconds $NextDelay
        $RemainingSeconds -= $NextDelay

        if ($RemainingSeconds -le 0) {
            break
        }

        $RemainingText = Format-WaitTime -Seconds $RemainingSeconds

        if ($RemainingSeconds -le 5) {
            Send-RestoreTitle `
                -Title "Restore in $RemainingSeconds" `
                -Subtitle "The server is about to restart." `
                -TitleColor "red" `
                -SubtitleColor "yellow" `
                -FadeInTicks 0 `
                -StayTicks 20 `
                -FadeOutTicks 0
        }

        Send-RestoreMessage `
            -Message "Backup restore begins in $RemainingText." `
            -Color $(if ($RemainingSeconds -le 10) { "red" } else { "yellow" }) `
            -Bold:$($RemainingSeconds -le 10)
    }
}

function Send-RestoreCompletionMessage {
    param(
        [Parameter(Mandatory)]
        [string]$BackupName
    )

    Send-RestoreTitle `
        -Title "Restore Complete" `
        -Subtitle "The server is online and ready." `
        -TitleColor "green" `
        -SubtitleColor "gray" `
        -StayTicks 100

    Send-RestoreMessage `
        -Message "The backup restore completed successfully." `
        -Color "green" `
        -Bold

    Send-RestoreMessage `
        -Message "Restored backup: $BackupName" `
        -Color "gray"

    Send-RestoreMessage `
        -Message "Normal server operation has resumed." `
        -Color "aqua"
}

# --------------------------------------------------------------------------
# Windows service management
# --------------------------------------------------------------------------

function Get-MinecraftService {
    $Service = Get-Service `
        -Name $ServiceName `
        -ErrorAction SilentlyContinue

    if ($null -eq $Service) {
        throw "Windows service '$ServiceName' was not found. Update `$ServiceName near the top of this script."
    }

    return $Service
}

function Wait-ForServiceStatus {
    param(
        [Parameter(Mandatory)]
        [ValidateSet("Running", "Stopped")]
        [string]$DesiredStatus,

        [Parameter(Mandatory)]
        [int]$TimeoutSeconds
    )

    $Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    while ($Stopwatch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        $Service = Get-MinecraftService
        $Service.Refresh()

        if ($Service.Status.ToString() -eq $DesiredStatus) {
            return
        }

        Start-Sleep -Seconds 1
    }

    $CurrentService = Get-MinecraftService

    throw "Service '$ServiceName' did not reach status '$DesiredStatus' within $TimeoutSeconds seconds. Current status: $($CurrentService.Status)"
}

function Stop-MinecraftServerForRestore {
    $Service = Get-MinecraftService
    $Service.Refresh()

    if ($Service.Status -eq [System.ServiceProcess.ServiceControllerStatus]::Stopped) {
        Write-Log "Minecraft service is already stopped."
        return
    }

    Write-Log "Sending backup restore notices through RCON."

    if (Test-RconConnection) {
        Start-RestoreCountdown -WaitSeconds $ShutdownWaitSeconds

        Send-RestoreTitle `
            -Title "Restoring Backup" `
            -Subtitle "Saving the world and restarting the server." `
            -TitleColor "red" `
            -SubtitleColor "gold" `
            -FadeInTicks 0 `
            -StayTicks 60 `
            -FadeOutTicks 10

        Send-RestoreMessage `
            -Message "The restore operation is beginning now. Saving all server data." `
            -Color "red" `
            -Bold

        Write-Log "Saving Minecraft world data."

        Invoke-Rcon "save-all flush" | Out-Null
        Start-Sleep -Seconds 2

        Send-RestoreMessage `
            -Message "World save completed. The server is shutting down for restoration." `
            -Color "gold"

        Start-Sleep -Seconds 2

        Write-Log "Sending Minecraft stop command."

        Invoke-Rcon "stop" | Out-Null
    }
    else {
        Write-Log "RCON is unavailable. Requesting service stop through Windows."

        Stop-Service `
            -Name $ServiceName `
            -Force `
            -ErrorAction Stop
    }

    Write-Log "Waiting for Windows service '$ServiceName' to stop."

    try {
        Wait-ForServiceStatus `
            -DesiredStatus "Stopped" `
            -TimeoutSeconds $ServiceStopTimeoutSeconds
    }
    catch {
        Write-Log "Normal shutdown did not stop the service in time. Requesting service stop through Windows."

        Stop-Service `
            -Name $ServiceName `
            -Force `
            -ErrorAction Stop

        Wait-ForServiceStatus `
            -DesiredStatus "Stopped" `
            -TimeoutSeconds 30
    }

    Write-Log "Minecraft service has stopped."
}

function Start-MinecraftServer {
    $Service = Get-MinecraftService
    $Service.Refresh()

    if ($Service.Status -eq [System.ServiceProcess.ServiceControllerStatus]::Running) {
        Write-Log "Minecraft service is already running."
        return
    }

    Write-Log "Starting Windows service '$ServiceName'."

    Start-Service `
        -Name $ServiceName `
        -ErrorAction Stop

    Wait-ForServiceStatus `
        -DesiredStatus "Running" `
        -TimeoutSeconds $ServiceStartTimeoutSeconds

    Write-Log "Minecraft service is running."
}

# --------------------------------------------------------------------------
# Backup selection
# --------------------------------------------------------------------------

function Get-BackupFiles {
    param(
        [Parameter(Mandatory)]
        [string]$Directory
    )

    if (!(Test-Path $Directory)) {
        return @()
    }

    return @(
        Get-ChildItem `
            -Path $Directory `
            -Filter "*.zip" `
            -File `
            -ErrorAction Stop |
        Sort-Object LastWriteTime -Descending
    )
}

function Select-BackupType {
    while ($true) {
        Write-Host ""
        Write-Host "Backup type:"
        Write-Host "1. Hourly"
        Write-Host "2. Daily"
        Write-Host "Q. Quit"
        Write-Host ""

        $Selection = Read-Host "Select backup type"

        switch ($Selection.Trim().ToUpperInvariant()) {
            "1" {
                return @{
                    Name = "Hourly"
                    Directory = $HourlyDir
                }
            }

            "2" {
                return @{
                    Name = "Daily"
                    Directory = $DailyDir
                }
            }

            "Q" {
                return $null
            }

            default {
                Write-Host "Invalid selection."
            }
        }
    }
}

function Select-BackupFile {
    param(
        [Parameter(Mandatory)]
        [System.IO.FileInfo[]]$BackupFiles,

        [Parameter(Mandatory)]
        [string]$BackupTypeName
    )

    Write-Host ""
    Write-Host "$BackupTypeName backups:"
    Write-Host ""

    for ($Index = 0; $Index -lt $BackupFiles.Count; $Index++) {
        $Backup = $BackupFiles[$Index]
        $SizeGB = [math]::Round($Backup.Length / 1GB, 2)
        $DateText = $Backup.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")

        Write-Host "$($Index + 1). $($Backup.Name)"
        Write-Host "   Created: $DateText"
        Write-Host "   Size:    $SizeGB GB"
    }

    Write-Host ""
    Write-Host "Q. Quit"
    Write-Host ""

    while ($true) {
        $Selection = Read-Host "Select backup number"

        if ($Selection.Trim().ToUpperInvariant() -eq "Q") {
            return $null
        }

        $SelectionNumber = 0

        if (
            [int]::TryParse($Selection, [ref]$SelectionNumber) -and
            $SelectionNumber -ge 1 -and
            $SelectionNumber -le $BackupFiles.Count
        ) {
            return $BackupFiles[$SelectionNumber - 1]
        }

        Write-Host "Invalid selection."
    }
}

function Confirm-Restore {
    param(
        [Parameter(Mandatory)]
        [System.IO.FileInfo]$BackupFile
    )

    Write-Host ""
    Write-Host "WARNING"
    Write-Host "This will stop the Minecraft server and replace the current world"
    Write-Host "with the contents of:"
    Write-Host ""
    Write-Host $BackupFile.FullName
    Write-Host ""
    Write-Host "The current files will temporarily be kept for rollback."
    Write-Host ""

    $Confirmation = Read-Host "Type RESTORE to continue"

    return $Confirmation -ceq "RESTORE"
}

# --------------------------------------------------------------------------
# Backup validation
# --------------------------------------------------------------------------

function Test-ExtractedBackup {
    param(
        [Parameter(Mandatory)]
        [string]$ExtractedDirectory
    )

    $FoundWorldFolders = @(
        $WorldFolders |
        Where-Object {
            Test-Path `
                -Path (Join-Path $ExtractedDirectory $_) `
                -PathType Container
        }
    )

    if ($FoundWorldFolders.Count -eq 0) {
        throw "The selected ZIP does not contain any recognized Minecraft world folders."
    }

    $PrimaryWorld = Join-Path $ExtractedDirectory "world"

    if (!(Test-Path $PrimaryWorld -PathType Container)) {
        throw "The selected ZIP does not contain the required 'world' folder."
    }

    $LevelDat = Join-Path $PrimaryWorld "level.dat"

    if (!(Test-Path $LevelDat -PathType Leaf)) {
        throw "The selected backup does not contain world\level.dat."
    }
}

# --------------------------------------------------------------------------
# Restore and rollback operations
# --------------------------------------------------------------------------

function Move-CurrentFilesToRollback {
    param(
        [Parameter(Mandatory)]
        [string]$RollbackDirectory
    )

    New-Item `
        -ItemType Directory `
        -Force `
        -Path $RollbackDirectory |
        Out-Null

    foreach ($FolderName in $WorldFolders) {
        $Source = Join-Path $ServerDir $FolderName

        if (Test-Path $Source) {
            $Destination = Join-Path $RollbackDirectory $FolderName

            Write-Log "Moving current $FolderName into rollback storage."

            Move-Item `
                -Path $Source `
                -Destination $Destination `
                -Force `
                -ErrorAction Stop
        }
    }

    foreach ($FileName in $ConfigFiles) {
        $Source = Join-Path $ServerDir $FileName

        if (Test-Path $Source) {
            $Destination = Join-Path $RollbackDirectory $FileName

            Write-Log "Moving current $FileName into rollback storage."

            Move-Item `
                -Path $Source `
                -Destination $Destination `
                -Force `
                -ErrorAction Stop
        }
    }
}

function Copy-RestoredFiles {
    param(
        [Parameter(Mandatory)]
        [string]$ExtractedDirectory
    )

    foreach ($FolderName in $WorldFolders) {
        $Source = Join-Path $ExtractedDirectory $FolderName

        if (!(Test-Path $Source -PathType Container)) {
            Write-Log "Backup does not contain $FolderName. Skipping it."
            continue
        }

        $Destination = Join-Path $ServerDir $FolderName

        Write-Log "Restoring $FolderName."

        Copy-Item `
            -Path $Source `
            -Destination $Destination `
            -Recurse `
            -Force `
            -ErrorAction Stop
    }

    foreach ($FileName in $ConfigFiles) {
        $Source = Join-Path $ExtractedDirectory $FileName

        if (!(Test-Path $Source -PathType Leaf)) {
            continue
        }

        $Destination = Join-Path $ServerDir $FileName

        Write-Log "Restoring $FileName."

        Copy-Item `
            -Path $Source `
            -Destination $Destination `
            -Force `
            -ErrorAction Stop
    }
}

function Remove-RestoredFiles {
    foreach ($FolderName in $WorldFolders) {
        $Path = Join-Path $ServerDir $FolderName

        if (Test-Path $Path) {
            Remove-Item `
                -Path $Path `
                -Recurse `
                -Force `
                -ErrorAction Stop
        }
    }

    foreach ($FileName in $ConfigFiles) {
        $Path = Join-Path $ServerDir $FileName

        if (Test-Path $Path) {
            Remove-Item `
                -Path $Path `
                -Force `
                -ErrorAction Stop
        }
    }
}

function Restore-RollbackFiles {
    param(
        [Parameter(Mandatory)]
        [string]$RollbackDirectory
    )

    Write-Log "Restoring previous server files from rollback storage."

    Remove-RestoredFiles

    foreach ($FolderName in $WorldFolders) {
        $Source = Join-Path $RollbackDirectory $FolderName

        if (Test-Path $Source) {
            $Destination = Join-Path $ServerDir $FolderName

            Move-Item `
                -Path $Source `
                -Destination $Destination `
                -Force `
                -ErrorAction Stop
        }
    }

    foreach ($FileName in $ConfigFiles) {
        $Source = Join-Path $RollbackDirectory $FileName

        if (Test-Path $Source) {
            $Destination = Join-Path $ServerDir $FileName

            Move-Item `
                -Path $Source `
                -Destination $Destination `
                -Force `
                -ErrorAction Stop
        }
    }

    Write-Log "Previous server files restored."
}

# --------------------------------------------------------------------------
# Main restore operation
# --------------------------------------------------------------------------

$RestoreSessionDirectory = $null
$ExtractedDirectory = $null
$RollbackDirectory = $null
$ServerWasStopped = $false
$RestoreCompleted = $false
$RollbackCompleted = $false
$SelectedBackup = $null

try {
    $BackupType = Select-BackupType

    if ($null -eq $BackupType) {
        Write-Host "Restore cancelled."
        exit 0
    }

    [System.IO.FileInfo[]]$BackupFiles = @(
        Get-BackupFiles -Directory $BackupType.Directory
    )

    if ($BackupFiles.Count -eq 0) {
        throw "No ZIP backups were found in $($BackupType.Directory)"
    }

    $SelectedBackup = Select-BackupFile `
        -BackupFiles $BackupFiles `
        -BackupTypeName $BackupType.Name

    if ($null -eq $SelectedBackup) {
        Write-Host "Restore cancelled."
        exit 0
    }

    if (!(Confirm-Restore -BackupFile $SelectedBackup)) {
        Write-Host "Restore cancelled."
        exit 0
    }

    $RestoreTimestamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
    $RestoreSessionDirectory =
        Join-Path $RestoreStagingRoot "Restore_$RestoreTimestamp"

    $ExtractedDirectory =
        Join-Path $RestoreSessionDirectory "extracted"

    $RollbackDirectory =
        Join-Path $RestoreSessionDirectory "rollback"

    New-Item `
        -ItemType Directory `
        -Force `
        -Path $ExtractedDirectory |
        Out-Null

    Write-Log "Selected backup: $($SelectedBackup.FullName)"
    Write-Log "Extracting backup before stopping the server."

    Expand-Archive `
        -Path $SelectedBackup.FullName `
        -DestinationPath $ExtractedDirectory `
        -Force `
        -ErrorAction Stop

    Test-ExtractedBackup -ExtractedDirectory $ExtractedDirectory

    Write-Log "Backup structure validated."

    Stop-MinecraftServerForRestore
    $ServerWasStopped = $true

    Move-CurrentFilesToRollback `
        -RollbackDirectory $RollbackDirectory

    Copy-RestoredFiles `
        -ExtractedDirectory $ExtractedDirectory

    Write-Log "Backup files restored successfully."

    Start-MinecraftServer
    $ServerWasStopped = $false

    Wait-ForRconConnection `
        -TimeoutSeconds $RconStartTimeoutSeconds

    Send-RestoreCompletionMessage `
        -BackupName $SelectedBackup.BaseName

    $RestoreCompleted = $true

    Write-Log "Restore completed successfully."

    Write-Host ""
    Write-Host "Backup loaded successfully:"
    Write-Host $SelectedBackup.FullName
}
catch {
    Write-Log "RESTORE FAILED: $($_.Exception.Message)"

    if (
        $ServerWasStopped -and
        $null -ne $RollbackDirectory -and
        (Test-Path $RollbackDirectory)
    ) {
        try {
            Write-Log "Attempting automatic rollback."

            Restore-RollbackFiles `
                -RollbackDirectory $RollbackDirectory

            $RollbackCompleted = $true

            Write-Log "Automatic rollback completed."
        }
        catch {
            Write-Log "ROLLBACK FAILED: $($_.Exception.Message)"
            Write-Log "Rollback files may still exist at: $RollbackDirectory"
        }
    }

    if ($ServerWasStopped) {
        try {
            Start-MinecraftServer
            $ServerWasStopped = $false

            Wait-ForRconConnection `
                -TimeoutSeconds $RconStartTimeoutSeconds

            if ($RollbackCompleted) {
                Send-RestoreTitle `
                    -Title "Restore Cancelled" `
                    -Subtitle "The previous server state was recovered." `
                    -TitleColor "red" `
                    -SubtitleColor "yellow" `
                    -StayTicks 100 `
                    -IgnoreFailure

                Send-RestoreMessage `
                    -Message "The backup restore could not be completed." `
                    -Color "red" `
                    -Bold `
                    -IgnoreFailure

                Send-RestoreMessage `
                    -Message "The previous server state was restored automatically. Normal operation has resumed." `
                    -Color "yellow" `
                    -IgnoreFailure
            }
        }
        catch {
            Write-Log "Failed to restart the Minecraft service: $($_.Exception.Message)"
        }
    }

    Write-Host ""
    Write-Host "Restore failed. Check:"
    Write-Host $LogFile
    exit 1
}
finally {
    if (
        $RestoreCompleted -and
        $null -ne $RestoreSessionDirectory -and
        (Test-Path $RestoreSessionDirectory)
    ) {
        try {
            Remove-Item `
                -Path $RestoreSessionDirectory `
                -Recurse `
                -Force `
                -ErrorAction Stop

            Write-Log "Cleaned restore staging directory."
        }
        catch {
            Write-Log "Could not clean restore staging directory: $($_.Exception.Message)"
        }
    }
}