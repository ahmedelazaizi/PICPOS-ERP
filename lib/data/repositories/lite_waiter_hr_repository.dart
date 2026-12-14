// قائمةُ النُّدُل في «لايت» من **المستخدمين** لا من الموارد البشرية (LITE-2b · ف-11).
//
// حوارُ فتح الطاولة (`screens/tables/table_order_dialogs.dart`: **مجمَّد**) يقرأ
// قائمةَ النادل من `hrRepositoryProvider.getAllEmployees`. و«لايت» بلا شاشةِ
// موظفين فكانت القائمةُ فارغةً فيُنسَب الطلبُ للمستخدم الداخل. فيُغذَّى الحوارُ
// من هنا بدل تعديله: في «لايت» وحدَها يُركَّب هذا المستودعُ مكان
// `HRRepositoryImpl` (انظر `hrRepositoryProvider`)، والنسخةُ الكاملة بلا تغيير.
//
// ── المصدر ─────────────────────────────────────────────────────────────────
// المستخدمون النشطون (غيرُ المحذوفين) الحاملون لصلاحية `tables_add_items`
// («إضافة أصناف للطاولة» — أخذُ الطلب هو ما يفعله النادل، وبها تُحرَس إضافةُ
// الأصناف في `table_pos_summary.dart` و`table_order_dialogs.dart`). ومديرُ
// النظام يحملها ضمناً فيظهر. والمحصورون بفروعٍ يُحصَرون بنطاق الفرع.
//
// ── ما يُكشَف ──────────────────────────────────────────────────────────────
// **الاسمُ والمعرّفُ فقط**. الراتبُ والهاتفُ والفرعُ وكلُّ ما عداها فارغٌ/صفر؛
// والمعرّفُ هو `users.id` (انظر قرارَ التسجيل أدناه).
//
// ── كيف يُسجَّل النادلُ في الطلب ────────────────────────────────────────────
// `table_orders.user_id` **مفتاحٌ أجنبيٌّ إلى `users.id`** لا إلى `employees.id`.
// فمعرّفُ المستخدم هنا هو القيمةُ الصحيحةُ للعمود بلا مخطط ولا تحويل
// (الحوارُ يمرّر `Employee.id` إلى `TableSessionService.openTable(waiterId:)`
// فيُكتب في `user_id` كما هو).
import 'package:drift/drift.dart' show OrderingTerm;

import '../../core/permissions/permission_codes.dart';
import '../database/database.dart';
import 'hr_repository_impl.dart';

/// دورُ العرض في الحوار: يطابق `e.role == 'waiter'` فتظهر «(نادل)».
const String kLiteWaiterRole = 'waiter';

/// صلاحيةُ النادل (قائمةٌ قائمة، لا رمزَ جديد).
const String kLiteWaiterPermission = PermissionCodes.tablesAddItems;

class LiteWaiterHrRepository extends HRRepositoryImpl {
  LiteWaiterHrRepository(this._liteDb) : super(_liteDb);

  final AppDatabase _liteDb;

  /// المستخدمون الصالحون كنُدُل، **بالاسم والمعرّف فقط**.
  @override
  Future<List<Employee>> getAllEmployees({
    required Set<int>? allowedBranchIds,
  }) async {
    final all = await (_liteDb.select(_liteDb.users)
          ..where((u) => u.isActive.equals(true))
          ..where((u) => u.deletedAt.isNull())
          ..orderBy([(u) => OrderingTerm.asc(u.displayName)]))
        .get();

    Set<int>? scoped;
    if (allowedBranchIds != null) {
      final rows = await _liteDb.select(_liteDb.userBranchAccess).get();
      scoped = {
        for (final r in rows)
          if (allowedBranchIds.contains(r.branchId)) r.userId,
      };
    }

    final now = DateTime.now();
    final out = <Employee>[];
    for (final u in all) {
      if (scoped != null && !scoped.contains(u.id)) continue;
      if (!await _liteDb.userHasPermission(u.id, kLiteWaiterPermission)) {
        continue;
      }
      out.add(Employee(
        id: u.id,
        name: u.displayName,
        role: kLiteWaiterRole,
        salary: 0,
        salaryType: 'monthly',
        isActive: true,
        hiredAt: now,
        rowVersion: 0,
      ));
    }
    return out;
  }
}
