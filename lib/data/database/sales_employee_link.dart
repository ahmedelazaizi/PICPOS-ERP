// SELL-1 — قائمةُ «موظف البيع» في فاتورة المبيعات A4 واسمُه على المستند.
//
// ردُّ الشركة: «البائع هو مستخدم النظام، ولكن يفوَّض موظفٌ مسؤولاً للبيع ويُذكر في
// الفاتورة». فالبائعُ يبقى `sales_invoices.user_id`، والموظفُ المختار يُكتب في
// العمود القائم `sales_invoices.rep_employee_id` (بلا مخطط).
//
// ── مصدرُ القائمة ───────────────────────────────────────────────────────────
//  • الكاملة: الموظفون النشطون من الموارد البشرية (بنطاق الفروع كبقيّة القوائم).
//  • «لايت»: لا شاشةَ موظفين، فالمستخدمون النشطون. والعمودُ يحمل `employees.id`
//    لا `users.id`، فيُنشأ لكلّ مستخدمٍ بلا موظفٍ صفُّ موظفٍ مربوطٌ به
//    (`employees.user_id`) — **على الرئيسي وحدَه**. وجهازُ العميل يستقبل الصفوف
//    بسحب `employees` فيكون المعرّفُ واحداً على الجهازين ولا يُنشئ شيئاً.
//
// الموظفُ المُنشأ بلا راتبٍ ولا دورِ مندوبٍ ولا مسار، فلا يُملأ به ختمُ المندوب
// الآليّ (`currentRepForUser`). والعمولةُ تتبع الختم: المختارُ هو من تُحسَب له
// الفاتورةُ إن كانت له خطّةٌ أو للشركة خطّةٌ افتراضيّة (النسخةُ الكاملة).
import 'dart:async' show unawaited;

import 'package:drift/drift.dart';

import '../../core/edition/effective_edition.dart';
import '../../core/logging/diagnostic_logger.dart';
import '../../domain/models/hr_employee_file.dart' show EmployeeProfile;
import 'database.dart';
import 'extensions/hr_extensions.dart';
import 'sync_interceptor.dart';

typedef SalesEmployeeOption = ({int id, String name});

extension SalesEmployeeLink on AppDatabase {
  /// ما يعرضه حقلُ «موظف البيع»: `employees.id` والاسم. [allowedBranchIds]
  /// `null` ⇒ كلُّ الفروع.
  Future<List<SalesEmployeeOption>> salesEmployeeOptions({
    Set<int>? allowedBranchIds,
  }) async {
    if (!EffectiveEdition.isLite) {
      return [
        for (final e in await getAllEmployees(allowedBranchIds: allowedBranchIds))
          if (e.isActive && e.deletedAt == null) (id: e.id, name: e.name),
      ];
    }
    if (!SyncInterceptor.isClientMode) await ensureSalesEmployeesForUsers();
    final employeeOf = await _employeeIdByUser();
    // بلا صفٍّ في `user_branch_access` = كلُّ الفروع (تعريفُ الجدول).
    final branchesOf = <int, Set<int>>{};
    if (allowedBranchIds != null) {
      for (final r in await select(userBranchAccess).get()) {
        branchesOf.putIfAbsent(r.userId, () => {}).add(r.branchId);
      }
    }
    return [
      for (final u in await _activeUsers())
        if (employeeOf[u.id] case final employeeId?)
          if (allowedBranchIds == null ||
              (branchesOf[u.id]?.any(allowedBranchIds.contains) ?? true))
            (id: employeeId, name: _userLabel(u)),
    ];
  }

  /// يربط كلَّ مستخدمٍ نشطٍ بلا موظفٍ بصفِّ موظفٍ جديد. ساكنٌ (idempotent)،
  /// ويرجع عددَ ما أُنشئ.
  Future<int> ensureSalesEmployeesForUsers() async {
    final linked = await _employeeIdByUser();
    var created = 0;
    for (final u in await _activeUsers()) {
      if (linked.containsKey(u.id)) continue;
      await transaction(() async {
        final id = await saveEmployeeProfile(EmployeeProfile(name: _userLabel(u)));
        await linkEmployeeUser(employeeId: id, userId: u.id);
      });
      created++;
    }
    return created;
  }

  /// خطّافُ `GET /api/sync/pull?table=employees` على الرئيسي في «لايت». إخفاقُه
  /// يُسجَّل ولا يُسقط السحب.
  Future<void> ensureSalesEmployeesOnPull() async {
    if (!EffectiveEdition.isLite) return;
    try {
      await ensureSalesEmployeesForUsers();
    } catch (e, st) {
      unawaited(DiagnosticLogger.logError(
          'SALES-EMPLOYEE', 'linking users to employees failed', e, st));
    }
  }

  /// اسمُ «موظف البيع» على الفاتورة [invoiceId]، أو `null` بلا موظف. في «لايت»
  /// اسمُ المستخدم الحاليّ (يتبع تعديلَ اسمه).
  Future<String?> salesEmployeeNameOf(int invoiceId) async {
    final employeeId =
        (await getDocumentRepStamp('sales_invoices', invoiceId)).repEmployeeId;
    if (employeeId == null) return null;
    final employee = await getEmployeeById(employeeId);
    if (employee == null) return null;
    if (EffectiveEdition.isLite) {
      for (final MapEntry(key: userId, value: id)
          in (await _employeeIdByUser()).entries) {
        if (id != employeeId) continue;
        final user = await getUserByIdRaw(userId);
        if (user != null) return _userLabel(user);
      }
    }
    return employee.name;
  }

  Future<List<User>> _activeUsers() => (select(users)
        ..where((u) => u.isActive.equals(true) & u.deletedAt.isNull())
        ..orderBy([(u) => OrderingTerm.asc(u.displayName)]))
      .get();

  Future<Map<int, int>> _employeeIdByUser() async => {
        for (final r in await customSelect(
          'SELECT id, user_id FROM employees '
          'WHERE user_id IS NOT NULL AND deleted_at IS NULL ORDER BY id DESC',
          readsFrom: {employees},
        ).get())
          (r.data['user_id'] as num).toInt(): (r.data['id'] as num).toInt(),
      };

  static String _userLabel(User u) {
    final name = u.displayName.trim();
    return name.isEmpty ? u.username : name;
  }
}
