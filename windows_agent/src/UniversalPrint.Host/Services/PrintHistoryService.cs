using System.IO;
using System.Text.Json;
using UniversalPrint.Shared.Common;
using UniversalPrint.Shared.Models;

namespace UniversalPrint.Host.Services;

public interface IPrintHistoryService
{
    Task<List<PrintJobRecord>> GetHistoryAsync(bool includeAgentIpc = true);
    Task RecordJobAsync(PrintJobRecord record);
    Task<JobControlResponse> ControlJobAsync(string jobId, string action);
    Task ClearHistoryAsync();
}

public class PrintHistoryService : IPrintHistoryService
{
    private readonly IAgentClient _agentClient;
    private readonly string _historyFilePath;
    private readonly object _lock = new();

    public PrintHistoryService(IAgentClient agentClient, string? dataDirectory = null)
    {
        _agentClient = agentClient;
        var dataDir = !string.IsNullOrWhiteSpace(dataDirectory)
            ? dataDirectory
            : Environment.ExpandEnvironmentVariables(AgentConstants.DefaultDataDirectory);
        try
        {
            Directory.CreateDirectory(dataDir);
            var probe = Path.Combine(dataDir, ".write_test");
            File.WriteAllText(probe, "");
            File.Delete(probe);
        }
        catch
        {
            dataDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "UniversalPrintAgent");
            Directory.CreateDirectory(dataDir);
        }
        _historyFilePath = Path.Combine(dataDir, AgentConstants.PrintHistoryFileName);
    }

    public async Task<List<PrintJobRecord>> GetHistoryAsync(bool includeAgentIpc = true)
    {
        if (includeAgentIpc)
        {
            var remote = await _agentClient.GetPrintJobsAsync();
            if (remote.Count > 0)
            {
                return remote.OrderByDescending(j => j.SubmittedAt).ToList();
            }
        }

        return await Task.Run(() =>
        {
            lock (_lock)
            {
                try
                {
                    if (File.Exists(_historyFilePath))
                    {
                        var json = File.ReadAllText(_historyFilePath);
                        var list = JsonSerializer.Deserialize<List<PrintJobRecord>>(json);
                        if (list != null)
                        {
                            return list.OrderByDescending(j => j.SubmittedAt).ToList();
                        }
                    }
                }
                catch
                {
                    // ignore
                }
                return [];
            }
        });
    }

    public async Task RecordJobAsync(PrintJobRecord record)
    {
        await Task.Run(() =>
        {
            lock (_lock)
            {
                try
                {
                    var list = new List<PrintJobRecord>();
                    if (File.Exists(_historyFilePath))
                    {
                        var json = File.ReadAllText(_historyFilePath);
                        list = JsonSerializer.Deserialize<List<PrintJobRecord>>(json) ?? [];
                    }

                    list.Insert(0, record);
                    if (list.Count > 200)
                    {
                        list = list.Take(200).ToList();
                    }

                    var serialized = JsonSerializer.Serialize(list, new JsonSerializerOptions { WriteIndented = true });
                    File.WriteAllText(_historyFilePath, serialized);
                }
                catch
                {
                    // ignore
                }
            }
        });
    }

    public Task<JobControlResponse> ControlJobAsync(string jobId, string action) =>
        _agentClient.ControlPrintJobAsync(jobId, action);

    public async Task ClearHistoryAsync()
    {
        await _agentClient.ClearPrintJobsAsync();
        await Task.Run(() =>
        {
            lock (_lock)
            {
                try
                {
                    if (File.Exists(_historyFilePath))
                    {
                        File.Delete(_historyFilePath);
                    }
                }
                catch
                {
                    // ignore
                }
            }
        });
    }
}
