// المفصل 2 (schema 201، §3-ج والملحق أ-12): اشتقاق فرع الطلب مرة واحدة على
// الخادم لفحص الصلاحية الفعلية لكل فرع.
//
// المصادر بالأولوية: فرع المستند في مسارات الكتابة (يمرّره المسار عبر
// `documentBranchId`)، ثم اقتران الهاتف (`lanDeviceBranchId`)، ثم `branch_id`
// المقصوص لسطح المكتب. **لا يُقبل فرع من العميل دون مطابقته بفروع المستخدم**
// (`user_branch_access` + فروع المناطق عبر `getUserAccessibleBranchIds`).
//
// ⚠️ مستخدم بلا أي صف منح فردي ولا مجموعة فرع ⇒ لا اشتقاق ولا رفض: السلوك
// السابق حرفياً (قاعدة بلا صفوف = السلوك الحالي).

import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';

/// نتيجة اشتقاق الفرع: [branchId] للفحص، أو [rejected] إن كان الفرع المرسَل
/// لا يملكه المستخدم.
class ApiRequestBranch {
  const ApiRequestBranch({this.branchId, this.rejected});
  final int? branchId;
  final Response? rejected;

  static const none = ApiRequestBranch();

  /// هل لهذا المستخدم أي بيانات صلاحيات فردية لكل فرع؟
  static Future<bool> userHasBranchPermissionData(
    AppDatabase db,
    int userId,
  ) async {
    final grant = await (db.select(db.userBranchPermissions)
          ..where((g) => g.userId.equals(userId) & g.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull();
    if (grant != null) return true;
    final branchRole = await (db.select(db.userBranchAccess)
          ..where((a) => a.userId.equals(userId) & a.roleId.isNotNull())
          ..limit(1))
        .getSingleOrNull();
    return branchRole != null;
  }

  /// فرع طلب سطح المكتب المرسَل: `?branch_id=`.
  static int? desktopBranchOf(Request request) {
    final p = request.requestedUri.queryParameters['branch_id'];
    return (p == null || p.isEmpty) ? null : int.tryParse(p);
  }

  /// يشتق فرع الطلب ويتحقق منه. [documentBranchId]: فرع المستند إن عرفه المسار.
  static Future<ApiRequestBranch> resolve(
    Request request,
    AppDatabase db,
    int userId, {
    int? documentBranchId,
  }) async {
    if (!await userHasBranchPermissionData(db, userId)) return none;

    final device = request.context['lanDeviceBranchId'];
    final candidate = documentBranchId ??
        (device is int ? device : null) ??
        desktopBranchOf(request);
    if (candidate == null) return none; // لا فرع قابل للاشتقاق: السلوك السابق

    final allowed = await db.getUserAccessibleBranchIds(userId);
    final ok = allowed.isEmpty
        ? await db.isFullBranchAccessUser(userId)
        : allowed.contains(candidate);
    if (!ok) {
      return ApiRequestBranch(
        rejected: Response(
          403,
          body: '{"error":"User #$userId has no access to branch #$candidate"}',
          headers: const {'content-type': 'application/json'},
        ),
      );
    }
    return ApiRequestBranch(branchId: candidate);
  }

  /// فرع فاتورة بيع (مساعد اختياري تستعمله المسارات لاحقاً).
  static Future<int?> branchOfSalesInvoice(AppDatabase db, int invoiceId) async {
    final row = await (db.select(db.salesInvoices)
          ..where((i) => i.id.equals(invoiceId)))
        .getSingleOrNull();
    return row?.branchId;
  }

  /// فرع إذن التسليم (مساعد اختياري تستعمله المسارات لاحقاً).
  static Future<int?> branchOfDeliveryNote(AppDatabase db, int noteId) async {
    final row = await (db.select(db.deliveryNotes)
          ..where((n) => n.id.equals(noteId)))
        .getSingleOrNull();
    return row?.branchId;
  }
}
