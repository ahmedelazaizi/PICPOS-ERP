import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../../core/logging/diagnostic_logger.dart';

/// للعمل الاختياري فقط؛ أخطاء المال/المخزون يجب أن تنتشر إلى المعاملة الأم.
/// الالتقاط خارج المعاملة المتداخلة يعيد SAVEPOINT قبل متابعة PostgreSQL.
Future<bool> runNonFatal(
  GeneratedDatabase db,
  String label,
  Future<void> Function() action,
) async {
  try {
    await db.transaction(action);
    return true;
  } catch (error, stack) {
    debugPrint('[NONFATAL] $label rolled back: $error');
    await DiagnosticLogger.logError('NONFATAL', label, error, stack);
    return false;
  }
}
