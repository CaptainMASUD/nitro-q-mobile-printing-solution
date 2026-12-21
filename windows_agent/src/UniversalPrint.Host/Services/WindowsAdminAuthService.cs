using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Windows;
using System.Windows.Interop;
using Microsoft.Win32.SafeHandles;
using Windows.Foundation;
using Windows.Security.Credentials.UI;
using WinRT;

namespace UniversalPrint.Host.Services;

public interface IWindowsAdminAuthService
{
    Task<(bool Authorized, string? AccountName, string? Error)> AuthorizeAdminAsync(
        string reason,
        CancellationToken ct = default);
}

/// <summary>
/// Authenticates Windows Administrators before sensitive security operations:
/// 1. When the signed-in user belongs to BUILTIN\Administrators (including UAC split tokens),
///    invokes the native Windows Hello desktop API (IUserConsentVerifierInterop.RequestVerificationForWindowAsync)
///    supporting Windows Hello PIN, fingerprint, and facial recognition.
/// 2. Falls back automatically to Windows Security password authentication via
///    CredUIPromptForWindowsCredentialsW (with mutually exclusive flags handled safely) +
///    LogonUserW and Administrators SID / split-token verification.
/// Credentials are verified in-memory using native Windows APIs and zeroed immediately.
/// </summary>
public sealed class WindowsAdminAuthService : IWindowsAdminAuthService
{
    private const uint CredUiWinGeneric = 0x00000001;
    private const uint CredUiWinEnumerateAdmins = 0x00000100;

    private const int ErrorSuccess = 0;
    private const int ErrorInvalidParameter = 87;
    private const int ErrorCancelled = 1223;
    private const int ErrorLogonFailure = 1326;
    private const uint ErrorAccessDenied = 5;

    private const int Logon32LogonInteractive = 2;
    private const int Logon32LogonNetwork = 3;
    private const int Logon32ProviderDefault = 0;
    private const int TokenLinkedToken = 19;

    private static readonly Guid IidUserConsentVerifierInterop =
        new("39E050C3-4E74-441A-8DC0-B81104DF949C");

    public async Task<(bool Authorized, string? AccountName, string? Error)> AuthorizeAdminAsync(
        string reason,
        CancellationToken ct = default)
    {
        if (!OperatingSystem.IsWindows())
        {
            return (false, null, "Native Windows Administrator authentication is only available on Windows.");
        }

        // Windows Hello verification is only accepted when the active interactive Windows user
        // is already a member of the local Administrators group (checking UAC linked token).
        if (IsCurrentUserAdministratorIncludingSplitToken())
        {
            var helloOutcome = await TryWindowsHelloConsentAsync(reason, ct);
            if (helloOutcome == HelloOutcome.Verified)
            {
                return (true, WindowsIdentity.GetCurrent().Name, null);
            }
            if (helloOutcome == HelloOutcome.Cancelled)
            {
                return (false, null, "Windows Hello verification was cancelled.");
            }
            // If Windows Hello is not configured, device absent, disabled by policy, or busy,
            // fall through to the native Windows administrator password credential dialog.
        }

        return await Task.Run(() => PromptAndVerifyAdminCredentials(reason), ct);
    }

    public enum HelloOutcome
    {
        Unavailable,
        Verified,
        Cancelled
    }

    /// <summary>
    /// Resolves whether native Windows Hello COM interop factory activation is available on this OS.
    /// Useful for diagnostics and automated tests without raising an interactive consent prompt.
    /// </summary>
    public static bool CanActivateUserConsentVerifierInterop()
    {
        if (!OperatingSystem.IsWindows()) return false;
        IntPtr hClassName = IntPtr.Zero;
        IntPtr factoryPtr = IntPtr.Zero;
        try
        {
            const string className = "Windows.Security.Credentials.UI.UserConsentVerifier";
            if (WindowsCreateString(className, className.Length, out hClassName) != 0)
            {
                return false;
            }
            var iid = IidUserConsentVerifierInterop;
            int hr = RoGetActivationFactory(hClassName, ref iid, out factoryPtr);
            return hr == 0 && factoryPtr != IntPtr.Zero;
        }
        catch
        {
            return false;
        }
        finally
        {
            if (factoryPtr != IntPtr.Zero) Marshal.Release(factoryPtr);
            if (hClassName != IntPtr.Zero) WindowsDeleteString(hClassName);
        }
    }

    private static async Task<HelloOutcome> TryWindowsHelloConsentAsync(
        string reason,
        CancellationToken ct)
    {
        try
        {
            ct.ThrowIfCancellationRequested();

            var availability = await UserConsentVerifier.CheckAvailabilityAsync().AsTask(ct);
            if (availability != UserConsentVerifierAvailability.Available)
            {
                return HelloOutcome.Unavailable;
            }

            var hwnd = ResolveOwnerWindowHandle();
            var promptText = BuildPromptReason(reason);

            var dispatcher = Application.Current?.Dispatcher;
            UserConsentVerificationResult result;
            if (dispatcher != null && !dispatcher.CheckAccess())
            {
                var opTask = await dispatcher.InvokeAsync(
                    () => RequestVerificationForWindowAsync(hwnd, promptText));
                result = await opTask.WaitAsync(ct);
            }
            else
            {
                result = await RequestVerificationForWindowAsync(hwnd, promptText).WaitAsync(ct);
            }

            return result switch
            {
                UserConsentVerificationResult.Verified => HelloOutcome.Verified,
                UserConsentVerificationResult.Canceled => HelloOutcome.Cancelled,
                // For DeviceNotPresent, NotConfiguredForUser, DisabledByPolicy, DeviceBusy, or RetriesExhausted,
                // allow seamless fallback to Windows Administrator password verification.
                _ => HelloOutcome.Unavailable
            };
        }
        catch (OperationCanceledException)
        {
            return HelloOutcome.Cancelled;
        }
        catch
        {
            return HelloOutcome.Unavailable;
        }
    }

    private static async Task<UserConsentVerificationResult> RequestVerificationForWindowAsync(
        IntPtr appWindow,
        string message)
    {
        IntPtr hClassName = IntPtr.Zero;
        IntPtr hMessage = IntPtr.Zero;
        IntPtr factoryPtr = IntPtr.Zero;
        IntPtr opPtr = IntPtr.Zero;

        try
        {
            const string className = "Windows.Security.Credentials.UI.UserConsentVerifier";
            Marshal.ThrowExceptionForHR(WindowsCreateString(className, className.Length, out hClassName));
            Marshal.ThrowExceptionForHR(WindowsCreateString(message, message.Length, out hMessage));

            var interopIid = IidUserConsentVerifierInterop;
            Marshal.ThrowExceptionForHR(RoGetActivationFactory(hClassName, ref interopIid, out factoryPtr));

            // IUserConsentVerifierInterop inherits IInspectable (6 vtable entries: 0..5).
            // Slot 6 is RequestVerificationForWindowAsync(HWND, HSTRING, REFIID, void**).
            var vtable = Marshal.ReadIntPtr(factoryPtr);
            var methodPtr = Marshal.ReadIntPtr(vtable, 6 * IntPtr.Size);
            var invoke = Marshal.GetDelegateForFunctionPointer<RequestVerificationForWindowDelegate>(methodPtr);

            var asyncOpIid = GuidGenerator.GetGUID(typeof(IAsyncOperation<UserConsentVerificationResult>));
            int hr = invoke(factoryPtr, appWindow, hMessage, ref asyncOpIid, out opPtr);
            Marshal.ThrowExceptionForHR(hr);

            var operation = MarshalInterface<IAsyncOperation<UserConsentVerificationResult>>.FromAbi(opPtr);
            return await operation.AsTask();
        }
        finally
        {
            if (opPtr != IntPtr.Zero) Marshal.Release(opPtr);
            if (factoryPtr != IntPtr.Zero) Marshal.Release(factoryPtr);
            if (hMessage != IntPtr.Zero) WindowsDeleteString(hMessage);
            if (hClassName != IntPtr.Zero) WindowsDeleteString(hClassName);
        }
    }

    private static IntPtr ResolveOwnerWindowHandle()
    {
        IntPtr hwnd = IntPtr.Zero;
        try
        {
            Application.Current?.Dispatcher.Invoke(() =>
            {
                if (Application.Current?.MainWindow != null)
                {
                    hwnd = new WindowInteropHelper(Application.Current.MainWindow).Handle;
                }
            });
        }
        catch
        {
            hwnd = IntPtr.Zero;
        }

        if (hwnd == IntPtr.Zero) hwnd = GetForegroundWindow();
        if (hwnd == IntPtr.Zero) hwnd = GetDesktopWindow();
        return hwnd;
    }

    private static string BuildPromptReason(string reason)
    {
        var clean = string.IsNullOrWhiteSpace(reason)
            ? "Approve this Windows Administrator security action."
            : reason.Trim();
        var full = $"NitroQ Admin Approval: {clean}";
        return full.Length > 512 ? full[..512] : full;
    }

    private static (bool Authorized, string? AccountName, string? Error) PromptAndVerifyAdminCredentials(string reason)
    {
        var hwnd = ResolveOwnerWindowHandle();
        var caption = "NitroQ - Windows Administrator Auth";
        if (caption.Length > 127) caption = caption[..127];

        var message = string.IsNullOrWhiteSpace(reason)
            ? "Enter Windows Administrator credentials to authorize this security action."
            : reason.Trim();
        if (message.Length > 1024) message = message[..1024];

        // CREDUIWIN_ENUMERATE_ADMINS (0x100) is mutually exclusive with CREDUIWIN_GENERIC (0x1).
        // Start with CREDUIWIN_ENUMERATE_ADMINS alone; if unsupported/rejected (e.g. code 87) or
        // unpackable, automatically fall back to CREDUIWIN_GENERIC alone for standard username/password entry.
        bool useGenericFallback = false;
        uint authError = 0;
        const int maxPasswordAttempts = 3;

        for (int attempt = 0; attempt < maxPasswordAttempts; attempt++)
        {
            var credInfo = new CREDUI_INFO
            {
                cbSize = Marshal.SizeOf<CREDUI_INFO>(),
                hwndParent = hwnd,
                pszCaptionText = caption,
                pszMessageText = useGenericFallback
                    ? $"{message}\n\nEnter a Windows Administrator username and password."
                    : message,
                hbmBanner = IntPtr.Zero
            };

            uint authPackage = 0;
            IntPtr outAuthBuffer = IntPtr.Zero;
            uint outAuthBufferSize = 0;
            bool save = false;
            uint flags = useGenericFallback ? CredUiWinGeneric : CredUiWinEnumerateAdmins;

            int result = CredUIPromptForWindowsCredentialsW(
                ref credInfo,
                authError,
                ref authPackage,
                IntPtr.Zero,
                0,
                out outAuthBuffer,
                out outAuthBufferSize,
                ref save,
                flags);

            if (result == ErrorCancelled)
            {
                return (false, null, "Administrator authentication was cancelled.");
            }

            if (result != ErrorSuccess || outAuthBuffer == IntPtr.Zero || outAuthBufferSize == 0)
            {
                if (!useGenericFallback && (result == ErrorInvalidParameter || result != ErrorSuccess))
                {
                    useGenericFallback = true;
                    authError = 0;
                    attempt--;
                    continue;
                }

                var winErr = result != ErrorSuccess
                    ? new Win32Exception(result).Message
                    : "Empty authentication buffer.";
                return (false, null, $"Windows authentication prompt failed (code {result}): {winErr}");
            }

            IntPtr userBuf = IntPtr.Zero;
            IntPtr domBuf = IntPtr.Zero;
            IntPtr pwdBuf = IntPtr.Zero;

            try
            {
                uint userLen = 256, domLen = 256, pwdLen = 256;
                userBuf = Marshal.AllocHGlobal((int)userLen * 2);
                domBuf = Marshal.AllocHGlobal((int)domLen * 2);
                pwdBuf = Marshal.AllocHGlobal((int)pwdLen * 2);

                if (!CredUnPackAuthenticationBufferW(
                        0,
                        outAuthBuffer,
                        outAuthBufferSize,
                        userBuf,
                        ref userLen,
                        domBuf,
                        ref domLen,
                        pwdBuf,
                        ref pwdLen))
                {
                    if (!useGenericFallback)
                    {
                        useGenericFallback = true;
                        authError = 0;
                        attempt--;
                        continue;
                    }
                    return (false, null, "Unable to read Windows authentication response.");
                }

                var rawUser = Marshal.PtrToStringUni(userBuf) ?? string.Empty;
                var rawDomain = Marshal.PtrToStringUni(domBuf) ?? string.Empty;
                var (user, domain) = SplitDomainAndUser(rawUser, rawDomain);

                if (string.IsNullOrWhiteSpace(user))
                {
                    authError = ErrorLogonFailure;
                    continue;
                }

                if (TryLogonAndVerifyAdmin(user, domain, pwdBuf, out var verifiedIdentity, out var isNonAdmin, out var logonErr))
                {
                    return (true, verifiedIdentity, null);
                }

                if (attempt + 1 >= maxPasswordAttempts)
                {
                    return (false, null, logonErr ?? "Windows administrator authentication failed.");
                }

                authError = isNonAdmin ? ErrorAccessDenied : ErrorLogonFailure;
            }
            finally
            {
                ZeroAndFreeHGlobal(userBuf, 512);
                ZeroAndFreeHGlobal(domBuf, 512);
                ZeroAndFreeHGlobal(pwdBuf, 512);

                if (outAuthBuffer != IntPtr.Zero)
                {
                    ZeroMemory(outAuthBuffer, (UIntPtr)outAuthBufferSize);
                    CoTaskMemFree(outAuthBuffer);
                }
            }
        }

        return (false, null, "Windows administrator authentication failed after maximum attempts.");
    }

    public static (string User, string Domain) SplitDomainAndUser(string rawUser, string rawDomain)
    {
        rawUser = rawUser?.Trim() ?? string.Empty;
        rawDomain = rawDomain?.Trim() ?? string.Empty;

        if (!string.IsNullOrWhiteSpace(rawDomain))
        {
            var slashIdx = rawUser.IndexOf('\\');
            if (slashIdx > 0 && slashIdx < rawUser.Length - 1)
            {
                return (rawUser[(slashIdx + 1)..].Trim(), rawDomain);
            }
            return (rawUser, rawDomain);
        }

        var idx = rawUser.IndexOf('\\');
        if (idx > 0 && idx < rawUser.Length - 1)
        {
            var prefix = rawUser[..idx].Trim();
            var name = rawUser[(idx + 1)..].Trim();
            return prefix == "."
                ? (name, Environment.MachineName)
                : (name, prefix);
        }

        if (rawUser.Contains('@'))
        {
            return (rawUser, string.Empty);
        }

        return (rawUser, Environment.MachineName);
    }

    private static bool TryLogonAndVerifyAdmin(
        string username,
        string domain,
        IntPtr passwordPtr,
        out string? verifiedAccount,
        out bool isNonAdmin,
        out string? error)
    {
        verifiedAccount = null;
        isNonAdmin = false;
        error = null;

        var ok = LogonUserW(
            username,
            string.IsNullOrWhiteSpace(domain) ? null : domain,
            passwordPtr,
            Logon32LogonInteractive,
            Logon32ProviderDefault,
            out var tokenHandle);

        if (!ok)
        {
            ok = LogonUserW(
                username,
                string.IsNullOrWhiteSpace(domain) ? null : domain,
                passwordPtr,
                Logon32LogonNetwork,
                Logon32ProviderDefault,
                out tokenHandle);
        }

        if (!ok || tokenHandle.IsInvalid)
        {
            var err = new Win32Exception(Marshal.GetLastWin32Error()).Message;
            error = $"Invalid Windows credentials: {err}";
            return false;
        }

        using (tokenHandle)
        {
            if (!IsTokenMemberOfAdministrators(tokenHandle.DangerousGetHandle()))
            {
                isNonAdmin = true;
                error = "The supplied Windows account does not belong to the local Administrators group.";
                return false;
            }

            using var identity = new WindowsIdentity(tokenHandle.DangerousGetHandle());
            verifiedAccount = identity.Name;
            return true;
        }
    }

    public static bool IsCurrentUserAdministratorIncludingSplitToken()
    {
        if (!OperatingSystem.IsWindows()) return false;
        try
        {
            using var current = WindowsIdentity.GetCurrent();
            return IsTokenMemberOfAdministrators(current.Token);
        }
        catch
        {
            return false;
        }
    }

    private static bool IsTokenMemberOfAdministrators(IntPtr tokenHandle)
    {
        if (tokenHandle == IntPtr.Zero) return false;

        using var id = new WindowsIdentity(tokenHandle);
        var principal = new WindowsPrincipal(id);
        if (principal.IsInRole(WindowsBuiltInRole.Administrator))
        {
            return true;
        }

        // Check UAC linked elevated token when current token is filtered (standard user with split admin token)
        int cb = IntPtr.Size;
        IntPtr linkedBuf = Marshal.AllocHGlobal(cb);
        try
        {
            if (GetTokenInformation(tokenHandle, TokenLinkedToken, linkedBuf, (uint)cb, out _))
            {
                IntPtr linkedHandle = Marshal.ReadIntPtr(linkedBuf);
                if (linkedHandle != IntPtr.Zero)
                {
                    try
                    {
                        using var linkedId = new WindowsIdentity(linkedHandle);
                        return new WindowsPrincipal(linkedId).IsInRole(WindowsBuiltInRole.Administrator);
                    }
                    finally
                    {
                        CloseHandle(linkedHandle);
                    }
                }
            }
        }
        catch { }
        finally
        {
            Marshal.FreeHGlobal(linkedBuf);
        }

        return false;
    }

    private static void ZeroAndFreeHGlobal(IntPtr ptr, int byteCount)
    {
        if (ptr == IntPtr.Zero) return;
        ZeroMemory(ptr, (UIntPtr)byteCount);
        Marshal.FreeHGlobal(ptr);
    }

    private static void ZeroMemory(IntPtr ptr, UIntPtr length)
    {
        int len = (int)Math.Min(length.ToUInt64(), int.MaxValue);
        for (int i = 0; i < len; i++)
        {
            Marshal.WriteByte(ptr, i, 0);
        }
    }

    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    private delegate int RequestVerificationForWindowDelegate(
        IntPtr thisPtr,
        IntPtr appWindow,
        IntPtr messageHString,
        ref Guid riid,
        out IntPtr asyncOperation);

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct CREDUI_INFO
    {
        public int cbSize;
        public IntPtr hwndParent;
        public string pszMessageText;
        public string pszCaptionText;
        public IntPtr hbmBanner;
    }

    [DllImport("credui.dll", CharSet = CharSet.Unicode)]
    private static extern int CredUIPromptForWindowsCredentialsW(
        ref CREDUI_INFO pUiInfo,
        uint dwAuthError,
        ref uint pulAuthPackage,
        IntPtr pvInAuthBuffer,
        uint ulInAuthBufferSize,
        out IntPtr ppvOutAuthBuffer,
        out uint pulOutAuthBufferSize,
        [MarshalAs(UnmanagedType.Bool)] ref bool pfSave,
        uint dwFlags);

    [DllImport("credui.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CredUnPackAuthenticationBufferW(
        uint dwFlags,
        IntPtr pAuthBuffer,
        uint cbAuthBuffer,
        IntPtr pszUserName,
        ref uint pcchMaxUserName,
        IntPtr pszDomainName,
        ref uint pcchMaxDomainName,
        IntPtr pszPassword,
        ref uint pcchMaxPassword);

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool LogonUserW(
        string lpszUsername,
        string? lpszDomain,
        IntPtr lpszPassword,
        int dwLogonType,
        int dwLogonProvider,
        out SafeAccessTokenHandle phToken);

    [DllImport("advapi32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetTokenInformation(
        IntPtr TokenHandle,
        int TokenInformationClass,
        IntPtr TokenInformation,
        uint TokenInformationLength,
        out uint ReturnLength);

    [DllImport("api-ms-win-core-winrt-l1-1-0.dll")]
    private static extern int RoGetActivationFactory(
        IntPtr activatableClassId,
        ref Guid iid,
        out IntPtr factory);

    [DllImport("api-ms-win-core-winrt-string-l1-1-0.dll", CharSet = CharSet.Unicode)]
    private static extern int WindowsCreateString(
        string sourceString,
        int length,
        out IntPtr hstring);

    [DllImport("api-ms-win-core-winrt-string-l1-1-0.dll")]
    private static extern int WindowsDeleteString(IntPtr hstring);

    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern IntPtr GetDesktopWindow();

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CloseHandle(IntPtr hObject);

    [DllImport("ole32.dll")]
    private static extern void CoTaskMemFree(IntPtr pv);
}
