import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/backup_diagnostics.dart';

export '../database/backup_diagnostics.dart' show BackupAlert, BackupAlertKind;

/// سببُ آخر نسخةٍ احتياطيةٍ لم تُعتمَد (null بعد أي نجاح) — نافذةُ قراءةٍ للواجهة
/// حتى لا تستورد data/database مباشرةً (قاعدة D4-001). تُقرأ عند الفشل فقط.
final backupFailureReasonProvider =
    Provider<String? Function()>((ref) => () => BackupDiagnostics.lastFailure);

/// BLK-1 (م-6): التنبيهُ القائم على نسخةٍ فشلت؛ `null` = لا شيء.
final backupAlertProvider =
    Provider<ValueNotifier<BackupAlert?>>((ref) => BackupDiagnostics.alert);
