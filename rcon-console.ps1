# C:\MinecraftServer\scripts\rcon-console.ps1

. "$PSScriptRoot\config.ps1"

if (!(Test-Path $Mcrcon)) {
    Write-Host "mcrcon.exe not found at: $Mcrcon" -ForegroundColor Red
    exit 1
}

Write-Host "Minecraft RCON Console"
Write-Host "Type commands without slash. Example: list"
Write-Host "Type exit to quit."
Write-Host ""

while ($true) {
    $Command = Read-Host "rcon"

    if ([string]::IsNullOrWhiteSpace($Command)) {
        continue
    }

    if ($Command -eq "exit" -or $Command -eq "quit") {
        break
    }

    if ($Command.StartsWith("/")) {
        $Command = $Command.Substring(1)
    }

    $EscapedCommand = $Command.Replace('"', '\"')

$Response = & $Mcrcon `
    -H $RconHost `
    -P $RconPort `
    -p $RconPassword `
    $EscapedCommand

    if ($LASTEXITCODE -ne 0) {
        Write-Host "Command failed." -ForegroundColor Red
    }
    elseif ($Response) {
        Write-Host $Response
    }
    else {
        Write-Host "(no response)"
    }

    Write-Host ""
}