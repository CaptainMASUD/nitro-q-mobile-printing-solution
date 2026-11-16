using System.IO;
using System.Windows;
using Forms = System.Windows.Forms;

namespace UniversalPrint.Host.Views;

public partial class AddShareDialog : Window
{
    public string ShareName { get; private set; } = string.Empty;
    public string FolderPath { get; private set; } = string.Empty;
    public string ShareDescription { get; private set; } = string.Empty;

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

        ShareName = TxtShareName.Text.Trim();
        FolderPath = TxtFolderPath.Text.Trim();
        ShareDescription = TxtDescription.Text.Trim();

        DialogResult = true;
        Close();
    }

    private void Cancel_Click(object sender, RoutedEventArgs e)
    {
        DialogResult = false;
        Close();
    }
}
