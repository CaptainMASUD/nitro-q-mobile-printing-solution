using System.Collections.ObjectModel;
using System.Windows.Input;
using UniversalPrint.Host.Services;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Host.ViewModels;

public class SharedFoldersViewModel : ViewModelBase
{
    private readonly ISmbShareManager _shareManager;

    private List<SharedFolderInfo> _allShares = [];
    private SharedFolderInfo? _selectedShare;
    private bool _showSpecialShares = false;
    private string _statusMessage = string.Empty;

    public ObservableCollection<SharedFolderInfo> FilteredShares { get; } = [];

    public SharedFolderInfo? SelectedShare
    {
        get => _selectedShare;
        set => SetField(ref _selectedShare, value);
    }

    public bool ShowSpecialShares
    {
        get => _showSpecialShares;
        set
        {
            if (SetField(ref _showSpecialShares, value))
            {
                ApplyFilter();
            }
        }
    }

    public string StatusMessage
    {
        get => _statusMessage;
        set => SetField(ref _statusMessage, value);
    }

    public ICommand RefreshCommand { get; }
    public ICommand OpenFolderCommand { get; }
    public ICommand RemoveShareCommand { get; }

    public SharedFoldersViewModel(ISmbShareManager shareManager)
    {
        _shareManager = shareManager;

        RefreshCommand = new AsyncRelayCommand(LoadSharesAsync);

        OpenFolderCommand = new RelayCommand(() =>
        {
            if (SelectedShare == null) return;
            _shareManager.OpenFolder(SelectedShare.Path);
        }, () => SelectedShare != null && !string.IsNullOrEmpty(SelectedShare.Path));

        RemoveShareCommand = new AsyncRelayCommand(async () =>
        {
            if (SelectedShare == null) return;
            StatusMessage = $"Removing share '{SelectedShare.Name}'...";
            var (success, error) = await _shareManager.RemoveShareAsync(SelectedShare.Name);
            if (success)
            {
                StatusMessage = $"Share '{SelectedShare.Name}' removed.";
                await LoadSharesAsync();
            }
            else
            {
                StatusMessage = $"Error: {error}";
            }
        }, () => SelectedShare != null && !SelectedShare.IsSpecial);

        _ = LoadSharesAsync();
    }

    public async Task LoadSharesAsync()
    {
        _allShares = await _shareManager.GetSharedFoldersAsync();
        ApplyFilter();
        StatusMessage = $"Found {_allShares.Count(s => !s.IsSpecial)} user share(s).";
    }

    private void ApplyFilter()
    {
        FilteredShares.Clear();
        var items = _showSpecialShares ? _allShares : _allShares.Where(s => !s.IsSpecial);
        foreach (var s in items)
        {
            FilteredShares.Add(s);
        }
    }
}
