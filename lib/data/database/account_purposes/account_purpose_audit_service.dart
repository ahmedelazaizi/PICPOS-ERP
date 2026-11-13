// WP3a — خدمة فحص أغراض الحسابات + نداء الإقلاع (وضع «تقرير فقط»).
//
// لا سلوك يتغيّر: لا رمي، لا منع، لا كتابة. السجلّ `[ACCOUNT-AUDIT]` فقط.
// `isConfigurationValid()` هو مدخل بوّابة الإقلاع القادمة (WP3b).
import 'package:flutter/foundation.dart' show debugPrint;

import '../../../core/logging/diagnostic_logger.dart';
import '../database.dart';
import 'account_purpose_audit.dart';

class AccountPurposeAuditService {
  final AppDatabase _db;
  const AccountPurposeAuditService(this._db);

  Future<AccountPurposeAuditReport> run() => AccountPurposeAudit.run(_db);

  /// لبوّابة الإقلاع المستقبلية: لا أخطاء على أغراض إلزامية.
  Future<bool> isConfigurationValid() async =>
      (await run()).isConfigurationValid;
}

/// يُنادى من الإقلاع (غير العميل) بعد `syncDefaultAccounts` و
/// `ensureStagedTransferAccounts`. يسجّل ملخّصاً موجزاً ويعيد التقرير.
/// لا يرمي أبداً (الفشل يُسجَّل فقط).
Future<AccountPurposeAuditReport?> logAccountPurposeAuditAtStartup(
  AppDatabase db,
) async {
  try {
    final report = await AccountPurposeAuditService(db).run();
    final line = report.summaryLine();
    debugPrint('[ACCOUNT-AUDIT] $line');
    await DiagnosticLogger.log('ACCOUNT-AUDIT', line);
    return report;
  } catch (e) {
    debugPrint('[ACCOUNT-AUDIT] audit failed (report-only, ignored): $e');
    return null;
  }
}
