using System.Text.RegularExpressions;

namespace UniversalPrint.Shared.Models;

/// <summary>
/// Per-job print settings supplied by mobile clients on POST /print.
/// </summary>
public sealed partial class AgentPrintOptions
{
    public int Copies { get; init; } = 1;
    public string? PageRange { get; init; }
    public string? Orientation { get; init; }
    public string? PaperSize { get; init; }
    public bool FitToPage { get; init; } = true;

    [GeneratedRegex(@"^\d+(?:\s*-\s*\d+)?$", RegexOptions.Compiled)]
    private static partial Regex TokenRegex();

    /// <summary>
    /// Validates all fields strictly and builds a SumatraPDF -print-settings string.
    /// </summary>
    public bool TryBuildSumatraPrintSettings(out string? printSettings, out string? validationError)
    {
        printSettings = null;
        validationError = null;

        if (Copies < 1 || Copies > 99)
        {
            validationError = "Invalid copies value. Expected an integer between 1 and 99.";
            return false;
        }

        var tokens = new List<string>();

        if (!string.IsNullOrWhiteSpace(PageRange) &&
            !string.Equals(PageRange.Trim(), "all", StringComparison.OrdinalIgnoreCase))
        {
            var rawParts = PageRange.Split(',', StringSplitOptions.TrimEntries);
            var normalizedParts = new List<string>();
            foreach (var part in rawParts)
            {
                if (string.IsNullOrEmpty(part) || !TokenRegex().IsMatch(part))
                {
                    validationError = $"Invalid pageRange token '{part}'. Expected comma-separated pages or ranges like '1-3,5'.";
                    return false;
                }

                if (part.Contains('-'))
                {
                    var bounds = part.Split('-', StringSplitOptions.TrimEntries);
                    if (!int.TryParse(bounds[0], out var start) ||
                        !int.TryParse(bounds[1], out var end) ||
                        start < 1 || end > 9999 || end < start)
                    {
                        validationError = $"Invalid pageRange '{part}'. Start must be >= 1 and <= end (max 9999).";
                        return false;
                    }
                    normalizedParts.Add($"{start}-{end}");
                }
                else
                {
                    if (!int.TryParse(part, out var page) || page < 1 || page > 9999)
                    {
                        validationError = $"Invalid page '{part}'. Page number must be between 1 and 9999.";
                        return false;
                    }
                    normalizedParts.Add(page.ToString());
                }
            }

            if (normalizedParts.Count > 0)
            {
                tokens.Add(string.Join(",", normalizedParts));
            }
        }

        if (!string.IsNullOrWhiteSpace(Orientation))
        {
            switch (Orientation.Trim().ToLowerInvariant())
            {
                case "portrait":
                    tokens.Add("portrait");
                    break;
                case "landscape":
                    tokens.Add("landscape");
                    break;
                default:
                    validationError = "Invalid orientation. Expected 'portrait' or 'landscape'.";
                    return false;
            }
        }

        if (!string.IsNullOrWhiteSpace(PaperSize))
        {
            switch (PaperSize.Trim().ToLowerInvariant())
            {
                case "a4":
                    tokens.Add("paper=A4");
                    break;
                case "letter":
                    tokens.Add("paper=letter");
                    break;
                case "legal":
                    tokens.Add("paper=legal");
                    break;
                default:
                    validationError = "Invalid paperSize. Expected 'a4', 'letter', or 'legal'.";
                    return false;
            }
        }

        if (!FitToPage)
        {
            tokens.Add("noscale");
        }
        else if (tokens.Count > 0)
        {
            tokens.Add("fit");
        }

        if (Copies > 1)
        {
            tokens.Add($"{Copies}x");
        }

        printSettings = tokens.Count > 0 ? string.Join(",", tokens) : null;
        return true;
    }
}
