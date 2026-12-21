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
    public ICommand PauseJobCommand { get; }
    public ICommand ResumeJobCommand { get; }
    public ICommand CancelJobCommand { get; }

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

        PauseJobCommand = new AsyncRelayCommand(async param => await ExecuteJobControlAsync(param, "pause"));
        ResumeJobCommand = new AsyncRelayCommand(async param => await ExecuteJobControlAsync(param, "resume"));
        CancelJobCommand = new AsyncRelayCommand(async param => await ExecuteJobControlAsync(param, "cancel"));

        _ = LoadHistoryAsync();
    }

    private async Task ExecuteJobControlAsync(object? param, string action)
    {
        if (param is not PrintJobRecord job) return;
        var res = await _historyService.ControlJobAsync(job.Id, action);
        await LoadHistoryAsync();
        StatusMessage = res.Success ? res.Message : (res.Error ?? $"Failed to {action} job.");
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
