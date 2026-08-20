[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$pluginDirectory = $PSScriptRoot
$serverRoot = [IO.Path]::GetFullPath((Join-Path $pluginDirectory '..\..\..'))
$buildDirectory = Join-Path $pluginDirectory 'build'
$classesDirectory = Join-Path $buildDirectory 'classes'
$resourcesDirectory = Join-Path $pluginDirectory 'src\main\resources'
$sourceDirectory = Join-Path $pluginDirectory 'src\main\java'
$outputJar = Join-Path $buildDirectory 'God.jar'
$jdkBin = 'C:\Program Files\Java\jdk-26.0.1\bin'
$javac = Join-Path $jdkBin 'javac.exe'
$jar = Join-Path $jdkBin 'jar.exe'

$requiredTools = @($javac, $jar)
foreach ($tool in $requiredTools) {
    if (!(Test-Path -LiteralPath $tool -PathType Leaf)) {
        throw "Required JDK tool not found: $tool"
    }
}

$libraryPatterns = @(
    'libraries\io\papermc\paper\paper-api\*\paper-api-*.jar',
    'libraries\com\google\code\gson\gson\*\gson-*.jar',
    'libraries\net\kyori\adventure-api\*\adventure-api-*.jar',
    'libraries\net\kyori\adventure-key\*\adventure-key-*.jar',
    'libraries\net\kyori\adventure-text-serializer-plain\*\adventure-text-serializer-plain-*.jar',
    'libraries\net\kyori\examination-api\*\examination-api-*.jar',
    'libraries\net\kyori\examination-string\*\examination-string-*.jar',
    'libraries\net\md-5\bungeecord-chat\*\bungeecord-chat-*.jar'
)

$classpathEntries = foreach ($pattern in $libraryPatterns) {
    $matches = @(Get-ChildItem -Path (Join-Path $serverRoot $pattern) -File -ErrorAction SilentlyContinue)
    if ($matches.Count -eq 0) {
        throw "No build dependency matched: $pattern"
    }
    $matches | Sort-Object FullName | Select-Object -Last 1 -ExpandProperty FullName
}
$classpath = $classpathEntries -join [IO.Path]::PathSeparator
$sources = @(Get-ChildItem -LiteralPath $sourceDirectory -Recurse -Filter '*.java' -File | Select-Object -ExpandProperty FullName)
if ($sources.Count -eq 0) {
    throw 'No Java source files were found.'
}

New-Item -ItemType Directory -Path $classesDirectory -Force | Out-Null

& $javac `
    --release 25 `
    -encoding UTF-8 `
    -classpath $classpath `
    -d $classesDirectory `
    @sources
if ($LASTEXITCODE -ne 0) {
    throw 'Java compilation failed.'
}

Copy-Item -Path (Join-Path $resourcesDirectory '*') -Destination $classesDirectory -Recurse -Force
New-Item -ItemType Directory -Path $buildDirectory -Force | Out-Null
& $jar --create --file $outputJar -C $classesDirectory .
if ($LASTEXITCODE -ne 0) {
    throw 'JAR packaging failed.'
}

Write-Output $outputJar
