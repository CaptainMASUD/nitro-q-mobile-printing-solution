using System.Collections.ObjectModel;
using System.Windows.Input;
using UniversalPrint.Host.Services;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Host.ViewModels;

public class PrintHistoryViewModel : ViewModelBase
{
    private readonly IPrintHistoryService _historyService;

    private List<PrintJobRecord> _allJobs = [];
    private string _searchQuery = string.Empty;
    private string _statusMessage = string.Empty;

    public ObservableCollection<PrintJobRecord> FilteredJobs { get; } = [];

    public string SearchQuery
    {
        get => _searchQuery;
        set
        {
            if (SetField(ref _searchQuery, value))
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
    public ICommand ClearHistoryCommand { get; }

    public PrintHistoryViewModel(IPrintHistoryService historyService)
    {
        _historyService = historyService;

        RefreshCommand = new AsyncRelayCommand(LoadHistoryAsync);

        ClearHistoryCommand = new AsyncRelayCommand(async () =>
        {
            await _historyService.ClearHistoryAsync();
            await LoadHistoryAsync();
            StatusMessage = "Print history cleared.";
        });

        _ = LoadHistoryAsync();
    }

    public async Task LoadHistoryAsync()
    {
        _allJobs = await _historyService.GetHistoryAsync();
        ApplyFilter();
        StatusMessage = $"Total logged print jobs: {_allJobs.Count}";
    }

    private void ApplyFilter()
    {
        FilteredJobs.Clear();
        var q = _searchQuery.Trim().ToLowerInvariant();
        var items = string.IsNullOrEmpty(q)
            ? _allJobs
            : _allJobs.Where(j => j.DocumentName.ToLowerInvariant().Contains(q) ||
                                  j.PrinterName.ToLowerInvariant().Contains(q) ||
                                  j.ClientName.ToLowerInvariant().Contains(q));

        foreach (var j in items)
        {
            FilteredJobs.Add(j);
        }
    }
}
