. "$PSScriptRoot\config.ps1"

function Invoke-Rcon {
    param(
        [Parameter(Mandatory)]
        [string]$Command
    )

    if (!(Test-Path $Mcrcon)) {
        throw "mcrcon.exe not found at $Mcrcon"
    }

    Write-Host ""
    Write-Host "Running command:"
    Write-Host $Command
    Write-Host ""

    # Force the response to remain an array, even when mcrcon returns one line.
    [string[]]$Response = @(
        & $Mcrcon `
            -H $RconHost `
            -P $RconPort `
            -p $RconPassword `
            "$Command"
    )

    if ($LASTEXITCODE -ne 0) {
        throw "RCON command failed: $Command"
    }

    return $Response
}

function Escape-MinecraftText {
    param(
        [AllowNull()]
        [object]$Text
    )

    if ($null -eq $Text) {
        return ""
    }

    # Explicitly convert the value to a string. This also protects against
    # accidentally receiving a System.Char value.
    $StringValue = [string]$Text

    # Escape backslashes first, then apostrophes.
    # This keeps SNBT-style single-quoted text components from breaking.
    return $StringValue.Replace("\", "\\").Replace("'", "\'")
}

try {
    [string[]]$ListResponse = @(Invoke-Rcon "list")

    Write-Host ""
    Write-Host "Online players:"

    foreach ($ResponseLine in $ListResponse) {
        Write-Host $ResponseLine
    }

    Write-Host ""

    # Combine all output lines before parsing.
    $PlayersLine = $ListResponse -join " "

    if ($PlayersLine -notmatch "online:\s*(.*)$") {
        throw "Could not parse player list from response: $PlayersLine"
    }

    $PlayersRaw = $Matches[1].Trim()

    if ([string]::IsNullOrWhiteSpace($PlayersRaw)) {
        Write-Host "No players are online."
        exit 0
    }

    # Force this to remain an array when only one player is online.
    [string[]]$Players = @(
        $PlayersRaw -split ",\s*" |
            ForEach-Object {
                $_.Trim()
            } |
            Where-Object {
                -not [string]::IsNullOrWhiteSpace($_)
            }
    )

    if ($Players.Count -eq 0) {
        Write-Host "No players are online."
        exit 0
    }

    for ($i = 0; $i -lt $Players.Count; $i++) {
        Write-Host "$($i + 1). $($Players[$i])"
    }

    Write-Host ""

    $Selection = Read-Host "Select player number"
    $SelectionNumber = 0

    if (-not [int]::TryParse($Selection, [ref]$SelectionNumber)) {
        throw "Invalid selection."
    }

    $Index = $SelectionNumber - 1

    if ($Index -lt 0 -or $Index -ge $Players.Count) {
        throw "Selection out of range."
    }

    [string]$Player = $Players[$Index]

    Write-Host ""
    Write-Host "Advancement type:"
    Write-Host "1. Task      - has made the advancement"
    Write-Host "2. Goal      - has reached the goal"
    Write-Host "3. Challenge - has completed the challenge"
    Write-Host ""

    $TypeSelection = Read-Host "Select advancement type number"
    $TypeSelectionNumber = 0

    if (-not [int]::TryParse($TypeSelection, [ref]$TypeSelectionNumber)) {
        throw "Invalid advancement type selection."
    }

    switch ($TypeSelectionNumber) {
        1 {
            $AdvancementType = "task"
            $Verb = " has made the advancement "
            $Color = "green"
            $Sound = "minecraft:ui.toast.in"
        }

        2 {
            $AdvancementType = "goal"
            $Verb = " has reached the goal "
            $Color = "green"
            $Sound = "minecraft:ui.toast.in"
        }

        3 {
            $AdvancementType = "challenge"
            $Verb = " has completed the challenge "
            $Color = "dark_purple"
            $Sound = "minecraft:ui.toast.challenge_complete"
        }

        default {
            throw "Advancement type selection out of range."
        }
    }

    $AchievementMessage = Read-Host "Advancement name"

    if ([string]::IsNullOrWhiteSpace($AchievementMessage)) {
        throw "Advancement name cannot be empty."
    }

    $SafePlayer = Escape-MinecraftText $Player
    $SafeVerb = Escape-MinecraftText $Verb
    $SafeMessage = Escape-MinecraftText $AchievementMessage

    # Use SNBT-style single quotes instead of normal JSON double quotes.
    # This avoids PowerShell or mcrcon stripping double quotes before
    # Minecraft receives the command.
    $TellrawJson = "[{text:'$SafePlayer',color:'white'},{text:'$SafeVerb',color:'white'},{text:'[',color:'white'},{text:'$SafeMessage',color:'$Color',hoverEvent:{action:'show_text',contents:{text:'$SafeMessage',color:'$Color'}}},{text:']',color:'white'}]"

    $TellrawCommand = "tellraw @a $TellrawJson"

    # Run the toast sound at the selected player's location.
    $SoundCommand = "execute at $Player run playsound $Sound master $Player ~ ~ ~ 1 1 1"

    [string[]]$TellrawResponse = @(Invoke-Rcon $TellrawCommand)

    Write-Host "Tellraw response:"

    foreach ($ResponseLine in $TellrawResponse) {
        Write-Host $ResponseLine
    }

    [string[]]$SoundResponse = @(Invoke-Rcon $SoundCommand)

    Write-Host "Sound response:"

    foreach ($ResponseLine in $SoundResponse) {
        Write-Host $ResponseLine
    }

    Write-Host ""
    Write-Host "Fake advancement sent:"
    Write-Host "Player: $Player"
    Write-Host "Type: $AdvancementType"
    Write-Host "Name: $AchievementMessage"
}
catch {
    Write-Host ""
    Write-Host "Failed: $($_.Exception.Message)"
    exit 1
}