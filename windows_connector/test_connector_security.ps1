$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "connector_security.ps1")

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw "ASSERTION FAILED: $Message" }
}

$tokenA = New-DeviceToken
$tokenB = New-DeviceToken
Assert-True ($tokenA -match '^UPD-[A-F0-9]{64}$') "device token format"
Assert-True ($tokenA -ne $tokenB) "device tokens must be unique"

$pairingCode = New-PairingCode
Assert-True ($pairingCode -match '^\d{8}$') "pairing code must contain eight digits"

Assert-True (Test-ValidDeviceId -DeviceId 'vivo-v2424_01') "valid device id"
Assert-True (-not (Test-ValidDeviceId -DeviceId '../powershell')) "path-like device id must be rejected"
Assert-True (-not (Test-ValidDeviceId -DeviceId 'contains spaces')) "spaced device id must be rejected"

$devices = @(
    [pscustomobject]@{ id = 'phone-a'; token = 'UPD-A'; revoked = $false },
    [pscustomobject]@{ id = 'phone-b'; token = 'UPD-B'; revoked = $true }
)
Assert-True ((Get-AuthorizedDevice -Devices $devices -Token 'UPD-A').id -eq 'phone-a') "active device authenticates"
Assert-True ($null -eq (Get-AuthorizedDevice -Devices $devices -Token 'UPD-B')) "revoked device is rejected"
Assert-True ($null -eq (Get-AuthorizedDevice -Devices $devices -Token 'wrong')) "wrong token is rejected"

$queues = @(
    [pscustomobject]@{ Name = 'HP LaserJet Pro M12a'; ShareName = 'HP_M12a' },
    [pscustomobject]@{ Name = 'HP LaserJet Pro M12a Backup'; ShareName = 'HP_M12a_Backup' }
)
Assert-True ((Find-ExactPrinter -Printers $queues -Target 'HP_M12a').Name -eq 'HP LaserJet Pro M12a') "share name exact match"
Assert-True ($null -eq (Find-ExactPrinter -Printers $queues -Target 'LaserJet')) "substring must not select a queue"

Write-Output "Connector security tests passed."
