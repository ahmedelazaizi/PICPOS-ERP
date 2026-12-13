// SEC-4 (العيب 324): حراسة شاشات المخزون المحلية على سطح المكتب.
//
// SEC-3 فصل رمزَي القراءة وحرس بهما المضيفَ والسحبَ وجداولَ الويب فقط:
//   * الأرصدة  ← `inventory_view`
//   * الحركات  ← `stock_view`
// وبقيت شاشاتُ سطح المكتب المحلية (تبويبا «أرصدة المستودع» و«حركة الأصناف»،
// وبطاقتا الصنف والمستودع، وقوائم التقارير) تقرأ القاعدةَ المحلية بلا فحص.
//
// هذا الملفُّ منطقٌ خالصٌ بلا Flutter ولا قاعدة بيانات، يطابق منطقَ المضيف
// في `lib/services/api/stock_read_guard.dart` (`allowedWarehouses`) حرفياً:
//   * فرعٌ غير محصور (`null`) بلا حصر مستودع ⇒ كلُّ المستودعات.
//   * حصرُ الفروع ⇒ مستودعاتُ تلك الفروع (مستودعٌ بلا فرع لا يدخل).
//   * تخصيصُ المستودعات للمستخدم (`user_warehouse_access`) غير الفارغ ⇒
//     التقاطعُ مع حصر الفروع. وغيابُ التخصيص يُبقي حصرَ الفرع وحدَه.
// والفرقُ الوحيد: على جهاز عميل/مرآة يُقفل غيابُ التخصيص (قرار المالك
// 2026-08-04 المطبَّق في `allWarehousesProvider`) — مفتاحُه [closeOnNoGrant].
import 'permission_codes.dart';

abstract final class StockReadAccess {
  /// رمزُ قراءة الأرصدة.
  static const String balancesCode = PermissionCodes.inventoryView;

  /// رمزُ قراءة الحركات.
  static const String movementsCode = PermissionCodes.stockView;

  static bool _has(List<String> perms, String code) =>
      perms.contains('system_admin') || perms.contains('*') || perms.contains(code);

  /// هل يرى المستخدمُ أرصدةَ المخزون؟ (مدير النظام يرى الكلَّ.)
  static bool canViewBalances(List<String> perms) => _has(perms, balancesCode);

  /// هل يرى المستخدمُ حركاتِ المخزون؟ (مدير النظام يرى الكلَّ.)
  static bool canViewMovements(List<String> perms) =>
      _has(perms, movementsCode);

  /// المستودعاتُ المسموحةُ للقراءة. `null` = كلُّ المستودعات، وقائمةٌ فارغة =
  /// لا شيء (تفشل مقفولةً).
  ///
  /// [allowedBranchIds] `null` بلا حصر فروع. [warehouseBranch] خريطةُ
  /// مستودعٍ ← فرعِه (تُمرَّر حين يوجد حصرُ فروع). [userWarehouseScope] ناتجُ
  /// `getWarehouseScopeForUser`: `null` مميَّز، و`{}` بلا تخصيص.
  static Set<int>? readableWarehouses({
    required Set<int>? allowedBranchIds,
    required Map<int, int?> warehouseBranch,
    required Set<int>? userWarehouseScope,
    bool closeOnNoGrant = false,
  }) {
    Set<int>? byBranch;
    if (allowedBranchIds != null) {
      byBranch = {
        for (final e in warehouseBranch.entries)
          if (e.value != null && allowedBranchIds.contains(e.value)) e.key,
      };
    }
    if (userWarehouseScope == null) return byBranch;
    if (userWarehouseScope.isEmpty) {
      return closeOnNoGrant ? <int>{} : byBranch;
    }
    if (byBranch == null) return Set<int>.of(userWarehouseScope);
    return byBranch.intersection(userWarehouseScope);
  }

  /// هل [warehouseId] داخل النطاق؟ ([readable] `null` = بلا حصر.)
  static bool inScope(Set<int>? readable, int warehouseId) =>
      readable == null || readable.contains(warehouseId);
}
