# Secure Connector Connectivity Design

## Intent

Make Universal Print discover and use Windows print hosts on a trusted LAN without subnet probing, while preserving IPP printing and Windows-driver rendering for host-based printers such as the HP LaserJet Pro M12a.

## Goals

- Use encrypted, authenticated connector requests with certificate fingerprint validation.
- Pair each Android installation once and store its device token in platform secure storage.
- Discover connector hosts with a bounded multicast announcement protocol; keep manual host entry as a fallback.
- Diagnose Wi-Fi, TCP, TLS/health, authentication, queue, renderer, and spooler acceptance separately.
- Restrict HTTP.sys reservations and Windows Firewall rules to the configured ports, account, profiles, and trusted remote ranges.
- Preserve existing saved hosts/printers and IPP behavior.

## Non-goals

- Expose the connector to the public Internet.
- Change Windows network profiles automatically.
- Claim physical paper output from spooler acceptance.
- Replace the installed Windows printer driver.

## Constraints

- Android target SDK remains 36. Android 16 therefore uses `INTERNET` for LAN access; the API-37 `ACCESS_LOCAL_NETWORK` runtime permission must not be declared until the project targets SDK 37.
- Cleartext remains available only for direct legacy IPP printers. Windows connector traffic defaults to HTTPS.
- A self-signed connector certificate is accepted only when its SHA-256 fingerprint matches the fingerprint shown by the Windows setup; certificate verification is never globally disabled.
- Pairing codes are short-lived and exchanged only over the pinned TLS connection.

## Approaches

1. Keep the shared bearer token and HTTP transport. Smallest change, but it fails the encrypted transport, per-device revocation, and secure pairing requirements.
2. Use HTTPS with a connector certificate fingerprint plus per-device pairing tokens, and multicast discovery containing only non-sensitive host metadata. Selected because it works without a public CA or unrestricted scanning and supports revocation.
3. Use mutual TLS with a private CA. Strong, but certificate issuance and Android client-key lifecycle are too burdensome for the intended office setup.

## Architecture

The Windows setup creates a self-signed TLS certificate, binds it to the configured connector port through HTTP.sys, reserves only the HTTPS URL for the designated user, and creates scoped TCP and UDP discovery firewall rules. The connector advertises hostname, addresses, port, and certificate fingerprint over a private multicast group without exposing printer queues. The app validates the fingerprint during TLS, pairs with a one-time code, stores the returned device credential in secure storage, and uses it for authenticated health, printer, status, diagnostics, and print endpoints.

The Flutter networking layer owns URI construction, certificate pin validation, request authentication, discovery, and structured diagnostics. Android native code reports the active transport and acquires the multicast lock. The UI shows discovery and diagnostic stages independently.

## Failure behavior

- No Wi-Fi/VPN: stop before attempting a local connector and report the active transport.
- TCP failure: report host/port/firewall reachability.
- TLS mismatch: report the expected and presented fingerprint without accepting the certificate.
- HTTP 401: report unpaired/revoked credentials.
- Missing/offline queue: return the connector's 404/503 response.
- Renderer or spooler failure: return the exact server stage; never translate it into a network timeout.

