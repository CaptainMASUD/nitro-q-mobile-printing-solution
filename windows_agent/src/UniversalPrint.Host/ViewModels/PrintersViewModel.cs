using System.Collections.ObjectModel;
using System.Windows.Input;
using UniversalPrint.Host.Services;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Host.ViewModels;

public class PrintersViewModel : ViewModelBase
{
    private readonly IPrinterManager _printerManager;
    private readonly IPrintHistoryService _historyService;
    private readonly IAgentClient _agentClient;

    private List<PrinterInfo> _allPrinters = [];
    private PrinterInfo? _selectedPrinter;
    private string _filterType = "All";
    private string _statusMessage = string.Empty;

    public ObservableCollection<PrinterInfo> FilteredPrinters { get; } = [];

    public PrinterInfo? SelectedPrinter
    {
        get => _selectedPrinter;
        set => SetField(ref _selectedPrinter, value);
    }

    public string FilterType
    {
        get => _filterType;
        set
        {
            if (SetField(ref _filterType, value))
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
    public ICommand SetDefaultCommand { get; }
    public ICommand OpenQueueCommand { get; }
    public ICommand PrintTestPageCommand { get; }
    public ICommand FilterCommand { get; }

    public PrintersViewModel(IPrinterManager printerManager, IPrintHistoryService historyService, IAgentClient agentClient)
    {
        _printerManager = printerManager;
        _historyService = historyService;
        _agentClient = agentClient;

        RefreshCommand = new AsyncRelayCommand(LoadPrintersAsync);

        SetDefaultCommand = new AsyncRelayCommand(async () =>
        {
            if (SelectedPrinter == null) return;
            StatusMessage = $"Setting '{SelectedPrinter.Name}' as default...";
            var success = await _printerManager.SetDefaultPrinterAsync(SelectedPrinter.Name);
            if (success)
            {
                StatusMessage = $"'{SelectedPrinter.Name}' is now the default printer.";
                await LoadPrintersAsync();
            }
            else
            {
                StatusMessage = $"Failed to set default printer.";
            }
        }, () => SelectedPrinter != null);

        OpenQueueCommand = new RelayCommand(() =>
        {
            if (SelectedPrinter == null) return;
            _printerManager.OpenPrintQueue(SelectedPrinter.Name);
        }, () => SelectedPrinter != null);

        PrintTestPageCommand = new AsyncRelayCommand(async () =>
        {
            if (SelectedPrinter == null) return;
            StatusMessage = $"Submitting test print to '{SelectedPrinter.Name}'...";

            // First try via Agent HTTPS API
            var response = await _agentClient.PrintTestPageAsync(SelectedPrinter.Name);
            if (response.Success)
            {
                StatusMessage = $"Test page submitted successfully! Spooler Job ID: {response.JobId}";
                await _historyService.RecordJobAsync(new PrintJobRecord
                {
                    JobId = response.JobId ?? 0,
                    DocumentName = "Host Test Page.pdf",
                    PrinterName = SelectedPrinter.Name,
                    ClientName = "Desktop Host",
                    Status = "Completed",
                    Verified = response.Verified
                });
            }
            else
            {
                // Fallback to native Windows driver test page dialog
                StatusMessage = "Agent not responding or rejected, triggering native Windows test print...";
                _printerManager.PrintTestPage(SelectedPrinter.Name);
            }
        }, () => SelectedPrinter != null);

        FilterCommand = new RelayCommand(p =>
        {
            if (p is string type)
            {
                FilterType = type;
            }
        });

        _ = LoadPrintersAsync();
    }

    public async Task LoadPrintersAsync()
    {
        _allPrinters = await _printerManager.GetInstalledPrintersAsync();
        ApplyFilter();
        if (SelectedPrinter == null && FilteredPrinters.Count > 0)
        {
            SelectedPrinter = FilteredPrinters.FirstOrDefault(p => p.IsDefault) ?? FilteredPrinters.First();
        }
        StatusMessage = $"Found {_allPrinters.Count} installed printer queue(s).";
    }

    private void ApplyFilter()
    {
        FilteredPrinters.Clear();
        var items = _filterType switch
        {
            "USB" => _allPrinters.Where(p => p.PrinterType.Equals("USB", StringComparison.OrdinalIgnoreCase)),
            "Network" => _allPrinters.Where(p => p.PrinterType.Equals("Network", StringComparison.OrdinalIgnoreCase)),
            "Virtual" => _allPrinters.Where(p => p.PrinterType.Equals("Virtual", StringComparison.OrdinalIgnoreCase)),
            _ => _allPrinters
        };

        foreach (var p in items)
        {
            FilteredPrinters.Add(p);
        }
    }
}
