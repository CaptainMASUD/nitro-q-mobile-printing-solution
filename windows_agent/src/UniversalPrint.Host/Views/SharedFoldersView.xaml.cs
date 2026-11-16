using System.Windows;
using System.Windows.Controls;
using UniversalPrint.Host.Services;
using UniversalPrint.Host.ViewModels;

namespace UniversalPrint.Host.Views;

public partial class SharedFoldersView : UserControl
{
    public SharedFoldersView()
    {
        InitializeComponent();
    }

    private async void CreateShare_Click(object sender, RoutedEventArgs e)
    {
        var win = Window.GetWindow(this);
        var dlg = new AddShareDialog
        {
            Owner = win
        };

        if (dlg.ShowDialog() == true)
        {
            if (DataContext is SharedFoldersViewModel vm)
            {
                var shareManager = new WindowsSmbShareManager();
                vm.StatusMessage = $"Creating share '{dlg.ShareName}'...";
                var (success, error) = await shareManager.CreateShareAsync(dlg.ShareName, dlg.FolderPath, dlg.ShareDescription, dlg.AccessLevel, dlg.Grantee);
                if (success)
                {
                    vm.StatusMessage = $"Share '{dlg.ShareName}' created successfully.";
                    await vm.LoadSharesAsync();
                }
                else
                {
                    vm.StatusMessage = $"Failed to create share: {error}";
                    MessageBox.Show(win, $"Failed to create SMB share:\n{error}", "Share Error", MessageBoxButton.OK, MessageBoxImage.Error);
                }
            }
        }
    }
}
