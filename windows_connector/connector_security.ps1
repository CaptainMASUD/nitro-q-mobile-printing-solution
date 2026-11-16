function New-CryptographicBytes {
    param([int]$Count)
    $bytes = New-Object byte[] $Count
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    return $bytes
}

function New-DeviceToken {
    $bytes = New-CryptographicBytes -Count 32
    $hex = ($bytes | ForEach-Object { $_.ToString("X2") }) -join ""
    return "UPD-$hex"
}

function New-PairingCode {
    $bytes = New-CryptographicBytes -Count 4
    $number = [BitConverter]::ToUInt32($bytes, 0) % 100000000
    return $number.ToString("D8")
}

function Test-ValidDeviceId {
    param([string]$DeviceId)
    return -not [string]::IsNullOrWhiteSpace($DeviceId) -and
        $DeviceId.Length -le 64 -and
        $DeviceId -match '^[A-Za-z0-9][A-Za-z0-9._-]*$'
}

function Get-AuthorizedDevice {
    param($Devices, [string]$Token)
    if ([string]::IsNullOrWhiteSpace($Token)) { return $null }
    return $Devices | Where-Object {
        -not [bool]$_.revoked -and
        -not [string]::IsNullOrWhiteSpace([string]$_.token) -and
        [string]$_.token -eq $Token
    } | Select-Object -First 1
}

function Find-ExactPrinter {
    param($Printers, [string]$Target)
    if ([string]::IsNullOrWhiteSpace($Target)) { return $null }
    $normalized = $Target.Replace('_', ' ')
    return $Printers | Where-Object {
        $_.Name -eq $Target -or $_.ShareName -eq $Target -or
        $_.Name -eq $normalized -or $_.ShareName -eq $normalized
    } | Select-Object -First 1
}
