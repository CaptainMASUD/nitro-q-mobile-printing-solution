namespace UniversalPrint.Shared.Common;

public static class AgentConstants
{
    public const string ServiceName = "UniversalPrintAgent";
    public const string DisplayName = "Universal Print Windows Agent";
    public const string ServiceDescription = "Provides secure HTTPS local printing, discovery, and device pairing for Universal Print mobile clients.";

    public const int DefaultHttpsPort = 9123;
    public const int DefaultDiscoveryPort = 9124;

    public const string DefaultDataDirectory = @"%ProgramData%\UniversalPrintAgent";
    public const string DevicesVaultFileName = "devices.vault";
    public const string SecurityPolicyFileName = "security.policy.vault";
    public const string SecurityAuditFileName = "security.audit.json";
    public const string PairingCodeFileName = "pairing.code";
    public const string CertificateFileName = "connector.pfx";
    public const string PrintHistoryFileName = "history.json";
    public const string AdminTokenFileName = "admin.token";
    public const string NamedPipeName = "UniversalPrint.Ipc";

    public const string RegistryRunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    public const string AppRunValueName = "UniversalPrintHost";
}
