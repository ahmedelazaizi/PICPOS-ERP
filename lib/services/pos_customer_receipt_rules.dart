import '../core/i18n/tr.dart';
import '../core/permissions/permission_codes.dart';
import '../data/database/database.dart';
import 'permission_enforcer.dart';

/// رفضٌ لسند قبض البيع السريع برسالة تُعرض للمستخدم.
class PosReceiptRejected implements Exception {
  PosReceiptRejected(this.message);
  final String message;
  @override
  String toString() => message;
}

/// انقطع الاتصال بالمضيف: لا يُعرف هل قُيّد السند. الإعادة بنفس `globalId` آمنة.
class PosReceiptUnconfirmed implements Exception {
  @override
  String toString() => tr(
      'تعذّر الاتصال بالجهاز الرئيسي — قد يكون السند سُجِّل وقد لا يكون. أبقِ النافذة مفتوحة وأعد «حفظ» بعد عودة الاتصال (لن يتكرّر)، وإن أغلقتها فراجع كشف العميل أولاً.');
}

/// فرعُ السند ومركزُ كلفته كما تشتقّهما الوردية ودرجُها — لا الطلب.
typedef PosReceiptScope = ({int? branchId, int? costCenterId});

/// قواعد «سند قبض من عميل» من البيع السريع (`pos_customer_receipt`).
///
/// صلاحية أضيق من `treasury_receipts_create` لا مكمّلة لها (تلك لا يُمنحها أي
/// دور افتراضياً): تحصيلٌ من عميل مسجَّل فقط، نقداً في درج وردية الكاشير نفسِه
/// أو في حساب غير نقديّ لفرعها أو مشترك، بلا خصم ولا شيك ولا حساب مقابل مخصص.
/// يستدعيها حوار القبض قبل الحفظ، ويستدعيها المضيف على `POST /api/receipts`.
class PosCustomerReceiptRules {
  const PosCustomerReceiptRules._();

  /// الوردية التي تحكم درج [userId] ودرجُها وفرعُها، أو `null` بلا وردية.
  static Future<({Shift shift, Safe drawer, int? branchId})?> openDrawer(
      AppDatabase db, int userId) async {
    final shift = await db.resolveOpenShiftForDrawer(userId);
    if (shift == null) return null;
    final drawer = await db.resolveRefundSafe(userId: shift.userId);
    if (drawer == null) return null;
    final branchId = shift.branchId ??
        await db.getUserBranchId(shift.userId) ??
        drawer.branchId;
    return (shift: shift, drawer: drawer, branchId: branchId);
  }

  static Future<PosReceiptScope> require(
    AppDatabase db, {
    required int? userId,
    required int? partyId,
    required int? safeId,
    required String category,
    required double amount,
    double discount = 0,
    int? linkedAccountId,
    String? paperType,
  }) async {
    await PermissionEnforcer(db.userHasPermission).requireCode(
      userId: userId,
      code: PermissionCodes.posCustomerReceipt,
      what: tr('سند قبض من البيع السريع'),
    );
    // مبلغ سالب هنا = إخراج نقد من الدرج بصلاحية قبض.
    if (!(amount > 0 && amount.isFinite)) {
      throw PosReceiptRejected(tr('صافي المبلغ يجب أن يكون أكبر من صفر'));
    }
    if (category != 'customer_payment' ||
        discount != 0 ||
        linkedAccountId != null ||
        (paperType ?? '').isNotEmpty) {
      throw PosReceiptRejected(tr(
          'سند البيع السريع تحصيل من عميل فقط، بلا خصم ولا شيك ولا حساب مخصص'));
    }
    final party = partyId == null ? null : await db.getPartyById(partyId);
    if (party == null ||
        !party.isCustomer ||
        party.isDeliveryCompany == true ||
        await db.isCashCustomer(party.id)) {
      throw PosReceiptRejected(tr('اختر عميلاً مسجَّلاً'));
    }
    final open = await openDrawer(db, userId!);
    if (open == null) {
      throw PosReceiptRejected(tr('افتح وردية قبل تسجيل سند القبض'));
    }
    final safe = safeId == null ? null : await db.getSafeById(safeId);
    if (safe == null || !safe.isActive) {
      throw PosReceiptRejected(tr('الرجاء اختيار الخزينة'));
    }
    if (safe.safeType == 'cash') {
      if (safe.id != open.drawer.id) {
        throw PosReceiptRejected(tr('النقد يُقبض في درج ورديّتك فقط'));
      }
    } else if (safe.branchId != null && safe.branchId != open.branchId) {
      throw PosReceiptRejected(tr('الحساب المختار يتبع فرعاً آخر'));
    }
    return scopeOf(db, open.drawer, open.branchId);
  }

  /// فرعُ السند [branch] ومركزُ كلفته: مركزُ الدرج، وإلا مركزُ الفرع.
  static Future<PosReceiptScope> scopeOf(
      AppDatabase db, Safe drawer, int? branch) async {
    final costCenter = drawer.costCenterId ??
        (branch == null
            ? null
            : (await (db.select(db.branches)
                      ..where((b) => b.id.equals(branch)))
                    .getSingleOrNull())
                ?.costCenterId);
    return (branchId: branch, costCenterId: costCenter);
  }
}
