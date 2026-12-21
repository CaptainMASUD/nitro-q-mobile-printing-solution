using System.Runtime.InteropServices;

namespace UniversalPrint.Shared.Native;

public static partial class WinSpool
{
    public const int PRINTER_ENUM_DEFAULT = 0x00000001;
    public const int PRINTER_ENUM_LOCAL = 0x00000002;
    public const int PRINTER_ENUM_CONNECTIONS = 0x00000004;
    public const int PRINTER_ENUM_FAVORITE = 0x00000004;
    public const int PRINTER_ENUM_NAME = 0x00000008;
    public const int PRINTER_ENUM_REMOTE = 0x00000010;
    public const int PRINTER_ENUM_SHARED = 0x00000020;
    public const int PRINTER_ENUM_NETWORK = 0x00000040;

    public const int PRINTER_STATUS_PAUSED = 0x00000001;
    public const int PRINTER_STATUS_ERROR = 0x00000002;
    public const int PRINTER_STATUS_PENDING_DELETION = 0x00000004;
    public const int PRINTER_STATUS_PAPER_JAM = 0x00000008;
    public const int PRINTER_STATUS_PAPER_OUT = 0x00000010;
    public const int PRINTER_STATUS_MANUAL_FEED = 0x00000020;
    public const int PRINTER_STATUS_PAPER_PROBLEM = 0x00000040;
    public const int PRINTER_STATUS_OFFLINE = 0x00000080;
    public const int PRINTER_STATUS_IO_ACTIVE = 0x00001000;
    public const int PRINTER_STATUS_BUSY = 0x00002000;
    public const int PRINTER_STATUS_PRINTING = 0x00004000;
    public const int PRINTER_STATUS_OUTPUT_BIN_FULL = 0x00008000;
    public const int PRINTER_STATUS_NOT_AVAILABLE = 0x00001000;
    public const int PRINTER_STATUS_WAITING = 0x00002000;
    public const int PRINTER_STATUS_PROCESSING = 0x00004000;
    public const int PRINTER_STATUS_INITIALIZING = 0x00008000;
    public const int PRINTER_STATUS_WARMING_UP = 0x00010000;
    public const int PRINTER_STATUS_TONER_LOW = 0x00020000;
    public const int PRINTER_STATUS_NO_TONER = 0x00040000;
    public const int PRINTER_STATUS_PAGE_PUNT = 0x00080000;
    public const int PRINTER_STATUS_USER_INTERVENTION = 0x00100000;
    public const int PRINTER_STATUS_OUT_OF_MEMORY = 0x00200000;
    public const int PRINTER_STATUS_DOOR_OPEN = 0x00400000;
    public const int PRINTER_STATUS_SERVER_UNKNOWN = 0x00800000;
    public const int PRINTER_STATUS_POWER_SAVE = 0x01000000;

    public const int JOB_STATUS_PAUSED = 0x00000001;
    public const int JOB_STATUS_ERROR = 0x00000002;
    public const int JOB_STATUS_DELETING = 0x00000004;
    public const int JOB_STATUS_SPOOLING = 0x00000008;
    public const int JOB_STATUS_PRINTING = 0x00000010;
    public const int JOB_STATUS_OFFLINE = 0x00000020;
    public const int JOB_STATUS_PAPEROUT = 0x00000040;
    public const int JOB_STATUS_PRINTED = 0x00000080;
    public const int JOB_STATUS_DELETED = 0x00000100;
    public const int JOB_STATUS_BLOCKED_DEVQ = 0x00000200;
    public const int JOB_STATUS_USER_INTERVENTION = 0x00000400;
    public const int JOB_STATUS_RESTART = 0x00000800;
    public const int JOB_STATUS_COMPLETE = 0x00001000;

    public const uint JOB_CONTROL_PAUSE = 1;
    public const uint JOB_CONTROL_RESUME = 2;
    public const uint JOB_CONTROL_CANCEL = 3;
    public const uint JOB_CONTROL_RESTART = 4;
    public const uint JOB_CONTROL_DELETE = 5;
    public const uint JOB_CONTROL_SENT_TO_PRINTER = 6;
    public const uint JOB_CONTROL_LAST_PAGE_EJECTED = 7;

    public const ushort DC_DUPLEX = 7;
    public const ushort DC_PAPERNAMES = 16;
    public const ushort DC_COLORDEVICE = 32;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    public struct PRINTER_INFO_2
    {
        public string pServerName;
        public string pPrinterName;
        public string pShareName;
        public string pPortName;
        public string pDriverName;
        public string pComment;
        public string pLocation;
        public IntPtr pDevMode;
        public string pSepFile;
        public string pPrintProcessor;
        public string pDatatype;
        public string pParameters;
        public IntPtr pSecurityDescriptor;
        public uint Attributes;
        public uint Priority;
        public uint DefaultPriority;
        public uint StartTime;
        public uint UntilTime;
        public uint Status;
        public uint cJobs;
        public uint AveragePPM;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    public struct JOB_INFO_1
    {
        public uint JobId;
        public string pPrinterName;
        public string pMachineName;
        public string pUserName;
        public string pDocument;
        public string pDatatype;
        public string pStatus;
        public uint Status;
        public uint Priority;
        public uint Position;
        public uint TotalPages;
        public uint PagesPrinted;
        public SYSTEMTIME Submitted;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct SYSTEMTIME
    {
        public ushort wYear;
        public ushort wMonth;
        public ushort wDayOfWeek;
        public ushort wDay;
        public ushort wHour;
        public ushort wMinute;
        public ushort wSecond;
        public ushort wMilliseconds;

        public DateTime ToDateTime()
        {
            try
            {
                return new DateTime(wYear, wMonth, wDay, wHour, wMinute, wSecond, wMilliseconds, DateTimeKind.Utc);
            }
            catch
            {
                return DateTime.UtcNow;
            }
        }
    }

    [DllImport("winspool.drv", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern bool EnumPrinters(
        uint Flags,
        string? Name,
        uint Level,
        IntPtr pPrinterEnum,
        uint cbBuf,
        out uint pcbNeeded,
        out uint pcReturned);

    [DllImport("winspool.drv", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern bool GetDefaultPrinter(
        [Out] System.Text.StringBuilder pszBuffer,
        ref uint pcchBuffer);

    [DllImport("winspool.drv", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern bool SetDefaultPrinter(string pszPrinter);

    [DllImport("winspool.drv", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern bool OpenPrinter(
        string pPrinterName,
        out IntPtr phPrinter,
        IntPtr pDefault);

    [DllImport("winspool.drv", SetLastError = true)]
    public static extern bool ClosePrinter(IntPtr hPrinter);

    [DllImport("winspool.drv", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern bool EnumJobs(
        IntPtr hPrinter,
        uint FirstJob,
        uint NoJobs,
        uint Level,
        IntPtr pJob,
        uint cbBuf,
        out uint pcbNeeded,
        out uint pcReturned);

    [DllImport("winspool.drv", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern bool GetJob(
        IntPtr hPrinter,
        uint JobId,
        uint Level,
        IntPtr pJob,
        uint cbBuf,
        out uint pcbNeeded);

    [DllImport("winspool.drv", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern bool SetJob(
        IntPtr hPrinter,
        uint JobId,
        uint Level,
        IntPtr pJob,
        uint Command);

    [DllImport("winspool.drv", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern int DeviceCapabilities(
        string pDevice,
        string pPort,
        ushort fwCapability,
        IntPtr pOutput,
        IntPtr pDevMode);
}
