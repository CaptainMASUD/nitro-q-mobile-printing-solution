using System.Globalization;
using System.Windows;
using System.Windows.Data;
using System.Windows.Media;

namespace UniversalPrint.Host.Converters;

public class BoolToVisibilityConverter : IValueConverter
{
    public bool Invert { get; set; }

    public object Convert(object value, Type targetType, object parameter, CultureInfo culture)
    {
        bool b = value is true;
        if (Invert) b = !b;
        return b ? Visibility.Visible : Visibility.Collapsed;
    }

    public object ConvertBack(object value, Type targetType, object parameter, CultureInfo culture) =>
        throw new NotImplementedException();
}

public class StatusToColorConverter : IValueConverter
{
    private static readonly SolidColorBrush GreenBrush = new((System.Windows.Media.Color)System.Windows.Media.ColorConverter.ConvertFromString("#10B981"));
    private static readonly SolidColorBrush RedBrush = new((System.Windows.Media.Color)System.Windows.Media.ColorConverter.ConvertFromString("#EF4444"));
    private static readonly SolidColorBrush AmberBrush = new((System.Windows.Media.Color)System.Windows.Media.ColorConverter.ConvertFromString("#F59E0B"));
    private static readonly SolidColorBrush SlateBrush = new((System.Windows.Media.Color)System.Windows.Media.ColorConverter.ConvertFromString("#94A3B8"));

    public object Convert(object value, Type targetType, object parameter, CultureInfo culture)
    {
        var str = value?.ToString()?.ToLowerInvariant() ?? "";
        if (str.Contains("running") || str.Contains("online") || str.Contains("healthy") || str.Contains("normal") || str.Contains("completed"))
        {
            return GreenBrush;
        }
        if (str.Contains("stopped") || str.Contains("error") || str.Contains("failed") || str.Contains("offline") || str.Contains("not installed"))
        {
            return RedBrush;
        }
        if (str.Contains("pending") || str.Contains("degraded") || str.Contains("warning") || str.Contains("spooled"))
        {
            return AmberBrush;
        }
        return SlateBrush;
    }

    public object ConvertBack(object value, Type targetType, object parameter, CultureInfo culture) =>
        throw new NotImplementedException();
}
