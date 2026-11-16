param(
    [int]$Port = 9123,
    [int]$DiscoveryPort = 9124,
    [string]$DataDir = "",
    [switch]$Build
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$agentDir = Split-Path -Parent $scriptDir
$projectPath = Join-Path $agentDir "src\UniversalPrint.Agent\UniversalPrint.Agent.csproj"
$dotnet = "C:\Users\MASUD\AppData\Local\Microsoft\dotnet\dotnet.exe"

if (-not (Test-Path $dotnet)) {
    $dotnet = "dotnet"
}

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " STARTING UNIVERSAL PRINT WINDOWS AGENT (.NET 10 LTS)" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

$arguments = @("run", "--project", "`"$projectPath`"", "--", "--port", $Port, "--discovery-port", $DiscoveryPort)
if ($DataDir) {
    $arguments += @("--data-dir", "`"$DataDir`"")
}

& $dotnet @arguments
