// REP-1 (ق-8 / ن-20 / ن-21): قرارُ الائتمان لفاتورة مندوبٍ سحابيّة.
//
// مستندات المناديب تُرحَّل باسم المستخدم الذي ربط السحابة، فكان
// `override_credit_limit` عنده يمرّر فواتيرَهم فوق الحدّ. هنا:
//  • لا يُحتسب تجاوزُ مستخدم الترحيل لمستند المندوب: الفحصُ يجري بلا مستخدم
//    (فلا تجاوزَ) فتبقى الفاتورةُ الزائدة **محجوزةً** في طابور التعارض بسبب
//    `credit_limit_exceeded` — لا تُرحَّل ولا تُرفض صامتة.
//  • يعتمدها حاملُ `override_credit_limit` من شاشة التعارضات؛ يُخزَّن اعتمادُه
//    في حمولة صفّ التعارض (`cloud_sync_documents.payload`) بلا مخطط جديد،
//    فتُرحَّل بالتجاوز مرّةً واحدة باسمه ويُسجَّل في سجلّ النشاط.
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import '../credit_limit_guard.dart';
import 'cloud_document_poster.dart';

/// رمزُ سبب الحجز في طابور التعارض.
const kCreditLimitHoldCode = 'credit_limit_exceeded';

/// يفحص الجزء الآجل من فاتورة المندوب [remaining] ضمن حدّ [customerId].
///
/// بلا [approverUserId]: لا يُحتسب أيُّ تجاوز (المستخدم `null` ⇒ بلا صلاحية)
/// فيُرمى `credit_limit_exceeded` عند التجاوز. ومع [approverUserId]: يُحسب
/// تجاوزُه هو ويُسجَّل `credit_limit_override` باسمه.
Future<void> enforceRepInvoiceCredit(
  AppDatabase db, {
  required int customerId,
  required double remaining,
  int? approverUserId,
}) async {
  try {
    await enforceCreditLimit(
      db,
      partyId: customerId,
      newCredit: remaining,
      userId: approverUserId,
      isSupplier: false,
      operation: 'فاتورة مندوب سحابية',
      // The sales DAO logs `credit_limit_override` under the approver at issue time.
      audit: false,
    );
  } on CreditLimitExceededException catch (e) {
    throw CloudPostingException(
      approverUserId == null ? kCreditLimitHoldCode : 'credit_approver_not_authorized',
      e.toString(),
    );
  }
}

/// تعذّر الاعتماد (للعرض على المشغّل).
class CloudApprovalException implements Exception {
  CloudApprovalException(this.code);
  final String code;
  @override
  String toString() => 'CloudApprovalException($code)';
}

/// اعتمادُ مخوَّلٍ لمستندٍ محجوزٍ بسبب الائتمان.
class CloudCreditApproval {
  CloudCreditApproval(this.db);
  final AppDatabase db;

  static const _key = '_creditApproverUserId';

  /// يسجّل اعتمادَ [approverUserId] ويطلب إعادةَ الترحيل في المزامنة القادمة.
  /// يُرفض إن لم يكن المستندُ محجوزاً (مُرحَّلاً سابقاً مثلاً: فلا اعتمادَ ثانٍ)،
  /// أو كان سببُه غيرَ الائتمان، أو سبق اعتمادُه، أو لم يملك المعتمِد الصلاحية.
  Future<void> approve(String globalId, int approverUserId) async {
    final doc = await db.cloudSyncDocument(globalId);
    if (doc == null || !doc.isConflict) throw CloudApprovalException('not_held');
    if ((doc.reason ?? '').split(':').first.trim() != kCreditLimitHoldCode) {
      throw CloudApprovalException('not_credit_hold');
    }
    if (doc.retryRequested) throw CloudApprovalException('already_approved');
    final allowed = await db.permissionEnforcer
        .hasCriticalOp(approverUserId, PermissionCodes.overrideCreditLimit);
    if (!allowed) throw CloudApprovalException('approver_not_authorized');

    final row = await db.customSelect(
      'SELECT payload FROM cloud_sync_documents WHERE global_id = ?',
      variables: [Variable<String>(globalId)],
    ).getSingle();
    final stored = row.data['payload'];
    final payload = stored is String && stored.isNotEmpty
        ? (jsonDecode(stored) as Map).cast<String, dynamic>()
        : <String, dynamic>{};
    payload[_key] = approverUserId;
    await db.customUpdate(
      'UPDATE cloud_sync_documents SET payload = ?, retry_requested = 1 '
      "WHERE global_id = ? AND status = 'conflict'",
      variables: [Variable<String>(jsonEncode(payload)), Variable<String>(globalId)],
    );
  }

  /// المعتمِد المسجَّل على صفّ التعارض (`null` إن لم يُعتمد).
  Future<int?> approverFor(String globalId) async {
    final row = await db.customSelect(
      'SELECT payload FROM cloud_sync_documents WHERE global_id = ?',
      variables: [Variable<String>(globalId)],
    ).getSingleOrNull();
    final stored = row?.data['payload'];
    if (stored is! String || stored.isEmpty) return null;
    try {
      final v = (jsonDecode(stored) as Map)[_key];
      return v is int ? v : null;
    } on FormatException {
      return null;
    }
  }
}
