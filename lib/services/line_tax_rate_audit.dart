/// تدقيقُ مخالفةِ نسبة الضريبة على سطر الفاتورة لنسبة صنفه.
///
/// يكتب في سجلّ النشاط القائم (`activity_logs` عبر [IActivityLogRepository])
/// — لا جدولَ جديد: المستخدم، والوقتُ (يختمه السجلّ)، ورقمُ الفاتورة والسطر،
/// والصنف، والنسبةُ القديمة والجديدة. سطرٌ في السجلّ لكلّ مخالفة.
///
/// فشلُ التدقيق لا يُسقط فاتورةً حُفظت فعلاً: يُبتلَع الخطأُ هنا ويُرجع
/// الدالّةُ عددَ ما سُجِّل.
library;

import 'package:flutter/foundation.dart' show debugPrint;

import '../core/tax/line_tax_rate_override.dart';
import '../domain/repositories/activity_log_repository.dart';

/// فعلُ السجلّ — يُرشَّح به في شاشة سجلّ النشاط.
const String kLineTaxRateOverrideAction = 'line_tax_rate_override';

String _fmt(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

/// يسجّل مخالفاتِ النسبة في [items] لفاتورةٍ محفوظةٍ رقمُها [invoiceRef].
///
/// [entityType] `sales_invoice` أو `purchase_invoice`.
Future<int> logLineTaxRateOverrides({
  required IActivityLogRepository repo,
  required int? userId,
  required String userName,
  required String entityType,
  required int? entityId,
  required String invoiceRef,
  required List<Map<String, dynamic>> items,
}) async {
  var written = 0;
  for (final o in detectLineTaxRateOverrides(items)) {
    try {
      await repo.logActivity(
        userId: userId,
        userName: userName,
        action: kLineTaxRateOverrideAction,
        entityType: entityType,
        entityId: entityId,
        description: 'تعديل نسبة الضريبة على السطر ${o.lineNo} '
            'من الفاتورة $invoiceRef — الصنف ${o.productName} '
            '(#${o.productId}): ${_fmt(o.oldRate)}% ← ${_fmt(o.newRate)}%',
        oldValue: _fmt(o.oldRate),
        newValue: _fmt(o.newRate),
      );
      written++;
    } catch (e) {
      debugPrint('[line-tax-audit] failed for line ${o.lineNo}: $e');
    }
  }
  return written;
}
