// «ت0» — مصمّم التقارير: الملكيّة ونطاق الفرع وصلاحية التكلفة والرواتب،
// مفروضةً في المستودع الذي تمرّ به شاشتا المصمّم.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/reporting_repository_impl.dart';
import 'package:picpos_erp/domain/models/report_access.dart';

void main() {
  late AppDatabase db;
  late int owner, other, branchA, branchB;

  ReportingRepositoryImpl repoFor(
    int userId, {
    bool admin = false,
    bool cost = false,
    Set<int>? branches,
  }) =>
      ReportingRepositoryImpl(db,
          access: () async => ReportAccess(
                userId: userId,
                isAdmin: admin,
                canViewCost: cost,
                allowedBranchIds: branches,
              ));

  setUp(() async {
    db = AppDatabase.forTesting();
    final role = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'دور', isSystemRole: const Value(false)));
    // كلمةٌ لكلّ مستخدم: `createUser` يرفض المكرّرة.
    Future<int> user(String name) => db.createUser(
        username: name,
        password: 'pw-$name',
        displayName: name,
        roleId: role);
    owner = await user('owner_t0');
    other = await user('other_t0');
    Future<int> branch(String name) =>
        db.into(db.branches).insert(BranchesCompanion.insert(name: name));
    branchA = await branch('أ');
    branchB = await branch('ب');
    final wh = (await db.getDefaultWarehouse())!.id;
    for (final (number, branchId) in [('A-1', branchA), ('B-1', branchB)]) {
      await db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
            invoiceNumber: number,
            warehouseId: wh,
            userId: owner,
            invoiceDate: DateTime(2026, 12, 1),
            branchId: Value(branchId),
          ));
    }
  });

  tearDown(() => db.close());

  Future<int> save(
    ReportingRepositoryImpl repo, {
    String entity = 'sales_invoices',
    String columns = 'invoice_number',
    String? filters,
    bool shared = false,
  }) =>
      repo.createCustomReport(
          name: 'ت0',
          sourceEntity: entity,
          columns: columns,
          filters: filters,
          isShared: shared);

  test('المستخدم يرى تقاريرَه والمشتركةَ فقط، والمديرُ يرى الكلّ', () async {
    final private = await save(repoFor(owner));
    final shared = await save(repoFor(owner), shared: true);

    final seen = await repoFor(other).getCustomReports();
    final all = await repoFor(other, admin: true).getCustomReports();

    expect([for (final r in seen) r.id], [shared]);
    expect({for (final r in all) r.id}, {private, shared});
    await expectLater(repoFor(other).executeReport(private), throwsStateError);
  });

  test('لا يحذف تقريرَ غيرِه ولو كان مشتركاً، ويحذف مالكُه', () async {
    final id = await save(repoFor(owner), shared: true);

    await expectLater(repoFor(other).deleteCustomReport(id), throwsStateError);
    expect(await db.getCustomReport(id), isNotNull);

    await repoFor(owner).deleteCustomReport(id);
    expect(await db.getCustomReport(id), isNull);
  });

  test('التشغيل محصورٌ بفروع المستخدم ولو لم تمرّر الشاشةُ نطاقاً', () async {
    final repo = repoFor(owner, branches: {branchA});
    final id = await save(repo);

    final rows = await repo.executeReport(id);
    final widened =
        await repo.executeReport(id, allowedBranchIds: {branchA, branchB});
    final outside = await repo.executeReport(id, allowedBranchIds: {branchB});

    expect([for (final r in rows) r['invoice_number']], ['A-1']);
    expect([for (final r in widened) r['invoice_number']], ['A-1']);
    expect(outside, isEmpty);
  });

  test('بلا صلاحية التكلفة: العمود والفلتر وSELECT * مرفوضة', () async {
    final repo = repoFor(owner);
    final column =
        await save(repo, entity: 'products', columns: 'name,cost');
    final raw =
        await save(repo, entity: 'products', columns: 'name,cost_price');
    final filtered = await save(repo,
        entity: 'products',
        columns: 'name',
        filters: '[{"field":"cost","op":">","value":1}]');
    final wholeRow = await save(repo, entity: 'products', columns: '');

    for (final id in [column, raw, filtered, wholeRow]) {
      await expectLater(repo.executeReport(id), throwsStateError,
          reason: 'report $id');
    }
    await expectLater(
        repoFor(owner, cost: true).executeReport(column), completes);
  });

  test('قيمةُ فلترٍ تحوي «cost» ليست عمودَ تكلفة', () async {
    final repo = repoFor(owner);
    final id = await save(repo,
        entity: 'products',
        columns: 'name',
        filters: '[{"field":"name","op":"contains","value":"Costa"}]');

    await expectLater(repo.executeReport(id), completes);
  });

  test('بلا صلاحية الرواتب: عمودُ الراتب مرفوض', () async {
    final repo = repoFor(owner);
    final id = await save(repo, entity: 'employees', columns: 'name,salary');

    await expectLater(repo.executeReport(id), throwsStateError);
  });
}
