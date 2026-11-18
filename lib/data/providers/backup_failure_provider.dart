import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/backup_diagnostics.dart';

/// سببُ آخر نسخةٍ احتياطيةٍ لم تُعتمَد (null بعد أي نجاح) — نافذةُ قراءةٍ للواجهة
/// حتى لا تستورد data/database مباشرةً (قاعدة D4-001). تُقرأ عند الفشل فقط.
final backupFailureReasonProvider =
    Provider<String? Function()>((ref) => () => BackupDiagnostics.lastFailure);
