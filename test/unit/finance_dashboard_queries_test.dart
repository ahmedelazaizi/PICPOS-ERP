// test/unit/finance_dashboard_queries_test.dart
//
// استعلاماتُ «الأداء المالي» الجديدة (آخر مستندات المبيعات · الحركات المالية ·
// القيود المنتظرة) عبر `FinanceDashboardService` على قاعدة Drift في الذاكرة:
//  • مستخدمٌ يملك `dashboard_finance_view` ⇒ صفوفٌ صحيحةٌ بالترتيب والاستبعادات.
//  • حصرُ الفروع: نطاقٌ، فرعٌ مختار، نطاقٌ فارغ.
//  • مستخدمٌ بلا الصلاحية ⇒ `FinanceAccessDenied` **ولا SQL على جداول المال**.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/data/repositories/reporting_repository_impl.dart';
import 'package:picpos_erp/data/services/finance_dashboard_service.dart';
import 'package:picpos_erp/domain/models/finance_dashboard_models.dart';
import 'package:picpos_erp/domain/models/finance_dashboard_rows.dart';

/// يسجّل نصَّ كلّ جملةٍ تصل المنفِّذ.
class _SqlSpy extends QueryInterceptor {
  final List<String> statements = [];

  @override
  Future<List<Map<String, Object?>>> runSelect(
      QueryExecutor e, String s, List<Object?> a) {
    statements.add(s);
    return super.runSelect(e, s, a);
  }

  @override
  Future<void> runCustom(QueryExecutor e, String s, List<Object?> a) {
    statements.add(s);
    return super.runCustom(e, s, a);
  }

  @override
  Future<int> runInsert(QueryExecutor e, String s, List<Object?> a) {
    statements.add(s);
    return super.runInsert(e, s, a);
  }

  @override
  Future<int> runUpdate(QueryExecutor e, String s, List<Object?> a) {
    statements.add(s);
    return super.runUpdate(e, s, a);
  }

  @override
  Future<int> runDelete(QueryExecutor e, String s, List<Object?> a) {
    statements.add(s);
    return super.runDelete(e, s, a);
  }
}

/// جداولُ المال التي لا يجوز أن تُقرأ لمن لا يملك الصلاحية.
final _financeTables = RegExp(
  r'journal_entr|sales_invoice|safe_transactions|safes|parties|branches',
);

void main() {
  late _SqlSpy spy;
  late AppDatabase db;
  late FinanceDashboardService svc;
  late int financeUser;
  late int cashierUser;
  late int b1;
  late int b2;

  final from = DateTime(2026, 1, 1);
  final to = DateTime(2026, 12, 31, 23, 59, 59);
  FinanceQuery q({int? branchId}) => (from: from, to: to, branchId: branchId);

  Future<int> userWithRole(String roleName, String username) async {
    final role = await (db.select(db.roles)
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

  setUp(() async {
    spy = _SqlSpy();
    db = AppDatabase.withExecutor(markTestExecutor(NativeDatabase.memory(
      setup: (x) => x.execute('PRAGMA foreign_keys = ON;'),
    ).interceptWith(spy)));
    svc = FinanceDashboardService(db, ReportingRepositoryImpl(db));
    await db.syncDefaultAccounts();

    financeUser = await userWithRole('مدير مالي', 'fin_mgr');
    cashierUser = await userWithRole('كاشير', 'cashier1');

    b1 = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'فرع 1', globalId: const Value('gid-q-br1')));
    b2 = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'فرع 2', globalId: const Value('gid-q-br2')));
    final wh =
        await db.into(db.warehouses).insert(WarehousesCompanion.insert(name: 'W'));
    final cust = await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'عميل أ', isGlobal: const Value(true)));

    Future<void> sale(
      String no,
      DateTime date,
      double total, {
      int? branch,
      String status = 'completed',
      String saleType = 'default',
      bool deleted = false,
      int? customer,
    }) =>
        db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
              invoiceNumber: no,
              warehouseId: wh,
              userId: financeUser,
              invoiceDate: date,
              total: Value(total),
              branchId: Value(branch),
              status: Value(status),
              saleType: Value(saleType),
              isDeleted: Value(deleted),
              customerId: Value(customer),
            ));
    await sale('S-1', DateTime(2026, 2, 10), 100, branch: b1, customer: cust);
    await sale('S-2', DateTime(2026, 2, 11), 200, branch: b2);
    await sale('S-3', DateTime(2026, 2, 12), 50); // بلا فرع
    await sale('S-4', DateTime(2026, 2, 13), 30, branch: b1, saleType: 'return');
    await sale('S-VOID', DateTime(2026, 2, 14), 999, branch: b1, status: 'voided');
    await sale('S-DEL', DateTime(2026, 2, 15), 777, branch: b1, deleted: true);
    await sale('S-OLD', DateTime(2025, 1, 1), 555, branch: b1);

    final safe1 = await db.into(db.safes).insert(
        SafesCompanion.insert(name: 'ص1', branchId: Value(b1)));
    final safe2 = await db.into(db.safes).insert(
        SafesCompanion.insert(name: 'ص2', branchId: Value(b2)));

    Future<void> tx(
      String no,
      int safe,
      String type,
      double amount,
      DateTime at, {
      String? ref,
      int? party,
      bool deleted = false,
    }) =>
        db.into(db.safeTransactions).insert(SafeTransactionsCompanion.insert(
              voucherNumber: no,
              safeId: safe,
              transactionType: type,
              category: 'other',
              amount: amount,
              balanceAfter: 0,
              createdAt: Value(at),
              referenceType: Value(ref),
              partyId: Value(party),
              deletedAt: Value(deleted ? at : null),
            ));
    await tx('RV-1', safe1, 'receipt', 40, DateTime(2026, 3, 1), party: cust);
    await tx('PV-1', safe1, 'payment', 15, DateTime(2026, 3, 2));
    await tx('RV-2', safe2, 'receipt', 90, DateTime(2026, 3, 3));
    await tx('TR-1', safe1, 'transfer', 5, DateTime(2026, 3, 4));
    await tx('SALE-RCPT', safe1, 'receipt', 500, DateTime(2026, 3, 5),
        ref: 'sale'); // حركةُ فاتورة — ليست سنداً
    await tx('RV-DEL', safe1, 'receipt', 9, DateTime(2026, 3, 6), deleted: true);

    final cash = (await db.getAccountByCode('1111'))!.id;
    Future<void> je(
      String no,
      DateTime at,
      double debit, {
      int? branch,
      bool posted = true,
      bool auto = false,
      bool needsApproval = false,
      String? ref,
    }) async {
      final id = await db.into(db.journalEntries).insert(
            JournalEntriesCompanion.insert(
              entryNumber: no,
              entryDate: at,
              isPosted: Value(posted),
              isAutoPosted: Value(auto),
              needsApproval: Value(needsApproval),
              referenceType: Value(ref),
              branchId: Value(branch),
            ),
          );
      await db.into(db.journalEntryLines).insert(
          JournalEntryLinesCompanion.insert(
              entryId: id, accountId: cash, debit: Value(debit)));
    }

    await je('J-1', DateTime(2026, 3, 7), 100, branch: b1);
    await je('J-2', DateTime(2026, 3, 8), 70, branch: b2);
    await je('J-AUTO', DateTime(2026, 3, 9), 11, branch: b1, auto: true);
    await je('J-REF', DateTime(2026, 3, 10), 12, branch: b1, ref: 'sale');
    await je('J-PEND1', DateTime(2026, 3, 11), 13,
        branch: b1, posted: false, needsApproval: true);
    await je('J-PEND2', DateTime(2026, 3, 12), 14,
        branch: b2, posted: false, needsApproval: true);

    // مرحلةُ الإقلاع المؤجَّلة تقرأ جداولَ مالية على الاتصال نفسِه؛ نُفرِّغها
    // قبل التسجيل كي لا تُحسب على الخدمة.
    await db.select(db.users).get();
    await pumpEventQueue(times: 1000);
    spy.statements.clear();
  });

  tearDown(() => db.close());

  group('آخر مستندات المبيعات', () {
    test('الأحدثُ أولاً، بلا المحذوف/الملغى/خارج الفترة، ومع النوع والعميل والفرع',
        () async {
      final rows = await svc.recentSalesDocuments(financeUser, q());
      expect([for (final r in rows) r.number], ['S-4', 'S-3', 'S-2', 'S-1']);

      final s1 = rows.last;
      expect(s1.customer, 'عميل أ');
      expect(s1.branch, 'فرع 1');
      expect(s1.amount, 100);
      expect(s1.isReturn, isFalse);
      expect(rows.first.isReturn, isTrue, reason: 'sale_type = return');
      expect(rows[1].branch, '', reason: 'S-3 بلا فرع');
    });

    test('limit يقتطع الأحدث', () async {
      final rows = await svc.recentSalesDocuments(financeUser, q(), limit: 2);
      expect([for (final r in rows) r.number], ['S-4', 'S-3']);
    });

    test('نطاقٌ محصور {فرع1} يُبقي صفوفَ «بلا فرع» ويستبعد فرعَ 2', () async {
      final rows = await svc.recentSalesDocuments(financeUser, q(),
          allowedBranchIds: {b1});
      expect([for (final r in rows) r.number], ['S-4', 'S-3', 'S-1']);
    });

    test('فرعٌ مختارٌ بعينه لا يُنسَب إليه «بلا فرع»', () async {
      final rows = await svc.recentSalesDocuments(
          financeUser, q(branchId: b1),
          allowedBranchIds: {b1, b2});
      expect([for (final r in rows) r.number], ['S-4', 'S-1']);
    });

    test('فرعٌ مختارٌ خارج النطاق ونطاقٌ فارغٌ ⇒ لا صفوف ولا SQL ماليّ', () async {
      spy.statements.clear();
      expect(
          await svc.recentSalesDocuments(financeUser, q(branchId: b2),
              allowedBranchIds: {b1}),
          isEmpty);
      expect(
          await svc.recentSalesDocuments(financeUser, q(),
              allowedBranchIds: <int>{}),
          isEmpty);
      expect(spy.statements.where((s) => _financeTables.hasMatch(s)), isEmpty);
    });
  });

  group('الحركات المالية', () {
    test('اتّحادُ السندات والتحويل والقيود اليدويّة بالأحدث أولاً ودون غيرها',
        () async {
      final rows = await svc.recentMovements(financeUser, q());
      expect([for (final r in rows) r.number],
          ['J-2', 'J-1', 'TR-1', 'RV-2', 'PV-1', 'RV-1'],
          reason: 'لا حركةَ فاتورة ولا محذوف ولا قيداً تلقائياً/مرتبطاً/معلَّقاً');

      final byNo = {for (final r in rows) r.number: r};
      expect(byNo['PV-1']!.kind, FinanceMovementKind.payment);
      expect(byNo['PV-1']!.amount, -15, reason: 'الصرفُ خارجٌ (سالب)');
      expect(byNo['RV-1']!.amount, 40);
      expect(byNo['RV-1']!.party, 'عميل أ');
      expect(byNo['RV-1']!.branch, 'فرع 1');
      expect(byNo['TR-1']!.kind, FinanceMovementKind.transfer);
      expect(byNo['J-1']!.kind, FinanceMovementKind.journal);
      expect(byNo['J-1']!.amount, 100, reason: 'مجموعُ مدين القيد');
    });

    test('نطاقُ {فرع1}: حركاتُ فرع 1 فقط (الصندوقُ والقيد)', () async {
      final rows = await svc.recentMovements(financeUser, q(),
          allowedBranchIds: {b1});
      expect([for (final r in rows) r.number], ['J-1', 'TR-1', 'PV-1', 'RV-1']);
    });

    test('مرشِّحُ النوع', () async {
      final pay = await svc.recentMovements(financeUser, q(),
          kind: FinanceMovementKind.payment);
      expect([for (final r in pay) r.number], ['PV-1']);
      final jr = await svc.recentMovements(financeUser, q(),
          kind: FinanceMovementKind.journal);
      expect([for (final r in jr) r.number], ['J-2', 'J-1']);
      final rc = await svc.recentMovements(financeUser, q(),
          kind: FinanceMovementKind.receipt);
      expect([for (final r in rc) r.number], ['RV-2', 'RV-1']);
    });

    test('limit يقتطع بعد الدمج لا قبله', () async {
      final rows = await svc.recentMovements(financeUser, q(), limit: 3);
      expect([for (final r in rows) r.number], ['J-2', 'J-1', 'TR-1']);
    });

    test('نطاقٌ فارغٌ أو فرعٌ خارج النطاق ⇒ فارغ بلا SQL ماليّ', () async {
      spy.statements.clear();
      expect(
          await svc.recentMovements(financeUser, q(),
              allowedBranchIds: <int>{}),
          isEmpty);
      expect(
          await svc.recentMovements(financeUser, q(branchId: b2),
              allowedBranchIds: {b1}),
          isEmpty);
      expect(spy.statements.where((s) => _financeTables.hasMatch(s)), isEmpty);
    });
  });

  group('مؤشّرات المتابعة', () {
    test('القيودُ المنتظرةُ للاعتماد محصورةٌ بالنطاق', () async {
      expect((await svc.followUp(financeUser)).pendingApprovals, 2);
      expect(
          (await svc.followUp(financeUser, allowedBranchIds: {b1}))
              .pendingApprovals,
          1);
      expect(
          (await svc.followUp(financeUser, branchId: b2, allowedBranchIds: {b1, b2}))
              .pendingApprovals,
          1);
      expect(
          (await svc.followUp(financeUser, allowedBranchIds: <int>{}))
              .pendingApprovals,
          0);
    });
  });

  group('مستخدمٌ بلا الصلاحية (كاشير): رفضٌ وصفرُ SQL ماليّ', () {
    Future<void> expectDenied(Future<Object?> Function() call) async {
      spy.statements.clear();
      await expectLater(
        call(),
        throwsA(isA<FinanceAccessDenied>()
            .having((e) => e.code, 'code', 'dashboard_finance_view')),
      );
      final touched =
          spy.statements.where((s) => _financeTables.hasMatch(s)).toList();
      expect(touched, isEmpty,
          reason: 'رُفض الوصول لكن استُعلم من جداول المال:\n$touched');
      expect(spy.statements, isNotEmpty,
          reason: 'فحصُ الصلاحيّة نفسُه يقرأ القاعدة — المراقِبُ يعمل');
    }

    test('recentSalesDocuments',
        () => expectDenied(() => svc.recentSalesDocuments(cashierUser, q())));
    test('recentMovements',
        () => expectDenied(() => svc.recentMovements(cashierUser, q())));
    test('followUp', () => expectDenied(() => svc.followUp(cashierUser)));
  });
}
