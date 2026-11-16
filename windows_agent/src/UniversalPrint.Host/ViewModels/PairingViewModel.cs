using System.Collections.ObjectModel;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using UniversalPrint.Host.Services;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Host.ViewModels;

public class PairingViewModel : ViewModelBase
{
    private readonly IPairingManager _pairingManager;

    private string _formattedPin = "---- ----";
    private string _connectionUrl = string.Empty;
    private DrawingImage? _qrCodeImage;
    private PairedDevice? _selectedDevice;
    private string _statusMessage = string.Empty;

    public ObservableCollection<PairedDevice> PairedDevices { get; } = [];

    public string FormattedPin
    {
        get => _formattedPin;
        set => SetField(ref _formattedPin, value);
    }

    public string ConnectionUrl
    {
        get => _connectionUrl;
        set => SetField(ref _connectionUrl, value);
    }

    public DrawingImage? QrCodeImage
    {
        get => _qrCodeImage;
        set => SetField(ref _qrCodeImage, value);
    }

    public PairedDevice? SelectedDevice
    {
        get => _selectedDevice;
        set => SetField(ref _selectedDevice, value);
    }

    public string StatusMessage
    {
        get => _statusMessage;
        set => SetField(ref _statusMessage, value);
    }

    public ICommand RefreshCommand { get; }
    public ICommand RotatePinCommand { get; }
    public ICommand RevokeDeviceCommand { get; }
    public ICommand CopyPinCommand { get; }
    public ICommand CopyUrlCommand { get; }

    public PairingViewModel(IPairingManager pairingManager)
    {
        _pairingManager = pairingManager;

        RefreshCommand = new AsyncRelayCommand(RefreshAsync);

        RotatePinCommand = new AsyncRelayCommand(async () =>
        {
            try
            {
                StatusMessage = "Rotating PIN via secure Agent IPC...";
                await _pairingManager.RotateCodeAsync();
                await RefreshAsync();
                StatusMessage = "Generated new pairing PIN.";
            }
            catch (UnauthorizedAccessException ex)
            {
                StatusMessage = "Action Denied: Administrator privileges required.";
                System.Windows.MessageBox.Show(ex.Message, "Administrator Elevation Required", System.Windows.MessageBoxButton.OK, System.Windows.MessageBoxImage.Warning);
            }
            catch (Exception ex)
            {
                StatusMessage = $"Could not rotate PIN: {ex.Message}";
            }
        });

        RevokeDeviceCommand = new AsyncRelayCommand(async () =>
        {
            if (SelectedDevice == null) return;
            var name = SelectedDevice.DeviceName;
            try
            {
                StatusMessage = $"Revoking '{name}' via Agent...";
                var success = await _pairingManager.RevokeDeviceAsync(SelectedDevice.DeviceId);
                if (success)
                {
                    await RefreshAsync();
                    StatusMessage = $"Revoked device '{name}'. Auth token invalidated.";
                }
                else
                {
                    StatusMessage = $"Failed to revoke device. Ensure Windows Agent is running.";
                }
            }
            catch (UnauthorizedAccessException ex)
            {
                StatusMessage = "Action Denied: Administrator privileges required.";
                System.Windows.MessageBox.Show(ex.Message, "Administrator Elevation Required", System.Windows.MessageBoxButton.OK, System.Windows.MessageBoxImage.Warning);
            }
            catch (Exception ex)
            {
                StatusMessage = $"Could not revoke device: {ex.Message}";
            }
        }, () => SelectedDevice != null);

        CopyPinCommand = new RelayCommand(() =>
        {
            var raw = _pairingManager.ActivePairingCode;
            Clipboard.SetText(raw);
            StatusMessage = "Pairing PIN copied to clipboard!";
        });

        CopyUrlCommand = new RelayCommand(() =>
        {
            Clipboard.SetText(ConnectionUrl);
            StatusMessage = "Pairing link copied to clipboard!";
        });

        _ = RefreshAsync();
    }

    public async Task RefreshAsync()
    {
        await _pairingManager.RefreshAsync();
        var code = _pairingManager.ActivePairingCode;
        if (code.Length == 8)
        {
            FormattedPin = $"{code[..4]} {code[4..]}";
        }
        else
        {
            FormattedPin = code;
        }

        ConnectionUrl = _pairingManager.PairingPayload;
        QrCodeImage = _pairingManager.QrCodeImage;

        PairedDevices.Clear();
        foreach (var d in _pairingManager.PairedDevices)
        {
            PairedDevices.Add(d);
        }

        StatusMessage = $"{PairedDevices.Count} paired device(s).";
    }
}
