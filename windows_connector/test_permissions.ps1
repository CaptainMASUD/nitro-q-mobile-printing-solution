$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "permissions_helpers.ps1")

function Assert-Equal {
    param($Actual, $Expected, [string]$Message)
    if ($Actual -ne $Expected) { throw "ASSERTION FAILED: $Message (actual '$Actual', expected '$Expected')" }
}

$private = Get-ConnectorFirewallDecision -ActiveProfiles @('Private')
Assert-Equal ($private.Profiles -join ',') 'Private,Domain' 'trusted profile selection'
Assert-Equal $private.RequiresPublicApproval $false 'private network does not need public approval'

$public = Get-ConnectorFirewallDecision -ActiveProfiles @('Public')
Assert-Equal $public.RequiresPublicApproval $true 'public network requires explicit approval'

$approvedPublic = Get-ConnectorFirewallDecision -ActiveProfiles @('Public') -AllowPublicProfile
Assert-Equal ($approvedPublic.Profiles -join ',') 'Private,Domain,Public' 'explicit public approval'

$names = Get-ConnectorRuleNames -Port 9123 -DiscoveryPort 9124
Assert-Equal $names.Tcp 'Universal Print Connector HTTPS (TCP 9123)' 'TCP rule name'
Assert-Equal $names.Udp 'Universal Print Connector Discovery (UDP 9124)' 'UDP rule name'

Write-Output "Connector permission helper tests passed."
