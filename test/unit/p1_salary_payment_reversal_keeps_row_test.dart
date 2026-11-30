// P-1 بند ٥-أ (قرار الإدارة rd 7): عكسُ صرف راتبٍ بالنظام القديم لا يحذف الصفَّ
// نهائياً — يبقى «ملغى» مرتبطاً بقيده العاكس، ويُسمح بالصرف من جديد.
import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/extensions/hr_extensions.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
  });

  tearDown(() => db.close());

  test('العكس يُبقي صفَّ الصرف (لا حذف) موسوماً ملغى، وقيدُ العكس مرتبط، والعكس الثاني مرفوض',
      () async {
    final employeeId = await db.into(db.employees).insert(
        EmployeesCompanion.insert(name: 'موظف عكس', salary: const Value(1800)));
    await db.accruePayrollForMonth(2026, 2, 1);
    final paymentId = await db.recordSalaryPayment(
        employeeId: employeeId, amount: 1800, period: '2026-02');
    final entry = await (db.select(db.journalEntries)
          ..where((e) =>
              e.referenceType.equals('salary_payment') & e.referenceId.equals(paymentId)))
        .getSingle();

    await db.reverseSalaryPayment(paymentId, 1);

    final row = await (db.select(db.salaryPayments)..where((p) => p.id.equals(paymentId)))
        .getSingleOrNull();
    expect(row, isNotNull, reason: 'الصفُّ محذوف نهائياً');
    expect(row!.amount, 1800.000);
    expect(row.period, '2026-02#reversed-$paymentId');
    expect(row.notes, contains('ملغى'));
    final reversal = await (db.select(db.journalEntries)
          ..where((e) => e.referenceType.equals('reversal') & e.referenceId.equals(entry.id)))
        .get();
    expect(reversal, hasLength(1));

    await expectLater(db.reverseSalaryPayment(paymentId, 1), throwsA(isA<StateError>()));
    expect(
        await db.recordSalaryPayment(
            employeeId: employeeId, amount: 1800, period: '2026-02'),
        greaterThan(paymentId),
        reason: 'يُسمح بالصرف من جديد بعد العكس');
    expect(await db.select(db.salaryPayments).get(), hasLength(2));
  });
}
