namespace UniversalPrint.Host.ViewModels;

public enum NavigationSection
{
    Dashboard,
    Printers,
    SharedFolders,
    Pairing,
    PrintHistory,
    NetworkInfo,
    Settings
}

public class NavigationItem
{
    public NavigationSection Section { get; set; }
    public string Title { get; set; } = string.Empty;
    public string Icon { get; set; } = string.Empty;
}
