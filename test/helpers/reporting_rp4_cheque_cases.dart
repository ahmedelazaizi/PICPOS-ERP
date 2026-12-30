// تحصيل الشيك يحرّك الصندوق بسطر في حركة الخزينة، على المحرّكين.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/reporting/datasets/cash/cash_sources.dart';
import 'package:picpos_erp/data/reporting/engine/local_report_engine.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';

import 'reporting_sales_fixture.dart';

void reportingRp4ChequeCases({
  required Future<AppDatabase> Function() boot,
  required Future<void> Function() dispose,
}) {
  late AppDatabase db;
  late ReportingFixture f;
  late int customer, supplier;
  var serial = 0;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  Future<int> paper(double amount, {String direction = 'received'}) =>
      db.createCommercialPaper(
          paperNumber: 'RP4-${++serial}',
          type: 'cheque',
          direction: direction,
          partyId: direction == 'received' ? customer : supplier,
          amount: amount,
          issueDate: today,
          dueDate: today);

  Future<void> move(int id, String status) =>
      db.changePaperStatus(paperId: id, newStatus: status, changedBy: f.user);

  Future<Safe> safe(String type) async =>
      (await db.getDefaultSafeByType(type))!;

  Future<List<SafeTransactionData>> rowsOf(int paperId) =>
      (db.select(db.safeTransactions)
            ..where((t) =>
                t.referenceId.equals(paperId) &
                t.referenceType.like('commercial_paper%')))
          .get();

  Future<int> entries(int paperId) async => (await (db
              .select(db.journalEntries)
            ..where((e) =>
                e.referenceType.equals('commercial_paper') &
                e.referenceId.equals(paperId)))
          .get())
      .length;

  Future<ReportResult> treasury(int safeId) => LocalReportEngine(
        db,
        environment: ReportEnvironment(
            isLite: false,
            featureEnabled: (_) => true,
            eInvoicePlatform: null),
        sources: cashReportSources(db),
      ).run(
        ReportRequest(
          reportId: 'cb_treasury',
          period: ReportPeriod(today, today),
          filters: {'safe': safeId},
          allRows: true,
        ),
        access: ReportAccess(can: (_) => true),
      );

  setUpAll(() async {
    db = await boot();
    f = ReportingFixture(db);
    await f.seed();
    customer = await f.customer('عميل الشيكات');
    supplier = await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'مورد الشيكات', isSupplier: const Value(true)));
    for (final type in ['cash', 'bank']) {
      if (await db.getDefaultSafeByType(type) == null) {
        await db.into(db.safes).insert(SafesCompanion.insert(
            name: 'خزنة $type', safeType: Value(type)));
      }
    }
  });
  tearDownAll(dispose);

  test('التحصيل النقدي المباشر: سطر قبض ورصيد جارٍ مطابق، والقيد كما هو',
      () async {
    final before = await safe('cash');
    final id = await paper(30.5);
    await move(id, 'cashed');
    final posted = await entries(id);

    final after = await safe('cash');
    expect(after.balance - before.balance, closeTo(30.5, 1e-9));
    final row = (await rowsOf(id)).single;
    expect(row.safeId, before.id);
    expect(row.transactionType, 'receipt');
    expect(row.amount, 30.5);
    expect(row.userId, f.user);
    expect(row.balanceAfter, closeTo(after.balance, 1e-9));

    final report = await treasury(before.id);
    expect(report.totals['receipts'], 30500);
    expect(report.rows.last['safe_balance_after'],
        (after.balance * 1000).round());

    // إعادة الحالة نفسها لا تحرّك الصندوق ولا تكتب سطراً ثانياً ولا قيداً.
    await move(id, 'cashed');
    expect(await rowsOf(id), hasLength(1));
    expect(await entries(id), posted);
    expect((await safe('cash')).balance, after.balance);
  });

  test('برسم التحصيل ثم التحصيل في البنك، والصادر يُصرف منه', () async {
    final bank = await safe('bank');
    final received = await paper(12.25);
    await move(received, 'deposited');
    expect(await rowsOf(received), isEmpty);
    await move(received, 'collected');
    final issued = await paper(5, direction: 'issued');
    await move(issued, 'cashed');

    expect((await rowsOf(received)).single.transactionType, 'receipt');
    final paid = (await rowsOf(issued)).single;
    expect(paid.transactionType, 'payment');
    expect(paid.safeId, bank.id);
    final after = await safe('bank');
    expect(after.balance - bank.balance, closeTo(7.25, 1e-9));
    final report = await treasury(bank.id);
    expect(report.totals['receipts'], 12250);
    expect(report.totals['payments'], 5000);
    expect(report.rows.last['safe_balance_after'],
        (after.balance * 1000).round());
  });

  test('الارتداد قبل التحصيل لا يحرّك الصندوق، وبعده مرفوض', () async {
    final bank = await safe('bank');
    final bounced = await paper(9);
    await move(bounced, 'deposited');
    await move(bounced, 'bounced');
    expect(await rowsOf(bounced), isEmpty);
    expect((await safe('bank')).balance, bank.balance);

    final collected = await paper(4);
    await move(collected, 'cashed');
    await expectLater(move(collected, 'bounced'), throwsStateError);
    expect(await rowsOf(collected), hasLength(1));
  });

  // بذرةُ PostgreSQL تربط خزائنَها بالفرع؛ وهذا يجعل المحرّكين سواءً.
  test('بلا فرعٍ معروف لا يسبق الصندوقُ الرئيسيُّ خزنةَ الفرع الافتراضية',
      () async {
    final till = await safe('cash');
    final branch = await f.branch('فرع الشيك');
    await (db.update(db.safes)..where((s) => s.id.equals(till.id)))
        .write(SafesCompanion(branchId: Value(branch)));
    final shared = await (db.select(db.safes)
          ..where((s) =>
              s.safeType.equals('cash') &
              s.isDefault.equals(false) &
              s.branchId.isNull()))
        .get();
    expect(shared, isNotEmpty);

    final id = await paper(2);
    await move(id, 'cashed');
    expect((await rowsOf(id)).single.safeId, till.id);
  });
}
