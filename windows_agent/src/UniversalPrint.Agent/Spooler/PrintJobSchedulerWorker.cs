using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using UniversalPrint.Agent.Configuration;

namespace UniversalPrint.Agent.Spooler;

public sealed class PrintJobSchedulerWorker : BackgroundService
{
    private readonly PrintJobQueueService _queueService;
    private readonly AgentOptions _options;
    private readonly ILogger<PrintJobSchedulerWorker> _logger;

    public PrintJobSchedulerWorker(
        PrintJobQueueService queueService,
        IOptions<AgentOptions> options,
        ILogger<PrintJobSchedulerWorker> logger)
    {
        _queueService = queueService;
        _options = options.Value;
        _logger = logger;
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        var tickMs = Math.Clamp(_options.SchedulerTickMs, 250, 5000);
        _logger.LogInformation("PrintJobSchedulerWorker started (tick interval: {TickMs}ms).", tickMs);

        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                await _queueService.ProcessTickAsync(stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Unhandled error inside PrintJobSchedulerWorker tick.");
            }

            try
            {
                await _queueService.WakeSignal.WaitAsync(tickMs, stoppingToken);
            }
            catch (OperationCanceledException)
            {
                break;
            }
        }
    }
}
