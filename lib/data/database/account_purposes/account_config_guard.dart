// WP3b — حارس إعداد الحسابات: الوضع الصارم + تحذير السقوط الصامت.
//
// • `getAccountByPurpose` يسقط صامتاً إلى الرمز الافتراضي حين لا ربط عاماً.
//   الآن يُسجَّل تحذيرٌ **مرةً واحدة لكل غرض**، ويرفض (استثناءٌ مُنمَّط)
//   **فقط** حين يكون الإعداد `account_config_strict` = `true` (الافتراضي: مطفأ).
// • [AccountConfigGate.commercialOperationBlocked] علَمٌ يضبطه الإقلاع؛ لا
//   أحد يمنع العمليات به بعد (WP4).
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;

import '../../../core/logging/diagnostic_logger.dart';
import '../database.dart';

// أجزاءُ `database.dart` تستعملها دون استيرادٍ جديدٍ فيه.
export '../../../core/edition/lite_wording.dart' show accountSetupMessage;

/// مفتاح الإعداد الذي يفعّل الوضع الصارم.
const String kAccountConfigStrictKey = 'account_config_strict';

/// يُرمى (في الوضع الصارم فقط) حين لا يوجد ربطٌ عامٌّ للغرض.
class AccountPurposeNotMappedException implements Exception {
  final String purpose;
  final String fallbackCode;
  const AccountPurposeNotMappedException(this.purpose, this.fallbackCode);

  @override
  String toString() =>
      'AccountPurposeNotMappedException: الغرض «$purpose» غير مربوطٌ بحساب '
      '(الرمز الافتراضي $fallbackCode لا يُستعمل في الوضع الصارم). '
      '${accountSetupMessage('اضبط الربط من إعدادات الحسابات ← ربط الحسابات.')}';
}

/// حالةُ الحارس على مستوى العملية.
class AccountConfigGate {
  AccountConfigGate._();

  /// يضبطه الإقلاع: صحيحٌ حين الوضع الصارم مفعَّلٌ والإعداد غير صالح.
  /// لا يمنع شيئاً بعد (WP4).
  static bool commercialOperationBlocked = false;

  /// سببُ الحجب (ملخّص التدقيق) أو `null`.
  static String? blockedReason;

  static final Set<String> _warned = <String>{};

  /// عدد التحذيرات المُصدَرة (للاختبار).
  static int fallbackWarnings = 0;

  /// أغراضٌ حُذّر منها (نسخةٌ للقراءة).
  static Set<String> get warnedPurposes => Set.unmodifiable(_warned);

  @visibleForTesting
  static void resetForTest() {
    commercialOperationBlocked = false;
    blockedReason = null;
    fallbackWarnings = 0;
    _warned.clear();
  }
}

extension AccountConfigGuard on AppDatabase {
  Future<bool> isAccountConfigStrict() async =>
      (await getSettingValue(kAccountConfigStrictKey))?.trim().toLowerCase() ==
      'true';

  /// السقوط إلى الرمز الافتراضي: يحذّر مرةً لكل غرض، ويرفض في الوضع الصارم.
  Future<Account?> resolvePurposeFallback(
    String purpose,
    String defaultCode,
  ) async {
    if (await isAccountConfigStrict()) {
      throw AccountPurposeNotMappedException(purpose, defaultCode);
    }
    if (AccountConfigGate._warned.add(purpose)) {
      AccountConfigGate.fallbackWarnings++;
      final msg = 'purpose="$purpose" has no mapping — silently falling back '
          'to default code $defaultCode (warned once per purpose).';
      debugPrint('[ACCT-WARN] $msg');
      DiagnosticLogger.log('ACCT-WARN', msg);
    }
    return getAccountByCode(defaultCode);
  }
}
