# Requires Administrator Privileges
$ErrorActionPreference = "Stop"

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    Write-Host "Elevating to Administrator to install Windows Service and configure Firewall..." -ForegroundColor Yellow
    Start-Process powershell -Verb RunAs -Wait -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit $LASTEXITCODE
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$agentDir = Split-Path -Parent $scriptDir
$projectPath = Join-Path $agentDir "src\UniversalPrint.Agent\UniversalPrint.Agent.csproj"
$dotnet = "C:\Users\MASUD\AppData\Local\Microsoft\dotnet\dotnet.exe"
if (-not (Test-Path $dotnet)) { $dotnet = "dotnet" }

$installDir = Join-Path $env:ProgramFiles "UniversalPrintAgent"
$dataDir = Join-Path $env:ProgramData "UniversalPrintAgent"

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " UNIVERSAL PRINT - WINDOWS SERVICE INSTALLER (.NET 10)" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

# 1. Stop existing service if running
$existing = Get-Service -Name "UniversalPrintAgent" -ErrorAction SilentlyContinue
if ($existing) {
    Write-Host "Stopping existing UniversalPrintAgent service..." -ForegroundColor Yellow
    Stop-Service -Name "UniversalPrintAgent" -Force -ErrorAction SilentlyContinue
}

# 2. Publish self-contained or framework-dependent release
Write-Host "Publishing UniversalPrintAgent to $installDir..." -ForegroundColor Green
New-Item -ItemType Directory -Path $installDir -Force | Out-Null
New-Item -ItemType Directory -Path $dataDir -Force | Out-Null

& $dotnet publish "$projectPath" -c Release -o "$installDir"

# Copy SumatraPDF.exe if available
$sumatraSrc = Join-Path $agentDir "bin\SumatraPDF.exe"
if (Test-Path $sumatraSrc) {
    New-Item -ItemType Directory -Path "$installDir\bin" -Force | Out-Null
    Copy-Item $sumatraSrc "$installDir\bin\SumatraPDF.exe" -Force
}

# 3. Create or configure Windows Service
$exePath = Join-Path $installDir "UniversalPrintAgent.exe"

if (-not $existing) {
    Write-Host "Creating Windows Service 'UniversalPrintAgent'..." -ForegroundColor Green
    & sc.exe create UniversalPrintAgent binPath= "`"$exePath`" --service" start= auto DisplayName= "Universal Print Agent"
} else {
    Write-Host "Updating Windows Service binary path..." -ForegroundColor Green
    & sc.exe config UniversalPrintAgent binPath= "`"$exePath`" --service" start= auto
}

& sc.exe description UniversalPrintAgent "Local HTTPS print spooler agent and discovery service for Universal Print mobile and desktop applications."
& sc.exe failure UniversalPrintAgent reset= 86400 actions= restart/60000/restart/60000/restart/60000

# 4. Configure Firewall Rules (Scoped to LocalSubnet)
Write-Host "Configuring Windows Defender Firewall rules for LocalSubnet..." -ForegroundColor Green
netsh advfirewall firewall delete rule name="Universal Print Agent (HTTPS 9123)" | Out-Null
netsh advfirewall firewall add rule name="Universal Print Agent (HTTPS 9123)" dir=in action=allow protocol=TCP localport=9123 remoteip=LocalSubnet | Out-Null

netsh advfirewall firewall delete rule name="Universal Print Agent (UDP Discovery 9124)" | Out-Null
netsh advfirewall firewall add rule name="Universal Print Agent (UDP Discovery 9124)" dir=in action=allow protocol=UDP localport=9124 remoteip=LocalSubnet | Out-Null

# 5. Start Service
Write-Host "Starting UniversalPrintAgent service..." -ForegroundColor Green
Start-Service -Name "UniversalPrintAgent"

$svc = Get-Service -Name "UniversalPrintAgent"
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " Status: $($svc.Status) (Startup: $($svc.StartType))" -ForegroundColor Green
Write-Host " Service Installed Successfully!" -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Cyan
