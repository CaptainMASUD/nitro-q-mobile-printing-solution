using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using UniversalPrint.Agent.Configuration;

namespace UniversalPrint.Agent.Security;

public class CertificateService : ICertificateService
{
    private readonly AgentOptions _options;
    private readonly ILogger<CertificateService> _logger;
    private X509Certificate2? _cachedCertificate;
    private string? _cachedFingerprint;

    public CertificateService(IOptions<AgentOptions> options, ILogger<CertificateService> logger)
    {
        _options = options.Value;
        _logger = logger;
    }

    public X509Certificate2 GetOrCreateCertificate()
    {
        if (_cachedCertificate != null)
        {
            return _cachedCertificate;
        }

        var certPath = Path.Combine(_options.GetDataPath(), "connector_cert.pfx");

        if (File.Exists(certPath))
        {
            try
            {
                var bytes = File.ReadAllBytes(certPath);
                var loaded = X509CertificateLoader.LoadPkcs12(bytes, null, X509KeyStorageFlags.Exportable | X509KeyStorageFlags.PersistKeySet);
                if (loaded.NotAfter > DateTime.UtcNow.AddDays(30))
                {
                    _cachedCertificate = loaded;
                    _cachedFingerprint = ComputeSha256Fingerprint(loaded);
                    _logger.LogInformation("Loaded existing TLS certificate. SHA-256: {Fingerprint}", _cachedFingerprint);
                    return _cachedCertificate;
                }
                _logger.LogWarning("Existing TLS certificate is expired or expiring soon. Regenerating...");
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Failed to load existing TLS certificate from {Path}. Regenerating...", certPath);
            }
        }

        // Generate new self-signed certificate
        _logger.LogInformation("Generating new self-signed TLS certificate for Universal Print Agent...");
        var newCert = GenerateSelfSignedCertificate();
        
        try
        {
            var pfxBytes = newCert.Export(X509ContentType.Pfx);
            File.WriteAllBytes(certPath, pfxBytes);
            // Restrict file permissions
            ProtectFile(certPath);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Could not persist TLS certificate to {Path}", certPath);
        }

        _cachedCertificate = newCert;
        _cachedFingerprint = ComputeSha256Fingerprint(newCert);
        _logger.LogInformation("Generated new TLS certificate. SHA-256: {Fingerprint}", _cachedFingerprint);

        return _cachedCertificate;
    }

    public string GetCertificateSha256()
    {
        if (_cachedFingerprint == null)
        {
            GetOrCreateCertificate();
        }
        return _cachedFingerprint ?? string.Empty;
    }

    private static X509Certificate2 GenerateSelfSignedCertificate()
    {
        using var rsa = RSA.Create(2048);
        var subject = new X500DistinguishedName("CN=UniversalPrintConnector");
        var request = new CertificateRequest(subject, rsa, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);

        request.CertificateExtensions.Add(new X509KeyUsageExtension(
            X509KeyUsageFlags.DigitalSignature | X509KeyUsageFlags.KeyEncipherment,
            critical: true));

        request.CertificateExtensions.Add(new X509EnhancedKeyUsageExtension(
            [new Oid("1.3.6.1.5.5.7.3.1")], // Server Authentication
            critical: false));

        var sanBuilder = new SubjectAlternativeNameBuilder();
        sanBuilder.AddDnsName("localhost");
        sanBuilder.AddDnsName(Environment.MachineName);
        sanBuilder.AddIpAddress(IPAddress.Loopback);
        sanBuilder.AddIpAddress(IPAddress.IPv6Loopback);

        foreach (var ip in GetLocalIpv4Addresses())
        {
            sanBuilder.AddIpAddress(ip);
        }

        request.CertificateExtensions.Add(sanBuilder.Build());

        var notBefore = DateTimeOffset.UtcNow.AddDays(-1);
        var notAfter = DateTimeOffset.UtcNow.AddYears(5);

        using var tempCert = request.CreateSelfSigned(notBefore, notAfter);
        var pfxBytes = tempCert.Export(X509ContentType.Pfx);
        return X509CertificateLoader.LoadPkcs12(pfxBytes, null, X509KeyStorageFlags.Exportable | X509KeyStorageFlags.PersistKeySet);
    }

    private static string ComputeSha256Fingerprint(X509Certificate2 cert)
    {
        var hash = SHA256.HashData(cert.RawData);
        return string.Join(":", hash.Select(b => b.ToString("X2")));
    }

    private static IEnumerable<IPAddress> GetLocalIpv4Addresses()
    {
        var result = new List<IPAddress>();
        try
        {
            foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (ni.OperationalStatus != OperationalStatus.Up ||
                    ni.NetworkInterfaceType == NetworkInterfaceType.Loopback)
                {
                    continue;
                }

                var ipProps = ni.GetIPProperties();
                foreach (var addr in ipProps.UnicastAddresses)
                {
                    if (addr.Address.AddressFamily == AddressFamily.InterNetwork &&
                        !IPAddress.IsLoopback(addr.Address))
                    {
                        result.Add(addr.Address);
                    }
                }
            }
        }
        catch
        {
            // Ignore network discovery issues
        }
        return result;
    }

    private void ProtectFile(string path)
    {
        try
        {
            if (OperatingSystem.IsWindows())
            {
                var fileInfo = new FileInfo(path);
                var security = fileInfo.GetAccessControl();
                security.SetAccessRuleProtection(isProtected: true, preserveInheritance: false);

                var currentUser = System.Security.Principal.WindowsIdentity.GetCurrent().User;
                if (currentUser != null)
                {
                    security.AddAccessRule(new System.Security.AccessControl.FileSystemAccessRule(
                        currentUser,
                        System.Security.AccessControl.FileSystemRights.FullControl,
                        System.Security.AccessControl.AccessControlType.Allow));
                }

                // Add Administrators group
                var adminGroup = new System.Security.Principal.SecurityIdentifier(
                    System.Security.Principal.WellKnownSidType.BuiltinAdministratorsSid, null);
                security.AddAccessRule(new System.Security.AccessControl.FileSystemAccessRule(
                    adminGroup,
                    System.Security.AccessControl.FileSystemRights.FullControl,
                    System.Security.AccessControl.AccessControlType.Allow));

                fileInfo.SetAccessControl(security);
            }
        }
        catch (Exception ex)
        {
            _logger.LogDebug(ex, "Could not set explicit ACLs on {Path}. Using default filesystem permissions.", path);
        }
    }
}
