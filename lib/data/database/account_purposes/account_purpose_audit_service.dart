// WP3a/WP3b — خدمة فحص أغراض الحسابات + نداء الإقلاع.
//
// WP3b: الوضع الصارم (`account_config_strict`، الافتراضي مطفأ). في الإقلاع:
// إعدادٌ غير صالح تحت الوضع الصارم ⇒ سجلُّ ERROR + علَم
// [AccountConfigGate.commercialOperationBlocked]. **لا منع للعمليات بعد**
// (WP4). لا رمي ولا كتابة هنا أبداً.
import 'package:flutter/foundation.dart' show debugPrint;

import '../../../core/logging/diagnostic_logger.dart';
import '../database.dart';
import 'account_purpose_audit.dart';

class AccountPurposeAuditService {
  final AppDatabase _db;
  const AccountPurposeAuditService(this._db);

  Future<AccountPurposeAuditReport> run() => AccountPurposeAudit.run(_db);

  /// هل الوضع الصارم مفعَّل (إعداد `account_config_strict`)؟
  Future<bool> isStrictModeEnabled() => _db.isAccountConfigStrict();

  /// الإعداد صالح؟ الوضع العاديّ: لا أخطاء على أغراض إلزامية. الصارم: لا
  /// مشكلة على أيّ غرض (إلزاميّاً كان أم لا) ولا ربط بغرضٍ مجهول.
  /// [strict] `null` ⇒ يُقرأ الإعداد.
  Future<bool> isConfigurationValid({bool? strict}) async {
    final report = await run();
    final useStrict = strict ?? await isStrictModeEnabled();
    return useStrict ? report.isStrictlyValid : report.isConfigurationValid;
  }
}

/// يُنادى من الإقلاع (غير العميل) بعد `syncDefaultAccounts` و
/// `ensureStagedTransferAccounts` وإصلاح أغراض الحسابات. يسجّل ملخّصاً موجزاً
/// ويعيد التقرير، ويضبط [AccountConfigGate]. لا يرمي أبداً.
Future<AccountPurposeAuditReport?> logAccountPurposeAuditAtStartup(
  AppDatabase db,
) async {
  try {
    final service = AccountPurposeAuditService(db);
    final report = await service.run();
    final line = report.summaryLine();
    debugPrint('[ACCOUNT-AUDIT] $line');
    await DiagnosticLogger.log('ACCOUNT-AUDIT', line);
    final strict = await service.isStrictModeEnabled();
    final blocked = strict && !report.isStrictlyValid;
    AccountConfigGate.commercialOperationBlocked = blocked;
    AccountConfigGate.blockedReason = blocked ? line : null;
    if (blocked) {
      debugPrint('[ACCOUNT-AUDIT][ERROR] strict mode ON and the account '
          'configuration is invalid — commercialOperationBlocked=true: $line');
      await DiagnosticLogger.log('ACCOUNT-AUDIT-ERROR',
          'strict mode: commercialOperationBlocked=true — $line');
    }
    return report;
  } catch (e) {
    debugPrint('[ACCOUNT-AUDIT] audit failed (report-only, ignored): $e');
    return null;
  }
}
