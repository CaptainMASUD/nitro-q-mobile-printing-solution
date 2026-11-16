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
    public int MaxUploadSizeBytes { get; set; } = 35 * 1024 * 1024; // 35 MB
    public int MaxPairingAttempts { get; set; } = 5;
    public int PairingLockoutMinutes { get; set; } = 5;

    public string GetDataPath()
    {
        if (!string.IsNullOrWhiteSpace(DataDirectory))
        {
            Directory.CreateDirectory(DataDirectory);
            return DataDirectory;
        }

        // Production default: %ProgramData%\UniversalPrintAgent
        var programData = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
        var defaultPath = Path.Combine(programData, "UniversalPrintAgent");
        try
        {
            Directory.CreateDirectory(defaultPath);
            return defaultPath;
        }
        catch
        {
            // Fallback for non-admin/interactive user execution
            var localApp = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            var userPath = Path.Combine(localApp, "UniversalPrintAgent");
            Directory.CreateDirectory(userPath);
            return userPath;
        }
    }
}
