using System.IO;
using System.Windows;
using Forms = System.Windows.Forms;
using UniversalPrint.Host.Services;

namespace UniversalPrint.Host.Views;

public partial class AddShareDialog : Window
{
    public string ShareName { get; private set; } = string.Empty;
    public string FolderPath { get; private set; } = string.Empty;
    public string ShareDescription { get; private set; } = string.Empty;
    public string Grantee { get; private set; } = "Authenticated Users";
    public ShareAccessLevel AccessLevel { get; private set; } = ShareAccessLevel.ReadOnly;

    public AddShareDialog()
    {
        InitializeComponent();
    }

    private void Browse_Click(object sender, RoutedEventArgs e)
    {
        using var fbd = new Forms.FolderBrowserDialog
        {
            Description = "Select Folder to Share",
            UseDescriptionForTitle = true
        };

        if (fbd.ShowDialog() == Forms.DialogResult.OK)
        {
            TxtFolderPath.Text = fbd.SelectedPath;
            if (string.IsNullOrWhiteSpace(TxtShareName.Text))
            {
                TxtShareName.Text = Path.GetFileName(fbd.SelectedPath);
            }
        }
    }

    private void Create_Click(object sender, RoutedEventArgs e)
    {
        if (string.IsNullOrWhiteSpace(TxtShareName.Text))
        {
            MessageBox.Show(this, "Please enter a share name.", "Validation Error", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        if (string.IsNullOrWhiteSpace(TxtFolderPath.Text) || !Directory.Exists(TxtFolderPath.Text))
        {
            MessageBox.Show(this, "Please select an existing folder on disk.", "Validation Error", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        if (WindowsSmbShareManager.IsSystemOrSensitiveDirectory(TxtFolderPath.Text.Trim(), out var blockedReason))
        {
            MessageBox.Show(this, $"Security Restriction:\n{blockedReason}", "Prohibited Folder", MessageBoxButton.OK, MessageBoxImage.Error);
            return;
        }

        ShareName = TxtShareName.Text.Trim();
        FolderPath = TxtFolderPath.Text.Trim();
        ShareDescription = TxtDescription.Text.Trim();
        Grantee = string.IsNullOrWhiteSpace(TxtGrantee.Text) ? "Authenticated Users" : TxtGrantee.Text.Trim();

        AccessLevel = CmbAccessLevel.SelectedIndex switch
        {
            0 => ShareAccessLevel.ReadOnly,
            1 => ShareAccessLevel.ReadWrite,
            2 => ShareAccessLevel.FullControl,
            _ => ShareAccessLevel.ReadOnly
        };

        if (AccessLevel == ShareAccessLevel.FullControl)
        {
            var confirm = MessageBox.Show(this,
                "Granting Full Control allows clients to modify file permissions and ownership.\nAre you sure you want to proceed with Full Control?",
                "Security Warning",
                MessageBoxButton.YesNo,
                MessageBoxImage.Warning);

            if (confirm != MessageBoxResult.Yes)
            {
                return;
            }
        }

        DialogResult = true;
        Close();
    }

    private void Cancel_Click(object sender, RoutedEventArgs e)
    {
        DialogResult = false;
        Close();
    }
}
