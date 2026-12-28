using System.Text.Json;
using UniversalPrint.Agent.Spooler;
using UniversalPrint.Shared.Models;
using Xunit;

namespace UniversalPrint.Agent.Tests;

public class OfficeDocumentConverterTests
{
    [Fact]
    public void IsSupportedExtension_AllowsOfficeFormatsAndRejectsUnsafeTypes()
    {
        var converter = new OfficeDocumentConverter(@"Z:\NonExistent\soffice.exe");

        Assert.True(converter.IsSupportedExtension("report.docx"));
        Assert.True(converter.IsSupportedExtension("legacy.doc"));
        Assert.True(converter.IsSupportedExtension("notes.RTF"));
        Assert.True(converter.IsSupportedExtension("sheet.xlsx"));
        Assert.True(converter.IsSupportedExtension("sheet.xlsm"));
        Assert.True(converter.IsSupportedExtension("legacy.xls"));

        Assert.False(converter.IsSupportedExtension("script.exe"));
        Assert.False(converter.IsSupportedExtension("document.pdf"));
        Assert.False(converter.IsSupportedExtension(""));
    }

    [Fact]
    public async Task ConvertToPdfAsync_ReturnsUnavailableWhenSofficeMissing()
    {
        var converter = new OfficeDocumentConverter(@"Z:\NonExistent\soffice.exe");

        Assert.False(converter.IsAvailable);

        var result = await converter.ConvertToPdfAsync(new byte[] { 1, 2, 3, 4 }, "sample.doc");

        Assert.False(result.Success);
        Assert.True(result.ConverterUnavailable);
        Assert.False(result.UnsupportedFormat);
        Assert.Null(result.PdfBytes);
    }

    [Fact]
    public async Task ConvertToPdfAsync_RejectsEmptyOrUnsupportedFilesBeforeSpawningProcess()
    {
        var converter = new OfficeDocumentConverter(@"Z:\NonExistent\soffice.exe");

        var empty = await converter.ConvertToPdfAsync(Array.Empty<byte>(), "sample.docx");
        Assert.False(empty.Success);
        Assert.True(empty.UnsupportedFormat);

        var wrongExt = await converter.ConvertToPdfAsync(new byte[] { 1, 2, 3 }, "malware.bat");
        Assert.False(wrongExt.Success);
        Assert.True(wrongExt.UnsupportedFormat);
    }

    [Fact]
    public void HealthResponse_SerializesOfficeConversionAvailableFlag()
    {
        var health = new HealthResponse
        {
            Status = "healthy",
            Authenticated = true,
            OfficeConversionAvailable = true
        };

        var json = JsonSerializer.Serialize(health);
        Assert.Contains("\"officeConversionAvailable\":true", json);
    }
}
