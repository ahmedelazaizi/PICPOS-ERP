// حارسُ الحدّ الائتماني الموحَّد (عملاء + موردون) — بلاغ المختبِر:
// «الحد الائتماني لا يعمل؛ ويستمر النظام في إصدار فواتير دون مراعاته».
//
// ═══ الدلالات (قرارٌ مكتوب) ═══
//  • `parties.credit_limit` = 0 ⇒ **بلا حدّ** (غيرُ مضبوط).
//  • التعرّض المتوقَّع = رصيدُ الطرف الحاليّ + الجزءُ **الآجل** من العملية
//    (الباقي بعد المدفوع). المرتجعاتُ لا ترفع التعرّضَ فلا تمرّ هنا.
//  • التجاوز ⇒ يُحجَب إلّا لمن يملك `override_credit_limit` (يُسجَّل في سجلّ
//    النشاط: `credit_limit_override`).
//  • السياسةُ بإعداد `credit_limit_policy` (للعملاء) و`supplier_credit_limit_policy`
//    (للموردين): `block` (الافتراضيّ) | `warn` (يسمح ويسجّل تحذيراً) | `off`.
//
// ⚠️ يُنادى من مسارات الإصدار **والتعديل** معاً: تعديلُ فاتورةٍ يرفع إجماليَها
// أو يخفض مدفوعَها كان يرفع الذمّةَ بلا فحصٍ (ثغرةٌ مثبتة).
import 'dart:async';

import '../core/permissions/permission_codes.dart';
import '../data/database/database.dart';

enum CreditLimitPolicy { block, warn, off }

CreditLimitPolicy parseCreditLimitPolicy(String? raw) {
  switch (raw?.trim().toLowerCase()) {
    case 'off':
      return CreditLimitPolicy.off;
    case 'warn':
      return CreditLimitPolicy.warn;
    default:
      return CreditLimitPolicy.block;
  }
}

/// رسالةٌ عربيّةٌ تُظهر الحدَّ والرصيدَ والمبلغَ الجديد ومقدارَ التجاوز.
class CreditLimitExceededException implements Exception {
  CreditLimitExceededException({
    required this.partyName,
    required this.isSupplier,
    required this.limit,
    required this.balance,
    required this.newAmount,
  });

  final String partyName;
  final bool isSupplier;
  final double limit;
  final double balance;
  final double newAmount;

  double get exceedBy => balance + newAmount - limit;

  @override
  String toString() =>
      'تجاوز ${isSupplier ? 'المورد' : 'العميل'} "$partyName" '
      'الحد الائتماني المسموح به (${limit.toStringAsFixed(2)}). '
      'الرصيد الحالي: ${balance.toStringAsFixed(2)} · '
      'المبلغ الآجل الجديد: ${newAmount.toStringAsFixed(2)} · '
      'مقدار التجاوز: ${exceedBy.toStringAsFixed(2)}';
}

/// يفحص أنّ إضافة [newCredit] إلى رصيد [partyId] لا تتجاوز حدَّه.
///
/// - لا يفعل شيئاً إن كان [newCredit] ≤ 0.01 أو الحدُّ صفراً أو السياسةُ `off`.
/// - `warn`: يسجّل `credit_limit_warning` ويسمح.
/// - `block`: يرمي [CreditLimitExceededException] إلّا لحامل
///   `override_credit_limit` فيسمح ويسجّل `credit_limit_override`.
/// - [audit] = false للفحص المبكّر (المنسِّق) كي لا يُسجَّل التجاوزُ مرّتين.
Future<void> enforceCreditLimit(
  AppDatabase db, {
  required int? partyId,
  required double newCredit,
  required int? userId,
  required bool isSupplier,
  String operation = '',
  bool audit = true,
}) async {
  if (partyId == null || newCredit <= 0.01) return;
  final party = await db.getPartyById(partyId);
  if (party == null || party.creditLimit <= 0) return;

  final policy = parseCreditLimitPolicy(
    await db.getSettingValue(
      isSupplier ? 'supplier_credit_limit_policy' : 'credit_limit_policy',
    ),
  );
  if (policy == CreditLimitPolicy.off) return;

  final projected = party.balance + newCredit;
  if (projected <= party.creditLimit + 0.005) return;

  final ex = CreditLimitExceededException(
    partyName: party.name,
    isSupplier: isSupplier,
    limit: party.creditLimit,
    balance: party.balance,
    newAmount: newCredit,
  );

  Future<void> log(String action) async {
    if (!audit) return;
    await db.logActivity(
      userId: userId,
      userName: '',
      action: action,
      entityType: isSupplier ? 'supplier' : 'customer',
      entityId: partyId,
      description:
          '$operation — ${ex.toString()}',
      amount: ex.exceedBy,
    );
  }

  if (policy == CreditLimitPolicy.warn) {
    await log('credit_limit_warning');
    return;
  }
  final hasOverride = await db.permissionEnforcer.hasCriticalOp(
    userId,
    PermissionCodes.overrideCreditLimit,
  );
  if (!hasOverride) throw ex;
  await log('credit_limit_override');
}
