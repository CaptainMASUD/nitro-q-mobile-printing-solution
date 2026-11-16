using System.Security.Cryptography.X509Certificates;

namespace UniversalPrint.Agent.Security;

public interface ICertificateService
{
    X509Certificate2 GetOrCreateCertificate();
    string GetCertificateSha256();
}
