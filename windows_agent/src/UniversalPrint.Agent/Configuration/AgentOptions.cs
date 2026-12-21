namespace UniversalPrint.Agent.Configuration;

public class AgentOptions
{
    public const string SectionName = "UniversalPrintAgent";

    public int Port { get; set; } = 9123;
    public int DiscoveryPort { get; set; } = 9124;
    public bool EnableDiscovery { get; set; } = true;
    public string ListenAddress { get; set; } = "+";
    public string? DataDirectory { get; set; }
    public string? SumatraPdfPath { get; set; }
    public int MaxUploadSizeBytes { get; set; } = 105 * 1024 * 1024; // 105 MB
    public int MaxPairingAttempts { get; set; } = 5;
    public int PairingLockoutMinutes { get; set; } = 5;
    public int JobFileRetentionHours { get; set; } = 24;
    public int SchedulerTickMs { get; set; } = 1000;
    public int MaxJobHistoryCount { get; set; } = 500;

    public string GetDataPath()
    {
        if (!string.IsNullOrWhiteSpace(DataDirectory))
        {
            Directory.CreateDirectory(DataDirectory);
            ProtectDirectory(DataDirectory);
            return DataDirectory;
        }

        // Production default: %ProgramData%\UniversalPrintAgent
        var programData = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
        var defaultPath = Path.Combine(programData, "UniversalPrintAgent");
        try
        {
            Directory.CreateDirectory(defaultPath);
            ProtectDirectory(defaultPath);
            return defaultPath;
        }
        catch
        {
            // Fallback for non-admin/interactive user execution
            var localApp = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            var userPath = Path.Combine(localApp, "UniversalPrintAgent");
            Directory.CreateDirectory(userPath);
            ProtectDirectory(userPath);
            return userPath;
        }
    }

    private static void ProtectDirectory(string path)
    {
        if (!OperatingSystem.IsWindows()) return;
        try
        {
            var dirInfo = new DirectoryInfo(path);
            var security = dirInfo.GetAccessControl();
            security.SetAccessRuleProtection(isProtected: true, preserveInheritance: false);

            var inheritance = System.Security.AccessControl.InheritanceFlags.ContainerInherit |
                              System.Security.AccessControl.InheritanceFlags.ObjectInherit;

            var currentUser = System.Security.Principal.WindowsIdentity.GetCurrent().User;
            if (currentUser != null)
            {
                security.AddAccessRule(new System.Security.AccessControl.FileSystemAccessRule(
                    currentUser,
                    System.Security.AccessControl.FileSystemRights.FullControl,
                    inheritance,
                    System.Security.AccessControl.PropagationFlags.None,
                    System.Security.AccessControl.AccessControlType.Allow));
            }

            var systemSid = new System.Security.Principal.SecurityIdentifier(
                System.Security.Principal.WellKnownSidType.LocalSystemSid, null);
            security.AddAccessRule(new System.Security.AccessControl.FileSystemAccessRule(
                systemSid,
                System.Security.AccessControl.FileSystemRights.FullControl,
                inheritance,
                System.Security.AccessControl.PropagationFlags.None,
                System.Security.AccessControl.AccessControlType.Allow));

            var adminGroup = new System.Security.Principal.SecurityIdentifier(
                System.Security.Principal.WellKnownSidType.BuiltinAdministratorsSid, null);
            security.AddAccessRule(new System.Security.AccessControl.FileSystemAccessRule(
                adminGroup,
                System.Security.AccessControl.FileSystemRights.FullControl,
                inheritance,
                System.Security.AccessControl.PropagationFlags.None,
                System.Security.AccessControl.AccessControlType.Allow));

            dirInfo.SetAccessControl(security);
        }
        catch
        {
            // Best-effort ACL hardening for non-admin test sandboxes.
        }
    }
}
