import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import '../utils/user_friendly_error.dart';

enum JobAlertSeverity { info, success, warning, error }

class JobNotificationItem {
  const JobNotificationItem({
    required this.id,
    required this.jobId,
    required this.documentName,
    required this.printerName,
    required this.status,
    required this.title,
    required this.body,
    required this.timestamp,
    required this.severity,
    this.confirmedPrinted = false,
    this.isRead = false,
  });

  final String id;
  final String jobId;
  final String documentName;
  final String printerName;
  final String status;
  final String title;
  final String body;
  final DateTime timestamp;
  final JobAlertSeverity severity;
  final bool confirmedPrinted;
  final bool isRead;

  JobNotificationItem copyWith({bool? isRead}) => JobNotificationItem(
        id: id,
        jobId: jobId,
        documentName: documentName,
        printerName: printerName,
        status: status,
        title: title,
        body: body,
        timestamp: timestamp,
        severity: severity,
        confirmedPrinted: confirmedPrinted,
        isRead: isRead ?? this.isRead,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'jobId': jobId,
        'documentName': documentName,
        'printerName': printerName,
        'status': status,
        'title': title,
        'body': body,
        'timestamp': timestamp.toIso8601String(),
        'severity': severity.name,
        'confirmedPrinted': confirmedPrinted,
        'isRead': isRead,
      };

  factory JobNotificationItem.fromJson(Map<String, dynamic> m) =>
      JobNotificationItem(
        id: m['id'] as String,
        jobId: m['jobId'] as String? ?? '',
        documentName: m['documentName'] as String? ?? 'Document',
        printerName: m['printerName'] as String? ?? 'Printer',
        status: m['status'] as String? ?? 'Updated',
        title: m['title'] as String? ?? 'Print Job Update',
        body: m['body'] as String? ?? '',
        timestamp: DateTime.tryParse(m['timestamp'] as String? ?? '') ??
            DateTime.now(),
        severity: JobAlertSeverity.values.firstWhere(
          (s) => s.name == m['severity'],
          orElse: () => JobAlertSeverity.info,
        ),
        confirmedPrinted: m['confirmedPrinted'] == true,
        isRead: m['isRead'] == true,
      );

  static String encodeAll(List<JobNotificationItem> items) =>
      jsonEncode(items.map((e) => e.toJson()).toList());

  static List<JobNotificationItem> decodeAll(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => JobNotificationItem.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }
}

/// Bridges OS-level Android notifications cleanly with the in-app notification
/// center while degrading safely in tests or desktop environments.
class LocalNotificationService {
  const LocalNotificationService();

  static const MethodChannel _channel = MethodChannel('universal_print/jobs');

  Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('requestNotificationPermission') ??
          false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> dispatchOsNotification(JobNotificationItem item) async {
    if (!Platform.isAndroid) return false;
    try {
      final isAlert = item.severity == JobAlertSeverity.error ||
          item.severity == JobAlertSeverity.warning;
      return await _channel.invokeMethod<bool>('showNotification', {
            'id': item.jobId.hashCode & 0x7fffffff,
            'title': item.title,
            'body': item.body,
            'isAlert': isAlert,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  static JobNotificationItem buildTransitionAlert({
    required String jobId,
    required String documentName,
    required String printerName,
    required String status,
    required bool confirmedPrinted,
    String? errorMessage,
  }) {
    final lower = status.trim().toLowerCase();
    final String title;
    final String body;
    final JobAlertSeverity severity;

    if (lower == 'completed' || lower == 'printed') {
      severity = JobAlertSeverity.success;
      title = confirmedPrinted
          ? 'Print Completed'
          : 'Sent to Printer';
      body = confirmedPrinted
          ? '"$documentName" finished printing on $printerName.'
          : '"$documentName" was sent to $printerName. Check the printer tray to confirm pages printed.';
    } else if (lower == 'sent to printer' ||
        lower == 'senttoprinter' ||
        lower == 'accepted by printer') {
      severity = JobAlertSeverity.info;
      title = 'Sent to Printer';
      body =
          '"$documentName" was sent to $printerName. Check the printer tray to confirm pages printed.';
    } else if (lower == 'paused') {
      severity = JobAlertSeverity.warning;
      title = 'Print Paused';
      body = '"$documentName" is paused on $printerName.';
    } else if (lower == 'cancelled' || lower == 'canceled') {
      severity = JobAlertSeverity.warning;
      title = 'Print Cancelled';
      body = '"$documentName" on $printerName was cancelled.';
    } else if (lower == 'failed' || lower.contains('error')) {
      severity = JobAlertSeverity.error;
      title = 'Print Failed';
      final friendlyErr = (errorMessage != null && errorMessage.isNotEmpty)
          ? UserFriendlyMessage.formatError(errorMessage)
          : '';
      final errDetail = friendlyErr.isNotEmpty ? ' • $friendlyErr' : '';
      body = '"$documentName" failed on $printerName$errDetail';
    } else {
      severity = JobAlertSeverity.info;
      title = 'Print Status: $status';
      body = '"$documentName" on $printerName is $status.';
    }

    return JobNotificationItem(
      id: '${jobId}_$lower',
      jobId: jobId,
      documentName: documentName,
      printerName: printerName,
      status: status,
      title: title,
      body: body,
      timestamp: DateTime.now(),
      severity: severity,
      confirmedPrinted: confirmedPrinted,
    );
  }
}
