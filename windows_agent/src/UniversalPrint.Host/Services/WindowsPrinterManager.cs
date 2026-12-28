using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using UniversalPrint.Shared.Models;
using UniversalPrint.Shared.Native;

namespace UniversalPrint.Host.Services;

public interface IPrinterManager
{
    Task<List<PrinterInfo>> GetInstalledPrintersAsync();
    Task<bool> SetDefaultPrinterAsync(string printerName);
    Task<(bool Success, string? Error)> SetPrinterSharedAsync(string printerName, bool shared, string? shareName = null);
    Task<List<DiscoveredPrinterCandidate>> ScanAvailablePrintersAsync(CancellationToken ct = default);
    Task<List<string>> GetInstalledDriversAsync();
    Task<(bool Success, string Message)> TestPrinterConnectionAsync(string hostOrUnc, int port = 631, string protocol = "ipp");
    Task<(bool Success, string? Error)> ConnectNetworkPrinterAsync(string host, int port, string protocol, string printerName, string? driverName = null);
    Task<(bool Success, string? Error)> ConnectSharedPrinterAsync(string uncPath);
    Task<(bool Success, string? Error)> RemovePrinterAsync(string printerName);
    Task<PrintJobResponse> PrintPdfDirectAsync(
        string printerName,
        string documentName,
        byte[] pdfBytes,
        int copies = 1,
        bool landscape = false,
        string? pageRange = null,
        string? paperSize = null,
        bool fitToPage = true);
    void OpenWindowsPrinterSettings();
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

    public Task<(bool Success, string? Error)> SetPrinterSharedAsync(
        string printerName,
        bool shared,
        string? shareName = null)
    {
        return Task.Run<(bool Success, string? Error)>(() =>
        {
            try
            {
                if (string.IsNullOrWhiteSpace(printerName))
                    return (false, "Printer name is required.");

                string SanitizePsArg(string s) => s.Replace("'", "''").Trim();
                var safeName = SanitizePsArg(printerName);
                var effectiveShare = string.IsNullOrWhiteSpace(shareName)
                    ? printerName.Replace(' ', '_')
                    : shareName.Trim();
                var safeShare = SanitizePsArg(effectiveShare);

                var script = shared
                    ? $"Set-Printer -Name '{safeName}' -Shared $true -ShareName '{safeShare}'"
                    : $"Set-Printer -Name '{safeName}' -Shared $false";

                var psi = new ProcessStartInfo
                {
                    FileName = "powershell.exe",
                    Arguments = $"-NoProfile -NonInteractive -Command \"{script}\"",
                    UseShellExecute = true,
                    Verb = "runas",
                    WindowStyle = ProcessWindowStyle.Hidden
                };
                using var p = Process.Start(psi);
                p?.WaitForExit(12000);
                if (p?.ExitCode == 0) return (true, null);
                return (false, $"Windows Set-Printer exited with code {p?.ExitCode}.");
            }
            catch (Exception ex)
            {
                return (false, ex.Message);
            }
        });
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

    public void OpenWindowsPrinterSettings()
    {
        try
        {
            Process.Start(new ProcessStartInfo
            {
                FileName = "ms-settings:printers",
                UseShellExecute = true
            });
        }
        catch
        {
            try
            {
                Process.Start(new ProcessStartInfo
                {
                    FileName = "control.exe",
                    Arguments = "printers",
                    UseShellExecute = true
                });
            }
            catch { }
        }
    }

    public async Task<List<string>> GetInstalledDriversAsync()
    {
        var drivers = new List<string>();
        try
        {
            var psi = new ProcessStartInfo
            {
                FileName = "powershell.exe",
                Arguments = "-NoProfile -NonInteractive -Command \"Get-PrinterDriver -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name\"",
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true
            };
            using var proc = Process.Start(psi);
            if (proc != null)
            {
                var stdout = await proc.StandardOutput.ReadToEndAsync();
                await proc.WaitForExitAsync();
                foreach (var line in stdout.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
                {
                    if (!string.IsNullOrWhiteSpace(line) && !drivers.Contains(line, StringComparer.OrdinalIgnoreCase))
                    {
                        drivers.Add(line);
                    }
                }
            }
        }
        catch { }

        foreach (var fallback in new[] { "Microsoft IPP Class Driver", "Generic / Text Only", "Microsoft Print To PDF" })
        {
            if (!drivers.Contains(fallback, StringComparer.OrdinalIgnoreCase))
            {
                drivers.Add(fallback);
            }
        }

        // Put Microsoft IPP Class Driver first for easy selection
        drivers.Sort((a, b) =>
        {
            if (a.Equals("Microsoft IPP Class Driver", StringComparison.OrdinalIgnoreCase)) return -1;
            if (b.Equals("Microsoft IPP Class Driver", StringComparison.OrdinalIgnoreCase)) return 1;
            return StringComparer.OrdinalIgnoreCase.Compare(a, b);
        });
        return drivers;
    }

    public async Task<(bool Success, string Message)> TestPrinterConnectionAsync(
        string hostOrUnc,
        int port = 631,
        string protocol = "ipp")
    {
        var target = hostOrUnc?.Trim() ?? string.Empty;
        if (string.IsNullOrWhiteSpace(target))
            return (false, "Enter a printer IP address or shared printer path.");

        if (string.Equals(protocol, "smb", StringComparison.OrdinalIgnoreCase) || target.StartsWith(@"\\", StringComparison.Ordinal))
        {
            if (!PrinterValidation.IsValidUncPrinterPath(target))
                return (false, @"Enter a valid shared path like \\Office-PC\HPLaserJet.");

            var server = target.TrimStart('\\').Split('\\')[0];
            var reachable = await ProbeTcpAsync(server, 445, 1600);
            if (!reachable)
                return (false, $"Could not reach {server} for Windows file & printer sharing (port 445).");

            var shares = await QueryPeerPrintSharesAsync(server);
            var shareName = target.TrimStart('\\').Split('\\')[1];
            if (shares.Any(s => string.Equals(s, shareName, StringComparison.OrdinalIgnoreCase)))
                return (true, $"Verified shared printer \"{shareName}\" on {server}.");

            if (shares.Count > 0)
                return (false, $"Reached {server}, but \"{shareName}\" was not found. Detected shares: {string.Join(", ", shares)}");

            return (false, $"Reached {server}, but could not verify \"{shareName}\" (Windows blocked browsing shares or no printer is shared). Tip: Use the NitroQ Server PC tab instead — no exact share name or Windows login is needed.");
        }

        if (!PrinterValidation.IsValidHostOrIp(target))
            return (false, "Enter a valid IP address (e.g. 192.168.1.120) or printer hostname.");

        var effectivePort = port is > 0 and <= 65535 ? port : (string.Equals(protocol, "raw", StringComparison.OrdinalIgnoreCase) ? 9100 : 631);
        var ok = await ProbeTcpAsync(target, effectivePort, 1600);
        return ok
            ? (true, $"Printer responded at {target}:{effectivePort} ({protocol.ToUpperInvariant()}).")
            : (false, $"No printer response at {target}:{effectivePort}. Make sure the printer is powered on and on the same Wi-Fi/network.");
    }

    public async Task<List<DiscoveredPrinterCandidate>> ScanAvailablePrintersAsync(CancellationToken ct = default)
    {
        var found = new ConcurrentDictionary<string, DiscoveredPrinterCandidate>(StringComparer.OrdinalIgnoreCase);
        using var linkedCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        linkedCts.CancelAfter(TimeSpan.FromSeconds(5));
        var token = linkedCts.Token;

        var tasks = new List<Task>
        {
            ScanNitroQHostsForSharedPrintersAsync(found, token),
            ScanSubnetTcpPrintersAsync(found, token),
            ScanUsbPnpPrintersAsync(found, token)
        };

        try
        {
            await Task.WhenAll(tasks);
        }
        catch (OperationCanceledException)
        {
            // Partial scan results remain valid
        }

        return found.Values
            .OrderBy(c => c.Kind switch { "smb" => 0, "ipp" => 1, "raw" => 2, _ => 3 })
            .ThenBy(c => c.Name, StringComparer.OrdinalIgnoreCase)
            .ToList();
    }

    private async Task ScanNitroQHostsForSharedPrintersAsync(
        ConcurrentDictionary<string, DiscoveredPrinterCandidate> found,
        CancellationToken ct)
    {
        var discoveredHosts = new ConcurrentDictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        try
        {
            using var udp = new UdpClient(AddressFamily.InterNetwork);
            udp.EnableBroadcast = true;
            var probe = Encoding.UTF8.GetBytes("UP_DISCOVER_V1");

            var targets = new List<IPEndPoint>
            {
                new(IPAddress.Broadcast, 9124),
                new(IPAddress.Parse("239.255.91.23"), 9124)
            };

            foreach (var ip in GetLocalSubnetBroadcasts())
            {
                targets.Add(new IPEndPoint(ip, 9124));
            }

            foreach (var ep in targets)
            {
                try { await udp.SendAsync(probe, probe.Length, ep); } catch { }
            }

            var deadline = DateTime.UtcNow.AddMilliseconds(1300);
            while (DateTime.UtcNow < deadline && !ct.IsCancellationRequested)
            {
                var remaining = deadline - DateTime.UtcNow;
                if (remaining <= TimeSpan.Zero) break;

                var recvTask = udp.ReceiveAsync(ct).AsTask();
                var delayTask = Task.Delay(remaining, ct);
                var winner = await Task.WhenAny(recvTask, delayTask);
                if (winner != recvTask) break;

                var res = await recvTask;
                var senderIp = res.RemoteEndPoint.Address.ToString();
                if (IsLocalHostIp(senderIp)) continue;

                var text = Encoding.UTF8.GetString(res.Buffer).Trim();
                var machine = senderIp;
                if (text.StartsWith('{'))
                {
                    try
                    {
                        using var doc = JsonDocument.Parse(text);
                        if (doc.RootElement.TryGetProperty("machineName", out var mEl) && mEl.ValueKind == JsonValueKind.String)
                        {
                            machine = mEl.GetString() ?? senderIp;
                        }
                    }
                    catch { }
                }
                else if (text.StartsWith("UPD-V2|", StringComparison.OrdinalIgnoreCase))
                {
                    var parts = text.Split('|');
                    if (parts.Length > 1 && !string.IsNullOrWhiteSpace(parts[1])) machine = parts[1].Trim();
                }

                discoveredHosts[senderIp] = machine;
            }
        }
        catch { }

        // Query Windows shared print queues on discovered peer NitroQ PCs
        foreach (var kv in discoveredHosts)
        {
            if (ct.IsCancellationRequested) break;
            var shares = await QueryPeerPrintSharesAsync(kv.Key);
            foreach (var share in shares)
            {
                var unc = $@"\\{kv.Key}\{share}";
                found[unc] = new DiscoveredPrinterCandidate
                {
                    Name = $"{share} (on {kv.Value})",
                    Kind = "smb",
                    Host = kv.Key,
                    Port = 445,
                    UncPath = unc,
                    Detail = $"Shared Windows Printer • {unc}",
                    SuggestedDriver = "Point and Print"
                };
            }
        }
    }

    private async Task ScanSubnetTcpPrintersAsync(
        ConcurrentDictionary<string, DiscoveredPrinterCandidate> found,
        CancellationToken ct)
    {
        var ownIps = new HashSet<string>(GetLocalIPv4Addresses(), StringComparer.OrdinalIgnoreCase);
        var prefixes = ownIps
            .Select(ip => ip.Split('.'))
            .Where(parts => parts.Length == 4)
            .Select(parts => $"{parts[0]}.{parts[1]}.{parts[2]}.")
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Take(2)
            .ToList();

        if (prefixes.Count == 0) return;

        using var sem = new SemaphoreSlim(64, 64);
        var probeTasks = new List<Task>();

        foreach (var prefix in prefixes)
        {
            for (var hostOctet = 1; hostOctet <= 254; hostOctet++)
            {
                var ip = $"{prefix}{hostOctet}";
                if (ownIps.Contains(ip)) continue;

                probeTasks.Add(Task.Run(async () =>
                {
                    await sem.WaitAsync(ct);
                    try
                    {
                        var ippOk = await ProbeTcpAsync(ip, 631, 280);
                        if (ippOk)
                        {
                            var hostLabel = await TryResolveShortHostAsync(ip);
                            var display = string.IsNullOrWhiteSpace(hostLabel)
                                ? $"Wi-Fi / IPP Printer ({ip})"
                                : $"{hostLabel} ({ip})";
                            found[$"ipp:{ip}:631"] = new DiscoveredPrinterCandidate
                            {
                                Name = display,
                                Kind = "ipp",
                                Host = ip,
                                Port = 631,
                                Detail = $"Wi-Fi / Network IPP Printer • http://{ip}:631/ipp/print",
                                SuggestedDriver = "Microsoft IPP Class Driver"
                            };
                            return;
                        }

                        var rawOk = await ProbeTcpAsync(ip, 9100, 260);
                        if (rawOk)
                        {
                            var hostLabel = await TryResolveShortHostAsync(ip);
                            var display = string.IsNullOrWhiteSpace(hostLabel)
                                ? $"Network Printer ({ip})"
                                : $"{hostLabel} ({ip})";
                            found[$"raw:{ip}:9100"] = new DiscoveredPrinterCandidate
                            {
                                Name = display,
                                Kind = "raw",
                                Host = ip,
                                Port = 9100,
                                Detail = $"Standard Network Printer • TCP {ip}:9100",
                                SuggestedDriver = "Generic / Text Only"
                            };
                        }
                    }
                    finally
                    {
                        sem.Release();
                    }
                }, ct));
            }
        }

        try { await Task.WhenAll(probeTasks); } catch { }
    }

    private static async Task ScanUsbPnpPrintersAsync(
        ConcurrentDictionary<string, DiscoveredPrinterCandidate> found,
        CancellationToken ct)
    {
        try
        {
            var psi = new ProcessStartInfo
            {
                FileName = "powershell.exe",
                Arguments = "-NoProfile -NonInteractive -Command \"Get-PnpDevice -Class Printer,PrintQueue -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -like 'USB*' } | Select-Object -ExpandProperty FriendlyName\"",
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true
            };
            using var proc = Process.Start(psi);
            if (proc == null) return;
            var stdout = await proc.StandardOutput.ReadToEndAsync(ct);
            await proc.WaitForExitAsync(ct);
            foreach (var line in stdout.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
            {
                if (string.IsNullOrWhiteSpace(line)) continue;
                found[$"usb:{line}"] = new DiscoveredPrinterCandidate
                {
                    Name = line,
                    Kind = "usb",
                    Host = "USB",
                    Port = 0,
                    Detail = "Detected USB Printer on this PC",
                    SuggestedDriver = "Windows Driver"
                };
            }
        }
        catch { }
    }

    public async Task<(bool Success, string? Error)> ConnectNetworkPrinterAsync(
        string host,
        int port,
        string protocol,
        string printerName,
        string? driverName = null)
    {
        var cleanHost = host?.Trim() ?? string.Empty;
        if (!PrinterValidation.IsValidHostOrIp(cleanHost))
            return (false, "Enter a valid printer IP address or hostname.");

        var isIpp = !string.Equals(protocol, "raw", StringComparison.OrdinalIgnoreCase);
        var effectivePort = port is > 0 and <= 65535 ? port : (isIpp ? 631 : 9100);
        var safePrinterName = PrinterValidation.SanitizeDisplayName(
            printerName,
            fallback: isIpp ? $"Wi-Fi Printer ({cleanHost})" : $"Network Printer ({cleanHost})");
        var safeDriver = string.IsNullOrWhiteSpace(driverName)
            ? (isIpp ? "Microsoft IPP Class Driver" : "Generic / Text Only")
            : PrinterValidation.SanitizeDisplayName(driverName, "Microsoft IPP Class Driver");

        string Esc(string v) => v.Replace("'", "''");

        string portName;
        string script;
        if (isIpp)
        {
            var scheme = effectivePort == 443 ? "https" : "http";
            var ippUrl = $"{scheme}://{cleanHost}:{effectivePort}/ipp/print";
            portName = ippUrl;
            script =
                $"$ErrorActionPreference='Stop'; " +
                $"$drv='{Esc(safeDriver)}'; " +
                $"if (-not (Get-PrinterDriver -Name $drv -ErrorAction SilentlyContinue)) {{ Add-PrinterDriver -Name $drv -ErrorAction SilentlyContinue }}; " +
                $"if (-not (Get-PrinterPort -Name '{Esc(portName)}' -ErrorAction SilentlyContinue)) {{ Add-PrinterPort -Name '{Esc(portName)}' -PrinterHostAddress '{Esc(ippUrl)}' }}; " +
                $"if (-not (Get-Printer -Name '{Esc(safePrinterName)}' -ErrorAction SilentlyContinue)) {{ Add-Printer -Name '{Esc(safePrinterName)}' -DriverName $drv -PortName '{Esc(portName)}' }}";
        }
        else
        {
            portName = $"NitroQ_TCP_{cleanHost}_{effectivePort}";
            script =
                $"$ErrorActionPreference='Stop'; " +
                $"$drv='{Esc(safeDriver)}'; " +
                $"if (-not (Get-PrinterDriver -Name $drv -ErrorAction SilentlyContinue)) {{ Add-PrinterDriver -Name $drv -ErrorAction SilentlyContinue }}; " +
                $"if (-not (Get-PrinterPort -Name '{Esc(portName)}' -ErrorAction SilentlyContinue)) {{ Add-PrinterPort -Name '{Esc(portName)}' -PrinterHostAddress '{Esc(cleanHost)}' -PortNumber {effectivePort} }}; " +
                $"if (-not (Get-Printer -Name '{Esc(safePrinterName)}' -ErrorAction SilentlyContinue)) {{ Add-Printer -Name '{Esc(safePrinterName)}' -DriverName $drv -PortName '{Esc(portName)}' }}";
        }

        var (exitCode, err) = await RunElevatedPowerShellAsync(script);
        if (exitCode != 0)
        {
            return (false, err ?? "Could not add network printer. Administrator approval and a compatible printer driver are required.");
        }

        var installed = await GetInstalledPrintersAsync();
        if (installed.Any(p => string.Equals(p.Name, safePrinterName, StringComparison.OrdinalIgnoreCase)))
        {
            return (true, null);
        }

        return (false, $"Windows did not finish registering \"{safePrinterName}\". Check the selected driver or use Windows Printer Settings.");
    }

    public async Task<(bool Success, string? Error)> ConnectSharedPrinterAsync(string uncPath)
    {
        var cleanUnc = uncPath?.Trim() ?? string.Empty;
        if (!PrinterValidation.IsValidUncPrinterPath(cleanUnc))
            return (false, @"Enter a valid shared printer path like \\Office-PC\HPLaserJet.");

        // Attempt 1: Native user-level Point-and-Print connection (works cleanly for standard users when trusted)
        try
        {
            var psi = new ProcessStartInfo
            {
                FileName = "rundll32.exe",
                Arguments = $"printui.dll,PrintUIEntry /in /q /n \"{cleanUnc}\"",
                UseShellExecute = false,
                CreateNoWindow = true
            };
            using var proc = Process.Start(psi);
            if (proc != null)
            {
                using var cts = new CancellationTokenSource(12000);
                try { await proc.WaitForExitAsync(cts.Token); } catch { }
            }
        }
        catch { }

        var afterFirst = await GetInstalledPrintersAsync();
        if (afterFirst.Any(p => p.Name.Equals(cleanUnc, StringComparison.OrdinalIgnoreCase) ||
                                p.Name.EndsWith($"\\{cleanUnc.Split('\\').Last()}", StringComparison.OrdinalIgnoreCase)))
        {
            return (true, null);
        }

        // Attempt 2: Elevated Add-Printer -ConnectionName (adds shared printer when Windows requires admin approval)
        var escapedUnc = cleanUnc.Replace("'", "''");
        var script = $"$ErrorActionPreference='Stop'; Add-Printer -ConnectionName '{escapedUnc}'";
        var (exitCode, err) = await RunElevatedPowerShellAsync(script);
        if (exitCode == 0)
        {
            return (true, null);
        }

        return (false, err ?? $"Could not connect shared printer \"{cleanUnc}\". Ensure the host PC is online, password-protected sharing credentials are saved in Windows, and the printer driver is available.");
    }

    public async Task<(bool Success, string? Error)> RemovePrinterAsync(string printerName)
    {
        var cleanName = printerName?.Trim() ?? string.Empty;
        if (string.IsNullOrWhiteSpace(cleanName))
            return (false, "Printer name is required.");

        var lower = cleanName.ToLowerInvariant();
        if (lower.Contains("microsoft print to pdf") ||
            lower.Contains("microsoft xps") ||
            lower == "fax" ||
            lower.StartsWith("onenote"))
        {
            return (false, "Built-in Windows virtual printers cannot be removed here.");
        }

        if (cleanName.StartsWith(@"\\", StringComparison.Ordinal))
        {
            if (!PrinterValidation.IsValidUncPrinterPath(cleanName))
                return (false, "Invalid shared printer path.");
            try
            {
                var psi = new ProcessStartInfo
                {
                    FileName = "rundll32.exe",
                    Arguments = $"printui.dll,PrintUIEntry /dn /q /n \"{cleanName}\"",
                    UseShellExecute = false,
                    CreateNoWindow = true
                };
                using var proc = Process.Start(psi);
                if (proc != null) await proc.WaitForExitAsync();
            }
            catch { }
        }

        var escaped = cleanName.Replace("'", "''");
        var (exitCode, err) = await RunElevatedPowerShellAsync(
            $"$ErrorActionPreference='Stop'; Remove-Printer -Name '{escaped}' -ErrorAction SilentlyContinue");
        return exitCode == 0
            ? (true, null)
            : (false, err ?? $"Could not remove \"{cleanName}\".");
    }

    public async Task<PrintJobResponse> PrintPdfDirectAsync(
        string printerName,
        string documentName,
        byte[] pdfBytes,
        int copies = 1,
        bool landscape = false,
        string? pageRange = null,
        string? paperSize = null,
        bool fitToPage = true)
    {
        if (string.IsNullOrWhiteSpace(printerName))
            return new PrintJobResponse { Success = false, Error = "Please choose a printer." };
        if (pdfBytes.Length == 0)
            return new PrintJobResponse { Success = false, Printer = printerName, Error = "Document payload is empty." };

        var options = new AgentPrintOptions
        {
            Copies = Math.Clamp(copies, 1, 99),
            Orientation = landscape ? "landscape" : "portrait",
            PaperSize = string.IsNullOrWhiteSpace(paperSize) ? "A4" : paperSize,
            PageRange = string.IsNullOrWhiteSpace(pageRange) ? null : pageRange.Trim(),
            FitToPage = fitToPage
        };
        if (!options.TryBuildSumatraPrintSettings(out var printSettings, out var optionError))
        {
            return new PrintJobResponse { Success = false, Printer = printerName, Error = optionError ?? "Invalid print options." };
        }

        var sumatraPath = ResolveSumatraPdfPath();
        if (string.IsNullOrWhiteSpace(sumatraPath) || !File.Exists(sumatraPath))
        {
            return new PrintJobResponse
            {
                Success = false,
                Printer = printerName,
                Error = "SumatraPDF rendering tool was not found next to NitroQ."
            };
        }

        var tempPdf = Path.Combine(Path.GetTempPath(), $"NitroQ_Direct_{Guid.NewGuid():N}.pdf");
        try
        {
            await File.WriteAllBytesAsync(tempPdf, pdfBytes);

            var psi = new ProcessStartInfo
            {
                FileName = sumatraPath,
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardError = true
            };
            psi.ArgumentList.Add("-print-to");
            psi.ArgumentList.Add(printerName);
            if (!string.IsNullOrWhiteSpace(printSettings))
            {
                psi.ArgumentList.Add("-print-settings");
                psi.ArgumentList.Add(printSettings);
            }
            psi.ArgumentList.Add("-silent");
            psi.ArgumentList.Add(tempPdf);

            using var proc = Process.Start(psi);
            if (proc == null)
            {
                return new PrintJobResponse { Success = false, Printer = printerName, Error = "Could not start local print engine." };
            }

            using var cts = new CancellationTokenSource(30000);
            await proc.WaitForExitAsync(cts.Token);

            if (proc.ExitCode == 0)
            {
                return new PrintJobResponse
                {
                    Success = true,
                    Printer = printerName,
                    Status = "SentToPrinter",
                    Message = $"Sent \"{documentName}\" to {printerName}.",
                    Verified = true
                };
            }

            var stderr = await proc.StandardError.ReadToEndAsync();
            return new PrintJobResponse
            {
                Success = false,
                Printer = printerName,
                Error = string.IsNullOrWhiteSpace(stderr) ? $"Printing exited with code {proc.ExitCode}." : stderr.Trim()
            };
        }
        catch (Exception ex)
        {
            return new PrintJobResponse { Success = false, Printer = printerName, Error = ex.Message };
        }
        finally
        {
            try { if (File.Exists(tempPdf)) File.Delete(tempPdf); } catch { }
        }
    }

    private static string? ResolveSumatraPdfPath()
    {
        var baseDir = AppContext.BaseDirectory;
        var candidates = new[]
        {
            Path.Combine(baseDir, "bin", "SumatraPDF.exe"),
            Path.Combine(baseDir, "..", "bin", "SumatraPDF.exe"),
            Path.Combine(baseDir, "..", "agent", "bin", "SumatraPDF.exe"),
            Path.GetFullPath(Path.Combine(baseDir, "..", "..", "..", "..", "bin", "SumatraPDF.exe")),
            Path.GetFullPath(Path.Combine(baseDir, "..", "..", "..", "..", "..", "bin", "SumatraPDF.exe"))
        };
        return candidates.FirstOrDefault(File.Exists);
    }

    private static async Task<(int ExitCode, string? Error)> RunElevatedPowerShellAsync(string script)
    {
        try
        {
            var encoded = Convert.ToBase64String(Encoding.Unicode.GetBytes(script));
            var psi = new ProcessStartInfo
            {
                FileName = "powershell.exe",
                Arguments = $"-NoProfile -NonInteractive -EncodedCommand {encoded}",
                UseShellExecute = true,
                Verb = "runas",
                WindowStyle = ProcessWindowStyle.Hidden
            };
            using var proc = Process.Start(psi);
            if (proc == null) return (-1, "Could not launch elevated PowerShell.");
            await proc.WaitForExitAsync();
            return proc.ExitCode == 0
                ? (0, null)
                : (proc.ExitCode, $"Windows printer operation failed (code {proc.ExitCode}).");
        }
        catch (System.ComponentModel.Win32Exception ex) when (ex.NativeErrorCode == 1223)
        {
            return (1223, "Administrator permission prompt was canceled.");
        }
        catch (Exception ex)
        {
            return (-1, ex.Message);
        }
    }

    private static async Task<bool> ProbeTcpAsync(string host, int port, int timeoutMs)
    {
        try
        {
            using var client = new TcpClient();
            using var cts = new CancellationTokenSource(timeoutMs);
            await client.ConnectAsync(host, port, cts.Token);
            return client.Connected;
        }
        catch
        {
            return false;
        }
    }

    private static async Task<string?> TryResolveShortHostAsync(string ip)
    {
        try
        {
            var resolveTask = Dns.GetHostEntryAsync(ip);
            var delayTask = Task.Delay(260);
            if (await Task.WhenAny(resolveTask, delayTask) == resolveTask)
            {
                var entry = await resolveTask;
                var name = entry.HostName?.Split('.').FirstOrDefault();
                if (!string.IsNullOrWhiteSpace(name) && !string.Equals(name, ip, StringComparison.OrdinalIgnoreCase))
                {
                    return name;
                }
            }
        }
        catch { }
        return null;
    }

    private static async Task<List<string>> QueryPeerPrintSharesAsync(string serverIpOrHost)
    {
        var shares = new List<string>();
        if (!PrinterValidation.IsValidHostOrIp(serverIpOrHost)) return shares;
        try
        {
            var psi = new ProcessStartInfo
            {
                FileName = "net.exe",
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true
            };
            psi.ArgumentList.Add("view");
            psi.ArgumentList.Add($@"\\{serverIpOrHost}");
            psi.ArgumentList.Add("/ALL");

            using var proc = Process.Start(psi);
            if (proc == null) return shares;
            using var cts = new CancellationTokenSource(2500);
            var output = await proc.StandardOutput.ReadToEndAsync(cts.Token);
            try { await proc.WaitForExitAsync(cts.Token); } catch { }

            foreach (var rawLine in output.Split('\n'))
            {
                var line = rawLine.TrimEnd();
                if (string.IsNullOrWhiteSpace(line)) continue;
                var idx = line.IndexOf(" Print ", StringComparison.OrdinalIgnoreCase);
                if (idx > 0)
                {
                    var shareName = line[..idx].Trim();
                    if (!string.IsNullOrWhiteSpace(shareName) &&
                        !shareName.EndsWith("$", StringComparison.Ordinal) &&
                        !shares.Contains(shareName, StringComparer.OrdinalIgnoreCase))
                    {
                        shares.Add(shareName);
                    }
                }
            }
        }
        catch { }
        return shares;
    }

    private static IEnumerable<string> GetLocalIPv4Addresses()
    {
        foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (nic.OperationalStatus != OperationalStatus.Up) continue;
            if (nic.NetworkInterfaceType is NetworkInterfaceType.Loopback or NetworkInterfaceType.Tunnel) continue;
            var desc = (nic.Description + " " + nic.Name).ToLowerInvariant();
            if (desc.Contains("virtualbox") || desc.Contains("vmware") || desc.Contains("hyper-v")) continue;

            foreach (var ua in nic.GetIPProperties().UnicastAddresses)
            {
                if (ua.Address.AddressFamily == AddressFamily.InterNetwork && !IPAddress.IsLoopback(ua.Address))
                {
                    yield return ua.Address.ToString();
                }
            }
        }
    }

    private static IEnumerable<IPAddress> GetLocalSubnetBroadcasts()
    {
        foreach (var ipStr in GetLocalIPv4Addresses())
        {
            if (IPAddress.TryParse(ipStr, out var addr))
            {
                var bytes = addr.GetAddressBytes();
                if (bytes.Length == 4)
                {
                    bytes[3] = 255;
                    yield return new IPAddress(bytes);
                }
            }
        }
    }

    private static bool IsLocalHostIp(string ip) =>
        GetLocalIPv4Addresses().Contains(ip, StringComparer.OrdinalIgnoreCase) || ip == "127.0.0.1";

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
