import '../models/print_record.dart';

/// Translates technical network, spooler, TLS, and rendering errors into clear,
/// everyday messages suitable for end users.
class UserFriendlyMessage {
  const UserFriendlyMessage._();

  static String formatError(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return 'Something went wrong while printing. Please try again.';
    }

    var msg = raw.trim();
    for (final prefix in const [
      'Exception:',
      'UnsupportedError:',
      'FormatException:',
      'HttpException:',
      'SocketException:',
      'HandshakeException:',
      'ArgumentError:',
    ]) {
      if (msg.startsWith(prefix)) {
        msg = msg.substring(prefix.length).trim();
      }
    }

    final lower = msg.toLowerCase();

    if (lower.contains('cellular data only') ||
        lower.contains('connect to your local wi-fi')) {
      return 'Phone is using mobile data. Connect to the same Wi-Fi as your printer.';
    }
    if (lower.contains('not connected to a network')) {
      return 'No Wi-Fi connection. Connect to Wi-Fi and try again.';
    }
    if (lower.contains('connector accepted the print request') ||
        lower.contains('outcome uncertain')) {
      return 'Sent to your PC, but confirmation timed out. Check the printer tray before reprinting.';
    }
    if (lower.contains('timed out') || lower.contains('timeout')) {
      return 'The printer or PC took too long to respond. Make sure it is awake and on the same Wi-Fi.';
    }
    if (lower.contains('cannot reach') ||
        lower.contains('connection refused') ||
        lower.contains('no route to host') ||
        lower.contains('failed host lookup') ||
        lower.contains('network is unreachable') ||
        lower.contains('os error') ||
        lower.contains('errno =') ||
        lower.contains('unreachable')) {
      return 'Could not connect to the printer or Windows PC. Make sure both are turned on and on the same Wi-Fi.';
    }
    if (lower.contains('handshake') ||
        lower.contains('certificate') ||
        lower.contains('fingerprint') ||
        lower.contains('tls')) {
      return 'Security check failed for this Windows PC. Open Print Hosts and pair the PC again.';
    }
    if (lower.contains('authentication failed') ||
        lower.contains('unauthorized') ||
        lower.contains('rejected print token') ||
        lower.contains('401')) {
      return 'Pairing with this Windows PC has expired. Open Print Hosts and pair again.';
    }
    if (lower.contains('does not advertise application/pdf') ||
        lower.contains('cannot process raw pdf')) {
      return 'This printer cannot print PDFs directly. Try printing through your Windows PC or Android Print Service.';
    }
    if (lower.contains('legacy binary excel') || lower.contains('.xls')) {
      return 'Old .xls Excel files cannot be printed directly. Save as .xlsx or PDF first.';
    }
    if (lower.contains('bengali text detected')) {
      return 'Bengali script needs to be exported to PDF first (from Word, Excel, or Docs) before printing.';
    }
    if (lower.contains('was not found on this windows host') ||
        lower.contains('printernotfound')) {
      return 'This printer was not found on the Windows PC. Make sure it is turned on and connected.';
    }
    if (lower.contains('sumatrapdf') ||
        lower.contains('render process') ||
        lower.contains('renderfailed')) {
      return 'Your Windows PC could not prepare this file for printing. Try converting it to a standard PDF first.';
    }
    if (lower.contains('already left the windows') ||
        lower.contains('notinspooler')) {
      return 'This document has already gone to the printer and cannot be paused or cancelled.';
    }
    if (lower.contains('saved printer no longer exists')) {
      return 'This saved printer was removed. Pick another printer to print.';
    }
    if (lower.contains('cached document') || lower.contains('payload is missing')) {
      return 'The saved copy of this document expired. Please pick the file again.';
    }
    if (lower.contains('unattended background scheduling') ||
        lower.contains('windows host printer')) {
      return 'Scheduled printing later works only with a paired Windows PC printer.';
    }
    if (lower.contains('paper out') || lower.contains('out of paper')) {
      return 'The printer is out of paper. Load paper and check the printer.';
    }
    if (lower.contains('paper jam')) {
      return 'Paper jam detected on the printer. Clear the paper path and resume.';
    }
    if (lower.contains('offline')) {
      return 'The printer appears offline. Turn it on and check its cable or Wi-Fi.';
    }
    if (lower.contains('direct smb spool pipe printing')) {
      return 'Turn on "Use Windows Print Connector" in this printer\'s settings to print via your Windows PC.';
    }

    // Strip parenthetical technical address/port/OS suffixes if any slipped through
    final stripped = msg
        .replaceAll(RegExp(r'\s*\([^)]*(?:errno|address|port|socket|http \d+|exception)[^)]*\)', caseSensitive: false), '')
        .trim();
    return stripped.isEmpty
        ? 'Could not complete the print request. Please check your printer and try again.'
        : stripped;
  }

  /// Returns a short, friendly status note for a history item, or `null` when
  /// the status badge and metadata line already explain everything cleanly.
  static String? formatHistoryNote(PrintRecord record) {
    if (record.isFailed) {
      return formatError(
        (record.errorMessage?.isNotEmpty == true)
            ? record.errorMessage
            : record.details,
      );
    }

    if (record.isOffline) {
      return 'Waiting to connect to ${record.destination}. It will print automatically once reachable.';
    }

    if (record.isPaused) {
      return 'Printing is paused. Tap Resume when ready.';
    }

    if (record.isCancelled) {
      return 'Printing was cancelled.';
    }

    if (record.isScheduled) {
      return 'Saved on Windows PC — it will print automatically at the scheduled time.';
    }

    final lower = record.details.trim().toLowerCase();
    if (lower.isEmpty) return null;

    if (lower.contains('unverified') ||
        lower.contains('check the printer') ||
        lower.contains('not independently verified') ||
        lower.contains('finished spooling')) {
      return 'Sent to the printer. Check the printer tray to confirm pages printed.';
    }

    // Hide technical spooler/IPP internal logs on already-succeeded/active cards
    if (lower.startsWith('job #') ||
        lower.startsWith('ipp #') ||
        lower.startsWith('ipp job id') ||
        lower.startsWith('submitting ') ||
        lower.contains('accepted by windows print spooler') ||
        lower.contains('confirmed printed by windows spooler')) {
      return null;
    }

    if (lower.contains('retry ')) {
      return 'Retrying connection automatically (${record.retryCount}/${record.maxRetries}).';
    }

    return formatError(record.details);
  }
}
