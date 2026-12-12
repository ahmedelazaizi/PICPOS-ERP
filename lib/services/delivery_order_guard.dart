// SEC-3 (ق-10 ن-11): تغييرُ حالة طلب التوصيل بصلاحيةٍ ونطاقِ فرع.
//
// `AppDatabase.updateSalesDeliveryStatus` يكتب الحالةَ (وعند `delivered` يرحّل
// قيدَ الإيراد المؤجَّل) بلا أيّ فحص صلاحيةٍ ولا حصرِ فرع. وهو لا مستدعيَ له في
// الإنتاج اليوم (شاشةُ طلبات التوصيل ميزةٌ لاحقة)، فتُحرَس هنا نقطةُ الدخول
// التي ستستعملها تلك الميزةُ ولا يُفتح الطريقُ الخام لأحد.
//
// الفصلُ بالرموز القائمة (لا رمزَ جديد):
//   * عرضُ الطلبات وتعريفاتِها      ← `delivery_view`
//   * إدارةُ شركات التوصيل           ← `delivery_manage`
//   * إدارةُ المناديب                ← `delivery_courier_manage`
//   * تغييرُ حالة الطلب / إسنادُه   ← `delivery_courier_manage` (أقربُ رمزٍ قائمٍ؛
//                                      رمزُ «تغيير حالة طلب التوصيل» المقترح
//                                      مؤجَّلٌ مع الميزة — قرارٌ للشركة)
import '../core/permissions/permission_codes.dart';
import '../data/database/database.dart';

class DeliveryOrderGuard {
  DeliveryOrderGuard._();

  /// الرمزُ القائم المطلوب لتغيير حالة طلب التوصيل.
  static const String statusChangeCode = PermissionCodes.deliveryCourierManage;

  /// هل فاتورةُ [invoiceId] ضمن فروع [userId]؟ المميَّزُ ومن بلا بيانات فروعٍ
  /// (تنصيبٌ مفرد) ⇒ نعم (سلوكُ ما قبل SEC-3)؛ فاتورةٌ بلا فرعٍ ⇒ نعم.
  static Future<bool> invoiceInScope(
    AppDatabase db,
    int userId,
    int invoiceId,
  ) async {
    final branches = await db.getUserAccessibleBranchIds(userId);
    if (branches.isEmpty) return true;
    final inv = await (db.select(db.salesInvoices)
          ..where((i) => i.id.equals(invoiceId)))
        .getSingleOrNull();
    final b = inv?.branchId;
    return b == null || branches.contains(b);
  }

  /// يغيّر حالةَ طلب التوصيل بعد فحص الصلاحية والنطاق. [userId] الفاعلُ.
  static Future<void> changeStatus(
    AppDatabase db, {
    required int userId,
    required int invoiceId,
    required String newStatus,
  }) async {
    await db.permissionEnforcer.requireCode(
      userId: userId,
      code: statusChangeCode,
      what: 'تغيير حالة طلب التوصيل',
    );
    if (!await invoiceInScope(db, userId, invoiceId)) {
      throw PermissionDeniedException(
        statusChangeCode,
        'permission_denied:$statusChangeCode — طلبُ التوصيل في فرعٍ خارج نطاقك',
      );
    }
    await db.updateSalesDeliveryStatus(invoiceId, newStatus);
  }
}
