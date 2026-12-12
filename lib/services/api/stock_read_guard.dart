// SEC-3 (ق-10): بوّابة قراءتَي أرصدة المخزون وحركاته على المضيف.
//
// قبل هذا الملف كانت `GET /api/inventory-balances` و`GET /api/stock-movements`
// بلا أيّ فحص صلاحية، ونطاقُهما فرعٌ واحد فقط. قرارُ الشركة (أولاً-6): عرضُ
// الأرصدة غيرُ عرض الحركات، ويُقيَّد كلٌّ منهما بالفرع **والمستودع** معاً:
//   * الأرصدة  ← `inventory_view`
//   * الحركات  ← `stock_view`  (رمزٌ قائمٌ كان غير مفعَّل)
// فمن يملك أحدهما لا يرى الآخر.
//
// نطاق المستودع: تقاطعُ مستودعات فرع/فروع المستخدم مع ما خُصِّص له في
// `user_warehouse_access` (`getWarehouseScopeForUser`):
//   * `null`  (مميَّز)          ← بلا حصر مستودع، يبقى حصرُ الفرع وحدَه.
//   * `{}`    (لا تخصيص)        ← يبقى حصرُ الفرع وحدَه (سلوكُ ما قبل SEC-3؛ قرارُ
//                                المالك 2026-08-04 أنّ غيابَ التخصيص ليس منعاً
//                                على جهاز يملك فرعاً). التقييدُ يبدأ بأول تخصيص.
//   * `{ids}`                    ← يُقتصَر على تلك المستودعات (قد تكون في فروعٍ شتّى
//                                ما دامت ضمن فروعه المسموحة).
import 'package:shelf/shelf.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import 'api_user_context.dart';

/// معرّف سنتينل «صفر صفوف» — يطابق `_kNoBranchAccess` في `api_branch_scope.dart`.
const int kStockReadNoAccess = -1;

class StockReadGuard {
  StockReadGuard._();

  /// رمز الصلاحية المطلوب لقراءة الأرصدة.
  static const String balancesCode = PermissionCodes.inventoryView;

  /// رمز الصلاحية المطلوب لقراءة الحركات.
  static const String movementsCode = PermissionCodes.stockView;

  /// يفحص صلاحية القراءة. بلا هويّة جلسة لا يفحص (المسارُ يفشل مقفولاً أصلاً
  /// إلى صفر صفوف عبر نطاق الفرع، ولا يُغيَّر ذلك هنا كي لا يُكسَر الإقلاعُ
  /// بلا توكن). يُرجع `null` عند القبول أو ردَّ الرفض.
  static Future<Response?> requireRead(
    Request request,
    AppDatabase db,
    String code,
  ) async {
    if (ApiUserCtx.userIdOf(request) == null) return null;
    return ApiUserCtx.requirePermission(request, db, code);
  }

  /// هل يخرج [warehouseId] عن نطاق [userId] (فروعه أو مستودعاته المخصَّصة)؟
  ///
  /// للكتابة المحسومة على مستودع بعينه (تسوية المخزون): كان الفرعُ يُؤخذ من
  /// الجسم بلا مطابقة. بلا هويّة أو بلا بيانات نطاق (مستخدمٌ بلا فروع/مستودعات
  /// مخصَّصة) لا رفض — سلوكُ ما قبل SEC-3 — كي لا يُكسَر تنصيبٌ غير مُزوَّد.
  static Future<bool> warehouseOutOfScope(
    AppDatabase db, {
    required int? userId,
    required int warehouseId,
  }) async {
    if (userId == null) return false;
    final userScope = await db.getWarehouseScopeForUser(userId);
    if (userScope != null &&
        userScope.isNotEmpty &&
        !userScope.contains(warehouseId)) {
      return true;
    }
    final branches = await db.getUserAccessibleBranchIds(userId);
    if (branches.isEmpty) return false;
    final wh = await (db.select(db.warehouses)
          ..where((w) => w.id.equals(warehouseId)))
        .getSingleOrNull();
    final branchId = wh?.branchId;
    return branchId != null && !branches.contains(branchId);
  }

  /// معرّفات المستودعات المسموحة للقراءة. `null` = كلُّ المستودعات.
  ///
  /// [branchScope] نتيجةُ `_resolveBranchScope`: `null` بلا حصر فرع، وإلا قائمة
  /// فروع (قد تحوي السنتينل).
  static Future<List<int>?> allowedWarehouses(
    AppDatabase db, {
    required int? userId,
    required List<int>? branchScope,
  }) async {
    List<int>? byBranch;
    if (branchScope != null) {
      final ids = <int>{};
      for (final b in branchScope) {
        if (b == kStockReadNoAccess) continue;
        final rows = await (db.select(db.warehouses)
              ..where((w) => w.branchId.equals(b)))
            .get();
        ids.addAll(rows.map((w) => w.id));
      }
      byBranch = ids.isEmpty ? const [kStockReadNoAccess] : ids.toList();
    }
    if (userId == null) return byBranch;

    final userScope = await db.getWarehouseScopeForUser(userId);
    if (userScope == null || userScope.isEmpty) return byBranch;

    if (byBranch == null) return userScope.toList();
    final both = byBranch.where(userScope.contains).toList();
    return both.isEmpty ? const [kStockReadNoAccess] : both;
  }
}
