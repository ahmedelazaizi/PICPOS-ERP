// ═══════════════════════════════════════════════════════════════════════════
// جرد التقريب (ح-5 الخطوة أ) — مسار الرواتب (hr_payroll_posting_dao).
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع: .agents/qa/rounding_inventory_report.md. المولِّد يجمع مبالغ الخام لكل
// (حساب، مركز تكلفة) ثم يقرّب كل مجموع على حدة (`round(e.value)`) فلا يضمن
// تساوي مجموع المدين والدائن بعد التقريب. التركيبة العدائية: ثلاثة موظفين
// برواتب JOD بثلاث خانات وتأمين 5%/10% وضريبة 10%.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/domain/models/hr_employee_file.dart';
import 'package:picpos_erp/domain/models/hr_payroll.dart';

import '../helpers/rounding_inventory_probe.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late RoundingProbe probe;
  final now = DateTime.now();

  Future<void> ensureAccount(String code, String name, String type) async {
    if (await db.getAccountByCode(code) != null) return;
    await db.into(db.accounts).insert(
        AccountsCompanion.insert(code: code, name: name, accountType: type));
  }

  setUp(() async {
    SyncInterceptor.instance = null;
    db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
    await db.syncDefaultAccounts();
    for (final (code, name, type) in [
      ('621', 'رواتب وأجور', 'expense'),
      ('612', 'عمولات المبيعات', 'expense'),
      ('2131', 'رواتب مستحقة', 'liability'),
      ('2132', 'مصروفات مستحقة', 'liability'),
      ('2123', 'ضريبة رواتب', 'liability'),
      ('1146', 'سلف الموظفين', 'asset'),
    ]) {
      await ensureAccount(code, name, type);
    }
    probe = RoundingProbe(db);
  });
  tearDown(() async {
    await db.close();
    SyncInterceptor.instance = null;
  });

  Future<int> employee(String name, double basic) => db.saveEmployeeProfile(
        EmployeeProfile(
          name: name,
          basicSalary: basic,
          hireDate: DateTime(2020),
          status: EmployeeStatus.active,
          hoursPerDay: 8,
        ),
        allowances: const [],
      );

  test('P1 دورة رواتب: 1234.567 / 999.999 / 1111.111 + تأمين 5%/10% + ضريبة 10%',
      () async {
    await db.savePayrollRules(const PayrollRules(
      insuranceEnabled: true,
      insuranceEmployeePct: 5,
      insuranceEmployerPct: 10,
      taxEnabled: true,
      taxBrackets: [TaxBracket(ratePct: 10)],
    ));
    await employee('أ', 1234.567);
    await employee('ب', 999.999);
    await employee('ج', 1111.111);
    await db.syncAllPermissions();
    final role = await db.into(db.roles).insert(RolesCompanion.insert(name: 'محرر'));
    final clerk = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'clerk', passwordHash: 'x', displayName: 'محرر',
        roleId: Value(role)));
    final perm = await (db.select(db.permissions)
          ..where((p) => p.code.equals(PermissionCodes.hrPayrollEdit)))
        .getSingle();
    await db.addPermissionToRole(role, perm.id);

    final run = await db.createPayrollRun(
        year: now.year, month: now.month, userId: clerk, now: now);
    await db.recomputePayrollRun(run, userId: clerk, now: now);
    await db.reviewPayrollRun(run, userId: clerk);
    await db.approvePayrollRun(run);
    final p = await probe.run(() async {
      await db.postPayrollRun(run, date: now);
    });
    // ignore: avoid_print
    print(p.describe('P1 payroll post'));
    expect(p.zeroResidual, isTrue, reason: p.describe('P1 payroll'));
  });
}
