// test/unit/due_cheques_test.dart
//
// «شيكات مستحقة خلال 7 أيام»: الاستعلام (محصور بالفرع، والأوراق بلا فرع في
// «كل الفروع» فقط) والخدمة (الصلاحية قبل أي SQL على commercial_papers).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/data/repositories/reporting_repository_impl.dart';
import 'package:picpos_erp/data/services/finance_dashboard_service.dart';

class _SqlSpy extends QueryInterceptor {
  final List<String> statements = [];

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor e,
    String s,
    List<Object?> a,
  ) {
    statements.add(s);
    return super.runSelect(e, s, a);
  }
}

void main() {
  late _SqlSpy spy;
  late AppDatabase db;
  late FinanceDashboardService svc;
  late int financeUser;
  late int cashierUser;
  late int branch1;
  late int branch2;
  late int partyId;

  final now = DateTime(2026, 6, 10, 12);

  Future<int> userWithRole(String roleName, String username) async {
    final role =
        await (db.select(db.roles)
              ..where((r) => r.name.equals(roleName))
              ..orderBy([(r) => OrderingTerm.asc(r.id)])
              ..limit(1))
            .getSingle();
    return db.createUser(
      username: username,
      password: '$username-pw-123',
      displayName: username,
      roleId: role.id,
    );
  }

  var seq = 0;
  Future<void> paper({
    required double amount,
    required DateTime due,
    int? branchId,
    String type = 'cheque',
    String status = 'pending',
    bool deleted = false,
  }) async {
    seq++;
    await db
        .into(db.commercialPapers)
        .insert(
          CommercialPapersCompanion.insert(
            paperNumber: 'P$seq',
            type: type,
            direction: 'received',
            partyId: partyId,
            amount: amount,
            issueDate: now.subtract(const Duration(days: 30)),
            dueDate: due,
            status: Value(status),
            branchId: Value(branchId),
            deletedAt: Value(deleted ? now : null),
          ),
        );
  }

  setUp(() async {
    spy = _SqlSpy();
    db = AppDatabase.withExecutor(
      markTestExecutor(
        NativeDatabase.memory(
          setup: (d) => d.execute('PRAGMA foreign_keys = ON;'),
        ).interceptWith(spy),
      ),
    );
    svc = FinanceDashboardService(db, ReportingRepositoryImpl(db));
    await db.syncDefaultAccounts();
    financeUser = await userWithRole('مدير مالي', 'fin_mgr');
    cashierUser = await userWithRole('كاشير', 'cashier1');
    branch1 = await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            name: 'فرع 1',
            globalId: const Value('gid-chq-br1'),
          ),
        );
    branch2 = await db
        .into(db.branches)
        .insert(
          BranchesCompanion.insert(
            name: 'فرع 2',
            globalId: const Value('gid-chq-br2'),
          ),
        );
    partyId = await db
        .into(db.parties)
        .insert(PartiesCompanion.insert(name: 'عميل شيكات'));

    // في النافذة (اليوم..+7): فرع1 100، فرع2 200، بلا فرع 50.
    await paper(amount: 100, due: now.add(const Duration(days: 2)), branchId: branch1);
    await paper(amount: 200, due: now.add(const Duration(days: 5)), branchId: branch2);
    await paper(amount: 50, due: now.add(const Duration(days: 1)));
    // خارج النافذة أو مستبعَدة: بعد 8 أيام، أمس، محصَّل، ورقة غير شيك، محذوف.
    await paper(amount: 1000, due: now.add(const Duration(days: 8)), branchId: branch1);
    await paper(amount: 1000, due: now.subtract(const Duration(days: 1)), branchId: branch1);
    await paper(amount: 1000, due: now.add(const Duration(days: 3)), branchId: branch1, status: 'cashed');
    await paper(amount: 1000, due: now.add(const Duration(days: 3)), branchId: branch1, type: 'promissory_note');
    await paper(amount: 1000, due: now.add(const Duration(days: 3)), branchId: branch1, deleted: true);

    await db.select(db.users).get();
    await pumpEventQueue(times: 1000);
    spy.statements.clear();
  });

  tearDown(() => db.close());

  test('كل الفروع: يشمل الأوراق بلا فرع (350 في 3 شيكات)', () async {
    final r = await svc.dueCheques(financeUser, now: now);
    expect(r.count, 3);
    expect(r.total, closeTo(350, 0.001));
  });

  test('فرع محدد: لا تدخل الأوراق بلا فرع ولا فرع آخر', () async {
    final r = await svc.dueCheques(financeUser, branchId: branch1, now: now);
    expect(r.count, 1);
    expect(r.total, closeTo(100, 0.001));
  });

  test('نطاق مسموح {فرع1}: فرعه + بلا فرع، دون فرع2', () async {
    final r = await svc.dueCheques(
      financeUser,
      allowedBranchIds: {branch1},
      now: now,
    );
    expect(r.count, 2);
    expect(r.total, closeTo(150, 0.001));
  });

  test('فرع مختار خارج المسموح ونطاق فارغ ⇒ أصفار بلا SQL على الأوراق', () async {
    spy.statements.clear();
    final out = await svc.dueCheques(
      financeUser,
      branchId: branch2,
      allowedBranchIds: {branch1},
      now: now,
    );
    final empty = await svc.dueCheques(
      financeUser,
      allowedBranchIds: <int>{},
      now: now,
    );
    expect(out.count, 0);
    expect(empty.count, 0);
    expect(spy.statements.where((s) => s.contains('commercial_papers')), isEmpty);
  });

  test('بلا الصلاحية ⇒ FinanceAccessDenied وصفر SQL على commercial_papers', () async {
    spy.statements.clear();
    await expectLater(
      svc.dueCheques(cashierUser, now: now),
      throwsA(
        isA<FinanceAccessDenied>().having(
          (e) => e.code,
          'code',
          'dashboard_finance_view',
        ),
      ),
    );
    expect(spy.statements.where((s) => s.contains('commercial_papers')), isEmpty);
    expect(spy.statements, isNotEmpty, reason: 'فحص الصلاحية نفسه يقرأ القاعدة');
  });
}
