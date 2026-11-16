function Get-ConnectorFirewallDecision {
    param(
        [string[]]$ActiveProfiles,
        [switch]$AllowPublicProfile
    )
    $publicActive = $ActiveProfiles -contains 'Public'
    $profiles = @('Private', 'Domain')
    if ($AllowPublicProfile) { $profiles += 'Public' }
    return [pscustomobject]@{
        Profiles = $profiles
        RequiresPublicApproval = $publicActive -and -not $AllowPublicProfile
    }
}

function Get-ConnectorRuleNames {
    param([int]$Port, [int]$DiscoveryPort)
    return [pscustomobject]@{
        Tcp = "Universal Print Connector HTTPS (TCP $Port)"
        Udp = "Universal Print Connector Discovery (UDP $DiscoveryPort)"
    }
}
