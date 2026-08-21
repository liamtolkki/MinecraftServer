# C:\MinecraftServer\scripts\LoadBackup.ps1

param(
    [ValidateRange(0, 3600)]
    [int]$ShutdownWaitSeconds = 10,

    [ValidateRange(10, 600)]
    [int]$ServiceStopTimeoutSeconds = 120,

    [ValidateRange(10, 600)]
    [int]$ServiceStartTimeoutSeconds = 120
)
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
    )

    Start-Process `
        -FilePath "powershell.exe" `
        -ArgumentList $ArgumentList `
        -Verb RunAs

    exit
}
. "$PSScriptRoot\config.ps1"

# Change this if the NSSM Windows service has a different service name.
$ServiceName = "MinecraftServer"

$BackupRoot = Join-Path $ServerDir "backups"
$HourlyDir = Join-Path $BackupRoot "hourly"
$DailyDir = Join-Path $BackupRoot "daily"
$RestoreStagingRoot = Join-Path $BackupRoot "staging\restore"
$ShutdownScript = Join-Path $PSScriptRoot "ShutdownServer.ps1"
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

function Get-MinecraftService {
    $Service = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue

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

function Stop-MinecraftServer {
    $Service = Get-MinecraftService
    $Service.Refresh()

    if ($Service.Status -eq [System.ServiceProcess.ServiceControllerStatus]::Stopped) {
        Write-Log "Minecraft service is already stopped."
        return
    }

    if (!(Test-Path $ShutdownScript)) {
        throw "Shutdown script not found: $ShutdownScript"
    }

    Write-Log "Sending normal Minecraft shutdown command."

    & powershell.exe `
        -NoProfile `
        -ExecutionPolicy Bypass `
        -File $ShutdownScript `
        -WaitSeconds $ShutdownWaitSeconds

    if ($LASTEXITCODE -ne 0) {
        throw "ShutdownServer.ps1 returned exit code $LASTEXITCODE."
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

function Test-ExtractedBackup {
    param(
        [Parameter(Mandatory)]
        [string]$ExtractedDirectory
    )

    $FoundWorldFolders = @(
        $WorldFolders |
        Where-Object {
            Test-Path (Join-Path $ExtractedDirectory $_) -PathType Container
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
            Move-Item -Path $Source -Destination $Destination -Force
        }
    }

    foreach ($FileName in $ConfigFiles) {
        $Source = Join-Path $ServerDir $FileName

        if (Test-Path $Source) {
            $Destination = Join-Path $RollbackDirectory $FileName

            Write-Log "Moving current $FileName into rollback storage."
            Move-Item -Path $Source -Destination $Destination -Force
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

$RestoreSessionDirectory = $null
$ExtractedDirectory = $null
$RollbackDirectory = $null
$ServerWasStopped = $false
$RestoreCompleted = $false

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
    $RestoreSessionDirectory = Join-Path $RestoreStagingRoot "Restore_$RestoreTimestamp"
    $ExtractedDirectory = Join-Path $RestoreSessionDirectory "extracted"
    $RollbackDirectory = Join-Path $RestoreSessionDirectory "rollback"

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

    Stop-MinecraftServer
    $ServerWasStopped = $true

    Move-CurrentFilesToRollback -RollbackDirectory $RollbackDirectory
    Copy-RestoredFiles -ExtractedDirectory $ExtractedDirectory

    Write-Log "Backup files restored successfully."

    Start-MinecraftServer
    $ServerWasStopped = $false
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
            Restore-RollbackFiles -RollbackDirectory $RollbackDirectory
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