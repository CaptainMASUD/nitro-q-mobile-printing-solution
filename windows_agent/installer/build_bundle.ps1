param(
    [string]$Configuration = "Release"
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$agentDir = Split-Path -Parent $scriptDir
$stagingDir = Join-Path $scriptDir "staging"
$outputDir = Join-Path $scriptDir "output"

$dotnet = "C:\Users\MASUD\AppData\Local\Microsoft\dotnet\dotnet.exe"
if (-not (Test-Path $dotnet)) { $dotnet = "dotnet" }

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " UNIVERSAL PRINT - BUNDLE & INSTALLER BUILDER" -ForegroundColor Cyan
Write-Host " Configuration: $Configuration" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

# 1. Clean Staging
if (Test-Path $stagingDir) {
    Remove-Item $stagingDir -Recurse -Force | Out-Null
}
New-Item -ItemType Directory -Path (Join-Path $stagingDir "host") -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $stagingDir "agent") -Force | Out-Null
New-Item -ItemType Directory -Path $outputDir -Force | Out-Null

# 2. Publish Desktop Host (WPF)
Write-Host "`n[1/3] Publishing UniversalPrint.Host (WPF Desktop)..." -ForegroundColor Yellow
$hostProj = Join-Path $agentDir "src\UniversalPrint.Host\UniversalPrint.Host.csproj"
& $dotnet publish $hostProj -c $Configuration -o (Join-Path $stagingDir "host")
if ($LASTEXITCODE -ne 0) { throw "Host publish failed." }

# 3. Publish Windows Agent (Service)
Write-Host "`n[2/3] Publishing UniversalPrint.Agent (Service)..." -ForegroundColor Yellow
$agentProj = Join-Path $agentDir "src\UniversalPrint.Agent\UniversalPrint.Agent.csproj"
& $dotnet publish $agentProj -c $Configuration -o (Join-Path $stagingDir "agent")
if ($LASTEXITCODE -ne 0) { throw "Agent publish failed." }

# 4. Check for Inno Setup Compiler (ISCC.exe)
Write-Host "`n[3/3] Checking for Inno Setup compiler (ISCC.exe)..." -ForegroundColor Yellow
$iscc = @(
    "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
    "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
    "${env:ProgramFiles}\Inno Setup 6\ISCC.exe",
    "ISCC.exe"
) | Where-Object { Test-Path $_ -ErrorAction SilentlyContinue } | Select-Object -First 1

if ($iscc) {
    Write-Host "Found Inno Setup at: $iscc" -ForegroundColor Green
    $issFile = Join-Path $scriptDir "UniversalPrintSetup.iss"
    & $iscc $issFile
    if ($LASTEXITCODE -eq 0) {
        Write-Host "Successfully generated UniversalPrintSetup.exe in: $outputDir" -ForegroundColor Green
    }
} else {
    Write-Host "Inno Setup compiler not found in standard paths." -ForegroundColor Yellow
    Write-Host "Staged files ready for distribution or portable execution in: $stagingDir" -ForegroundColor Gray
}

Write-Host "`n==========================================================" -ForegroundColor Cyan
Write-Host " BUILD & STAGING COMPLETED SUCCESSFULLY!" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
