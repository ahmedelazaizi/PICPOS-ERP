import 'dart:convert';

import '../../core/config/maintenance_setting_keys.dart';
import '../../data/database/database.dart';

class MaintenanceLogEntry {
  const MaintenanceLogEntry({
    required this.at,
    required this.by,
    required this.operation,
    required this.counts,
    this.backup,
  });

  final DateTime at;
  final String by;
  final String operation;
  final Map<String, int> counts;
  final String? backup;

  Map<String, Object?> toJson() => {
        'at': at.toIso8601String(),
        'by': by,
        'operation': operation,
        'counts': counts,
        'backup': backup,
      };

  static MaintenanceLogEntry? tryParse(Object? json) {
    if (json is! Map) return null;
    final at = DateTime.tryParse('${json['at']}');
    if (at == null) return null;
    final counts = json['counts'];
    return MaintenanceLogEntry(
      at: at,
      by: '${json['by'] ?? ''}',
      operation: '${json['operation'] ?? ''}',
      counts: {
        if (counts is Map)
          for (final e in counts.entries)
            if (e.value is num) '${e.key}': (e.value as num).toInt(),
      },
      backup: json['backup'] as String?,
    );
  }
}

Future<List<Object?>> _raw(AppDatabase db) async {
  final text = await db.getSettingValue(kMaintenanceLogSettingKey);
  if (text == null || text.trim().isEmpty) return [];
  try {
    final decoded = jsonDecode(text);
    // A value that is not our list is kept as it is, inside the list.
    return decoded is List ? decoded : [decoded];
  } on FormatException {
    return [text];
  }
}

Future<List<MaintenanceLogEntry>> readMaintenanceLog(AppDatabase db) async => [
      for (final e in await _raw(db)) ?MaintenanceLogEntry.tryParse(e),
    ];

/// Appends inside the caller's transaction, so the record and the work are
/// saved together or not at all.
Future<void> appendMaintenanceLog(
        AppDatabase db, MaintenanceLogEntry entry) async =>
    db.setSetting(kMaintenanceLogSettingKey,
        jsonEncode([...await _raw(db), entry.toJson()]));
