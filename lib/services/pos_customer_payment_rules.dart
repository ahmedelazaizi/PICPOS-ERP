import 'package:drift/drift.dart' show Variable;

import '../core/i18n/tr.dart';
import '../core/permissions/permission_codes.dart';
import '../core/utils/financial_utils.dart';
import '../data/database/database.dart';
import '../data/database/permission_grant_mode.dart';
import 'permission_enforcer.dart';
import 'pos_customer_receipt_rules.dart';

/// رفضُ بوّابة المضيف (403): يسبق البحثَ عن السند، فلا يقول إن كان قُيّد من قبل.
const kPosPaymentDenied = 'permission_denied';

/// رفضٌ لسند صرف البيع السريع: [code] ثابتٌ للآلة و[message] تُعرض للمستخدم.
/// لم يُكتب شيء.
class PosPaymentRejected implements Exception {
  const PosPaymentRejected(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

/// انقطع الاتصال بالمضيف: لا يُعرف هل قُيّد السند. الإعادة بنفس `globalId` آمنة.
class PosPaymentUnconfirmed implements Exception {
  const PosPaymentUnconfirmed();
  @override
  String toString() => tr(
      'تعذّر الاتصال بالجهاز الرئيسي — قد يكون السند سُجِّل وقد لا يكون. أبقِ النافذة مفتوحة وأعد «اعتماد السند» بعد عودة الاتصال (لن يتكرّر)، وإن أغلقتها فراجع كشف العميل أولاً.');
}

/// [reason] يُسجَّل في التدقيق، و[description] بيانُ السند والقيد.
typedef PosPaymentRequest = ({
  int? userId,
  int? partyId,
  int? safeId,
  double amount,
  String reason,
  String description,
  String globalId,
});

/// [id] صفُّ السند حيث كُتب، و[voucherNumber] رقمُه المحفوظ.
typedef PosPaymentResult = ({int id, String voucherNumber, bool duplicate});

/// «سند صرف لعميل» من البيع السريع، بفئة `customer_refund` القائمة.
///
/// صلاحيتُها وسببُها وسقفُها وقفلُ الطرف في `guardCustomerRefund`، وهنا ما يخصّ
/// الكاشير: ورديتُه هو، والنقدُ من درجها وحدَه، ولا يخرج ما ليس في الدرج.
/// يكتب بها المضيفُ (`POST /api/expenses`) والجهازُ المستقلّ معاً.
class PosCustomerPaymentRules {
  const PosCustomerPaymentRules._();

  /// ورديةُ [userId] **نفسِه** ودرجُها. القبضُ يقبل وردية الفرع؛ والصرفُ لا.
  static Future<({Shift shift, Safe drawer, int? branchId})?> openDrawer(
          AppDatabase db, int userId) async =>
      await db.getCurrentOpenShift(userId) == null
          ? null
          : await PosCustomerReceiptRules.openDrawer(db, userId);

  /// يفحص ويكتب في معاملةٍ واحدة. ترتيبُ الأقفال: الطرف، ثم الترقيم، ثم الخزنة
  /// (`customer_refund_service.dart`)؛ ولذلك يُفحص الدرجُ بعد أن يقفله الخصمُ.
  static Future<PosPaymentResult> pay(AppDatabase db, PosPaymentRequest r) =>
      db.transaction(() async {
        final open =
            r.userId == null ? null : await openDrawer(db, r.userId!);
        // ‏المشروطُ لا يصرف: لا موافقةَ في هذا المسار.
        await PermissionEnforcer((id, code) => db.userHasUnconditionalPermission(
            id, code,
            branchId: open?.branchId)).requireCode(
          userId: r.userId,
          code: PermissionCodes.customerRefund,
          what: tr('سند صرف للعميل (استرداد العربون)'),
          allowApproval: false,
        );
        if (r.globalId.isEmpty) {
          throw const PosPaymentRejected(
              'voucher_id_required', 'globalId required');
        }
        // القفلُ قبل البحث: إعادتان متزامنتان بالمعرّف نفسه، الثانيةُ ترى الأولى.
        await db.customSelect(
          'SELECT id FROM parties WHERE id = ?'
          '${db.isPostgres ? ' FOR UPDATE' : ''}',
          variables: [Variable<int>(r.partyId ?? 0)],
        ).getSingleOrNull();
        final amount =
            r.amount.isFinite ? FinancialUtils.writerRound(r.amount) : 0.0;
        final saved = await (db.select(db.safeTransactions)
              ..where((t) => t.globalId.equals(r.globalId)))
            .getSingleOrNull();
        if (saved != null) return _repeated(saved, r, amount);

        final scope = await _require(db, r, amount, open);
        final id = await db.createPaymentVoucher(
          amount: amount,
          category: kCustomerRefundCategory,
          partyId: r.partyId,
          safeId: r.safeId,
          userId: r.userId,
          description: r.description,
          reason: r.reason,
          costCenterId: scope.costCenterId,
          operatingBranchId: scope.branchId,
          globalId: r.globalId,
        );
        final safe = (await db.getSafeById(r.safeId!))!;
        if (safe.safeType == 'cash' &&
            FinancialUtils.toMinorUnits(safe.balance) < 0) {
          throw PosPaymentRejected(
            'drawer_insufficient',
            tr('رصيد «{p0}» لا يكفي للصرف: المتاح {p1} والمطلوب {p2}.', {
              'p0': safe.name,
              'p1': (safe.balance + amount).toStringAsFixed(3),
              'p2': amount.toStringAsFixed(3),
            }),
          );
        }
        return (
          id: id,
          voucherNumber: (await db.getSafeTransactionById(id))!.voucherNumber,
          duplicate: false,
        );
      });

  static PosPaymentResult _repeated(
      SafeTransactionData saved, PosPaymentRequest r, double amount) {
    if (saved.category != kCustomerRefundCategory ||
        saved.partyId != r.partyId ||
        FinancialUtils.toMinorUnits(saved.amount) !=
            FinancialUtils.toMinorUnits(amount)) {
      throw PosPaymentRejected('voucher_id_conflict',
          tr('سُجّل سند آخر بهذا المعرّف. أغلق النافذة وراجع كشف العميل.'));
    }
    return (id: saved.id, voucherNumber: saved.voucherNumber, duplicate: true);
  }

  static Future<PosReceiptScope> _require(
    AppDatabase db,
    PosPaymentRequest r,
    double amount,
    ({Shift shift, Safe drawer, int? branchId})? open,
  ) async {
    if (open == null) {
      throw PosPaymentRejected(
          'shift_required', tr('افتح ورديتك قبل تسجيل سند الصرف'));
    }
    if (amount <= 0) {
      throw PosPaymentRejected(
          'amount_not_positive', tr('صافي المبلغ يجب أن يكون أكبر من صفر'));
    }
    final party = r.partyId == null ? null : await db.getPartyById(r.partyId!);
    if (party == null ||
        party.deletedAt != null ||
        !party.isCustomer ||
        party.isDeliveryCompany ||
        await db.isCashCustomer(party.id)) {
      throw PosPaymentRejected(
          'customer_required', tr('اختر عميلاً مسجَّلاً'));
    }
    final safe = r.safeId == null ? null : await db.getSafeById(r.safeId!);
    if (safe == null || !safe.isActive || safe.deletedAt != null) {
      throw PosPaymentRejected('safe_required', tr('الرجاء اختيار الخزينة'));
    }
    if (safe.safeType == 'cash') {
      if (safe.id != open.drawer.id) {
        throw PosPaymentRejected(
            'not_shift_drawer', tr('النقد يُصرف من درج ورديّتك فقط'));
      }
    } else if (safe.branchId != null && safe.branchId != open.branchId) {
      throw PosPaymentRejected(
          'safe_other_branch', tr('الحساب المختار يتبع فرعاً آخر'));
    }
    return PosCustomerReceiptRules.scopeOf(db, open.drawer, open.branchId);
  }
}
