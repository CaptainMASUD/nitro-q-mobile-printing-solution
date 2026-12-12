using System.Text;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using UniversalPrint.Agent.Configuration;
using UniversalPrint.Agent.Spooler;
using UniversalPrint.Shared.Models;
using Xunit;

namespace UniversalPrint.Agent.Tests;

public class SpoolerTests
{
    private readonly IOptions<AgentOptions> _options = Options.Create(new AgentOptions());

    [Fact]
    public async Task PrintPdfAsync_RejectsEmptyStream()
    {
        var service = new WindowsPrintService(_options, NullLogger<WindowsPrintService>.Instance);
        using var emptyStream = new MemoryStream();

        var result = await service.PrintPdfAsync("HP LaserJet Pro M12a", "Empty Job", emptyStream, 0);

        Assert.False(result.Success);
        Assert.Contains("empty", result.Error, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public async Task PrintPdfAsync_RejectsNonPdfBytes()
    {
        var service = new WindowsPrintService(_options, NullLogger<WindowsPrintService>.Instance);
        var bytes = Encoding.UTF8.GetBytes("THIS IS PLAIN TEXT NOT A PDF");
        using var stream = new MemoryStream(bytes);

        var result = await service.PrintPdfAsync("NonExistentPrinter123", "Text Doc", stream, bytes.Length);

        Assert.False(result.Success);
        // Either printer not found or invalid PDF
        Assert.NotNull(result.Error);
    }

    [Fact]
    public async Task PrintPdfAsync_RejectsCorruptPdfHeader()
    {
        var service = new WindowsPrintService(_options, NullLogger<WindowsPrintService>.Instance);
        // Get an existing printer or dummy
        var printers = await service.GetPrintersAsync();
        if (printers.Count > 0)
        {
            var target = printers[0].Name;
            var invalidHeader = Encoding.UTF8.GetBytes("INVALID_HEADER_1234567890");
            using var stream = new MemoryStream(invalidHeader);

            var result = await service.PrintPdfAsync(target, "Bad Header Doc", stream, invalidHeader.Length);

            Assert.False(result.Success);
            Assert.Contains("valid PDF", result.Error, StringComparison.OrdinalIgnoreCase);
        }
    }

    [Fact]
    public async Task GetPrinterStatusAsync_ReturnsNotFoundForMissingPrinter()
    {
        var service = new WindowsPrintService(_options, NullLogger<WindowsPrintService>.Instance);

        var status = await service.GetPrinterStatusAsync("Definitely_Non_Existent_Printer_XYZ_999");

        Assert.False(status.IsOnline);
        Assert.Equal("NotFound", status.PrinterStatus);
    }

    [Fact]
    public async Task GetPrintersAsync_ReturnsListWithoutExceptions()
    {
        var service = new WindowsPrintService(_options, NullLogger<WindowsPrintService>.Instance);

        var printers = await service.GetPrintersAsync();

        Assert.NotNull(printers);
        // If printers are installed on Windows, they should have valid names
        foreach (var p in printers)
        {
            Assert.False(string.IsNullOrWhiteSpace(p.Name));
            Assert.NotNull(p.Status);
        }
    }

    [Fact]
    public void AgentPrintOptions_BuildsExpectedSumatraSettings()
    {
        var opts = new AgentPrintOptions
        {
            Copies = 3,
            PageRange = "1-3, 5",
            Orientation = "landscape",
            PaperSize = "letter",
            FitToPage = true
        };

        var ok = opts.TryBuildSumatraPrintSettings(out var settings, out var err);

        Assert.True(ok);
        Assert.Null(err);
        Assert.Equal("1-3,5,landscape,paper=letter,fit,3x", settings);
    }

    [Theory]
    [InlineData("1-3;calc.exe")]
    [InlineData("5-2")]
    [InlineData("0")]
    [InlineData("-1")]
    public void AgentPrintOptions_RejectsMalformedOrUnsafePageRanges(string badRange)
    {
        var opts = new AgentPrintOptions { PageRange = badRange };

        var ok = opts.TryBuildSumatraPrintSettings(out var settings, out var err);

        Assert.False(ok);
        Assert.Null(settings);
        Assert.NotNull(err);
    }

    [Fact]
    public async Task PrintPdfAsync_RejectsInvalidPrintOptionsBeforeRunningRenderer()
    {
        var service = new WindowsPrintService(_options, NullLogger<WindowsPrintService>.Instance);
        var pdf = Encoding.ASCII.GetBytes("%PDF-1.4\n%%EOF");
        using var stream = new MemoryStream(pdf);

        var result = await service.PrintPdfAsync(
            "AnyPrinter",
            "Bad Options",
            stream,
            pdf.Length,
            new AgentPrintOptions { Copies = 120 });

        Assert.False(result.Success);
        Assert.Contains("copies", result.Error, StringComparison.OrdinalIgnoreCase);
    }
}
