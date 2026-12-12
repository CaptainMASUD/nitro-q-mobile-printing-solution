import 'dart:convert';

class PrintRecord {
  const PrintRecord({
    required this.id,
    required this.fileName,
    required this.destination,
    required this.date,
    required this.status,
    this.details = '',
  });

  final String id;
  final String fileName;
  final String destination;
  final DateTime date;
  final String status;
  final String details;

  PrintRecord copyWith({
    String? status,
    String? details,
  }) =>
      PrintRecord(
        id: id,
        fileName: fileName,
        destination: destination,
        date: date,
        status: status ?? this.status,
        details: details ?? this.details,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'fileName': fileName,
        'destination': destination,
        'date': date.toIso8601String(),
        'status': status,
        'details': details,
      };

  factory PrintRecord.fromJson(Map<String, dynamic> m) => PrintRecord(
        id: m['id'] as String,
        fileName: m['fileName'] as String,
        destination: m['destination'] as String,
        date: DateTime.parse(m['date'] as String),
        status: m['status'] as String,
        details: m['details'] as String? ?? '',
      );

  static List<PrintRecord> decodeAll(String? raw) {
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((item) => PrintRecord.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static String encodeAll(List<PrintRecord> records) =>
      jsonEncode(records.map((e) => e.toJson()).toList());
}
