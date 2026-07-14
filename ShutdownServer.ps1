# C:\MinecraftServer\scripts\ShutdownServer.ps1

param(
    [ValidateRange(0, 3600)]
    [int]$WaitSeconds = 60
)

. "$PSScriptRoot\config.ps1"

function Invoke-Rcon {
    param(
        [Parameter(Mandatory)]
        [string]$Command
    )

    if (!(Test-Path $Mcrcon)) {
        throw "mcrcon.exe not found at $Mcrcon"
    }

    $EscapedCommand = $Command.Replace('"', '\"')

    [string[]]$Response = @(
        & $Mcrcon `
            -H $RconHost `
            -P $RconPort `
            -p $RconPassword `
            $EscapedCommand
    )

    if ($LASTEXITCODE -ne 0) {
        throw "RCON command failed: $Command"
    }

    return $Response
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

    return "$Minutes minute(s) and $RemainingSeconds second(s)"
}

try {
    if ($WaitSeconds -gt 0) {
        $WaitText = Format-WaitTime -Seconds $WaitSeconds

        $WarningCommand = @"
tellraw @a [{"text":"[Server] ","color":"dark_gray"},{"text":"Server shutting down in $WaitText.","color":"gold"},{"text":" Please find a safe place to log out.","color":"gray"}]
"@

        Invoke-Rcon $WarningCommand | Out-Null
        Start-Sleep -Seconds $WaitSeconds
    }

    Invoke-Rcon 'tellraw @a [{"text":"[Server] ","color":"dark_gray"},{"text":"Saving world and shutting down now.","color":"red"}]' | Out-Null

    Invoke-Rcon "save-all flush" | Out-Null
    Start-Sleep -Seconds 2

    Invoke-Rcon "stop" | Out-Null

    Write-Host "Server shutdown command sent successfully."
}
catch {
    Write-Host "Server shutdown failed: $($_.Exception.Message)"
    exit 1
}