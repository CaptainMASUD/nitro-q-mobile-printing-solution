using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using UniversalPrint.Shared.Models;
using UniversalPrint.Shared.Native;

namespace UniversalPrint.Host.Services;

public interface IPrinterManager
{
    Task<List<PrinterInfo>> GetInstalledPrintersAsync();
    Task<bool> SetDefaultPrinterAsync(string printerName);
    void OpenPrintQueue(string printerName);
    void PrintTestPage(string printerName);
}

public class WindowsPrinterManager : IPrinterManager
{
    public Task<List<PrinterInfo>> GetInstalledPrintersAsync()
    {
        return Task.Run(() =>
        {
            var printers = new List<PrinterInfo>();
            uint flags = WinSpool.PRINTER_ENUM_LOCAL | WinSpool.PRINTER_ENUM_CONNECTIONS;

            WinSpool.EnumPrinters(flags, null, 2, IntPtr.Zero, 0, out uint needed, out uint count);
            if (needed == 0) return printers;

            var pAddr = Marshal.AllocHGlobal((int)needed);
            try
            {
                if (WinSpool.EnumPrinters(flags, null, 2, pAddr, needed, out _, out count))
                {
                    string defaultPrinter = GetDefaultPrinterName();
                    int structSize = Marshal.SizeOf<WinSpool.PRINTER_INFO_2>();
                    var currentPtr = pAddr;

                    for (int i = 0; i < count; i++)
                    {
                        var info = Marshal.PtrToStructure<WinSpool.PRINTER_INFO_2>(currentPtr);
                        currentPtr = IntPtr.Add(currentPtr, structSize);

                        if (string.IsNullOrWhiteSpace(info.pPrinterName)) continue;

                        bool isDef = string.Equals(info.pPrinterName, defaultPrinter, StringComparison.OrdinalIgnoreCase);
                        string status = ResolveStatus(info.Status);
                        bool isOnline = (info.Status & WinSpool.PRINTER_STATUS_OFFLINE) == 0;
                        string type = ClassifyPrinter(info.pPortName, info.pPrinterName, info.pDriverName);

                        printers.Add(new PrinterInfo
                        {
                            Name = info.pPrinterName,
                            ShareName = info.pShareName ?? string.Empty,
                            DriverName = info.pDriverName ?? string.Empty,
                            PortName = info.pPortName ?? string.Empty,
                            IsDefault = isDef,
                            IsShared = !string.IsNullOrWhiteSpace(info.pShareName),
                            Status = status,
                            IsOnline = isOnline,
                            PrinterType = type
                        });
                    }
                }
            }
            finally
            {
                Marshal.FreeHGlobal(pAddr);
            }

            return printers;
        });
    }

    public Task<bool> SetDefaultPrinterAsync(string printerName)
    {
        return Task.Run(() => WinSpool.SetDefaultPrinter(printerName));
    }

    public void OpenPrintQueue(string printerName)
    {
        try
        {
            Process.Start(new ProcessStartInfo
            {
                FileName = "rundll32.exe",
                Arguments = $"printui.dll,PrintUIEntry /o /n \"{printerName}\"",
                UseShellExecute = true
            });
        }
        catch
        {
            // log error
        }
    }

    public void PrintTestPage(string printerName)
    {
        try
        {
            Process.Start(new ProcessStartInfo
            {
                FileName = "rundll32.exe",
                Arguments = $"printui.dll,PrintUIEntry /k /n \"{printerName}\"",
                UseShellExecute = true
            });
        }
        catch
        {
            // log error
        }
    }

    private static string GetDefaultPrinterName()
    {
        uint bufferSize = 256;
        var buffer = new StringBuilder((int)bufferSize);
        if (WinSpool.GetDefaultPrinter(buffer, ref bufferSize))
        {
            return buffer.ToString();
        }
        return string.Empty;
    }

    private static string ClassifyPrinter(string port, string name, string driver)
    {
        port = port?.ToLowerInvariant() ?? "";
        name = name?.ToLowerInvariant() ?? "";
        driver = driver?.ToLowerInvariant() ?? "";

        if (port.StartsWith("usb")) return "USB";
        if (port.StartsWith("wsd") || port.Contains("tcp") || port.Contains("ip") || name.StartsWith(@"\\")) return "Network";
        if (name.Contains("pdf") || name.Contains("xps") || name.Contains("onenote") || driver.Contains("software")) return "Virtual";
        return "Local";
    }

    private static string ResolveStatus(uint status)
    {
        if (status == 0) return "Normal";
        if ((status & WinSpool.PRINTER_STATUS_OFFLINE) != 0) return "Offline";
        if ((status & WinSpool.PRINTER_STATUS_PAPER_JAM) != 0) return "Paper Jam";
        if ((status & WinSpool.PRINTER_STATUS_PAPER_OUT) != 0) return "Paper Out";
        if ((status & WinSpool.PRINTER_STATUS_DOOR_OPEN) != 0) return "Door Open";
        if ((status & WinSpool.PRINTER_STATUS_ERROR) != 0) return "Error";
        if ((status & WinSpool.PRINTER_STATUS_BUSY) != 0) return "Busy";
        if ((status & WinSpool.PRINTER_STATUS_PRINTING) != 0) return "Printing";
        if ((status & WinSpool.PRINTER_STATUS_PAUSED) != 0) return "Paused";
        return "Normal";
    }
}
