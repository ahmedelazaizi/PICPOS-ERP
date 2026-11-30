// P-1 بند ٤ (قرار المحاسب rd 1): تحصيلُ المندوب ومصروفُه يُقيَّدان بتاريخ
// **إصدارهما** لا وصولهما، وفترةُ الإصدار المقفلةُ لا تُرحَّل: `period_closed`
// ويبقى المستندُ في طابور التعارض بحمولته الكاملة بلا إعادة محاولة تلقائية
// (جسرٌ حتى آلية التعليق LD-1).
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_document_poster.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_api.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_sync_service.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();

void main() {
  late AppDatabase db;
  late AccountingService accounting;
  late int userId, safeId, recBookId, payBookId;
  late String repGid, safeGid, customerGid, recBookGid, payBookGid, fuelGid;
  late DateTime issue; // قبل 40 يوماً: شهرٌ غير شهر الوصول، والفترتان مفتوحتان

  Future<String> gidOf(String table, int id) async => (await db.customSelect(
        'SELECT global_id FROM $table WHERE id = ?',
        variables: [Variable<int>(id)],
      ).getSingle())
          .data['global_id'] as String;

  setUp(() async {
    SyncInterceptor.instance = null;
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    final now = DateTime.now();
    issue = DateTime(now.year, now.month, now.day, 12)
        .subtract(const Duration(days: 40));
    final fyRows = await db.select(db.fiscalYears).get();
    final start = DateTime(now.year - 1, 1, 1);
    final end = DateTime(now.year + 1, 12, 31);
    if (fyRows.isEmpty) {
      await db.into(db.fiscalYears).insert(FiscalYearsCompanion.insert(
            name: 'FY-P1',
            startDate: start,
            endDate: end,
            isClosed: const Value(false),
          ));
    } else {
      await (db.update(db.fiscalYears)..where((f) => f.id.equals(fyRows.first.id)))
          .write(FiscalYearsCompanion(
              startDate: Value(start), endDate: Value(end), isClosed: const Value(false)));
    }    accounting = AccountingService(DriftAccountingRepository(db), _StubParties(),
        _StubTreasury(), _StubProducts(), _StubInventory(), _StubSettings(), _StubAudit());
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'p1_poster', isSystemRole: const Value(false)));
    userId = await db.createUser(
        username: 'p1_poster', password: 'pw123456', displayName: 'P1', roleId: roleId);
    repGid = _uuid.v4();
    safeGid = _uuid.v4();
    customerGid = _uuid.v4();
    final repId = await db.into(db.employees).insert(
        EmployeesCompanion.insert(name: 'Rep P1', globalId: Value(repGid)));
    safeId = await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'Custody P1', balance: const Value(500), globalId: Value(safeGid)));
    await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'Cust P1', isCustomer: const Value(true), globalId: Value(customerGid)));
    recBookId = await db.createVoucherBook(
        type: 'receipt', rangeFrom: 1, rangeTo: 50, prefix: 'Q-', holderEmployeeId: repId);
    payBookId = await db.createVoucherBook(
        type: 'payment', rangeFrom: 1, rangeTo: 50, prefix: 'P-', holderEmployeeId: repId);
    recBookGid = await gidOf('voucher_books', recBookId);
    payBookGid = await gidOf('voucher_books', payBookId);
    fuelGid = (await db.listFieldExpenseCategories())
        .firstWhere((c) => c.name == 'وقود')
        .globalId!;
  });

  tearDown(() async {
    SyncInterceptor.instance = null;
    await db.close();
  });

  Map<String, Object?> collection(double amount, int leaf) => {
        'kind': 'collection',
        'globalId': _uuid.v4(),
        'number': 'Q-$leaf',
        'date': issue.toUtc().toIso8601String(),
        'customerGlobalId': customerGid,
        'repEmployeeGlobalId': repGid,
        'safeGlobalId': safeGid,
        'amount': amount,
        'bookGlobalId': recBookGid,
        'bookNumber': leaf,
      };

  Map<String, Object?> expense(double amount, int leaf) => {
        'kind': 'expense',
        'globalId': _uuid.v4(),
        'number': 'P-$leaf',
        'date': issue.toUtc().toIso8601String(),
        'repEmployeeGlobalId': repGid,
        'safeGlobalId': safeGid,
        'amount': amount,
        'bookGlobalId': payBookGid,
        'bookNumber': leaf,
        'categoryGlobalId': fuelGid,
        'categoryName': 'وقود',
        'overCustody': false,
      };

  CloudDocumentPoster poster() =>
      CloudDocumentPoster(db, accounting, postingUserId: userId);

  bool sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> closeMonthOf(DateTime d) async {
    final fy = await db.select(db.fiscalYears).getSingle();
    final n = await (db.update(db.accountingPeriods)
          ..where((p) => p.month.equals(d.month) & p.year.equals(d.year)))
        .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
    if (n > 0) return;
    await db.into(db.accountingPeriods).insert(AccountingPeriodsCompanion.insert(
          fiscalYearId: fy.id,
          name: '${d.month}/${d.year}',
          month: d.month,
          year: d.year,
          startDate: DateTime(d.year, d.month, 1),
          endDate: DateTime(d.year, d.month + 1, 0),
          isClosed: const Value(true),
        ));
  }
  test('تحصيلٌ صدر قبل 40 يوماً ووصل اليوم والفترتان مفتوحتان ⇒ يُقيَّد بتاريخ الإصدار',
      () async {
    final doc = collection(125.500, 1);
    final ref = await poster().post(doc);

    final txn = await (db.select(db.safeTransactions)
          ..where((t) => t.id.equals(int.parse(ref.desktopRef))))
        .getSingle();
    expect(txn.amount, 125.500);
    expect(sameDay(txn.createdAt, issue), isTrue,
        reason: 'تاريخ السند ${txn.createdAt} لا تاريخ الإصدار $issue');
    final je = await (db.select(db.journalEntries)
          ..where((e) =>
              e.referenceType.equals('receipt_voucher') &
              e.referenceId.equals(txn.id)))
        .getSingle();
    expect(sameDay(je.entryDate, issue), isTrue,
        reason: 'تاريخ القيد ${je.entryDate} لا تاريخ الإصدار $issue');
    expect(sameDay(je.entryDate, DateTime.now()), isFalse);
  });

  test('مصروفٌ صدر قبل 40 يوماً ⇒ سند الصرف وقيده بتاريخ الإصدار', () async {
    final ref = await poster().post(expense(12.500, 1));
    final txn = await (db.select(db.safeTransactions)
          ..where((t) => t.id.equals(int.parse(ref.desktopRef))))
        .getSingle();
    expect(sameDay(txn.createdAt, issue), isTrue);
    final je = await (db.select(db.journalEntries)
          ..where((e) =>
              e.referenceType.equals('payment_voucher') &
              e.referenceId.equals(txn.id)))
        .getSingle();
    expect(sameDay(je.entryDate, issue), isTrue);
  });

  test('الصادرُ في شهر مقفل ⇒ period_closed: لا سند ولا قيد ولا رصيد', () async {
    await closeMonthOf(issue);
    final safeBefore = (await db.getSafeById(safeId))!.balance;
    for (final doc in [collection(125.500, 1), expense(12.500, 1)]) {
      await expectLater(
          poster().post(doc),
          throwsA(isA<CloudPostingException>()
              .having((e) => e.reason, 'reason', startsWith('period_closed'))));
    }
    expect(await db.select(db.safeTransactions).get(), isEmpty);
    expect(await db.select(db.journalEntries).get(), isEmpty);
    expect((await db.getSafeById(safeId))!.balance, safeBefore);
  });

  test('طابور التعارض: الحمولة كاملة والسبب period_closed ولا إعادة محاولة تلقائية',
      () async {
    await closeMonthOf(issue);
    final col = collection(125.500, 1);
    final exp = expense(12.500, 2);
    final failed = <String, String>{};
    var pendingCalls = 0;
    final client = MockClient((req) async {
      http.Response json(Object o) =>
          http.Response(jsonEncode(o), 200, headers: {'content-type': 'application/json'});
      switch ('${req.method} ${req.url.path}') {
        case 'GET /desktop/ping':
          return json({'company': {'globalId': 'c', 'name': 'Fake'}, 'pending': {}});
        case 'GET /desktop/documents/pending':
          pendingCalls++;
          return json({'documents': [col, exp]});
        case 'POST /desktop/documents/ack':
          for (final r in ((jsonDecode(req.body) as Map)['results'] as List).cast<Map>()) {
            if (r['status'] != 'posted') failed['${r['globalId']}'] = '${r['reason']}';
          }
          return json({'results': []});
        case 'POST /desktop/master':
          return json({'applied': {}, 'skipped': []});
      }
      return http.Response('{"error":"not_found"}', 404);
    });
    final sync = CloudSyncService(
      db: db,
      api: CloudLinkApi(
          const CloudLinkCredentials(baseUrl: 'http://fake', linkId: 'l', secret: 's'),
          client: client),
      accounting: accounting,
      postingUserId: userId,
    );

    final r1 = await sync.runOnce();
    expect(r1.conflicts, 2);
    expect(failed[col['globalId']], startsWith('period_closed'));
    expect(failed[exp['globalId']], startsWith('period_closed'));
    final conflicts = await db.listCloudSyncConflicts();
    expect(conflicts.every((c) => c.reason!.startsWith('period_closed')), isTrue);
    final payload = (await db.customSelect(
      'SELECT payload FROM cloud_sync_documents WHERE global_id = ?',
      variables: [Variable<String>(col['globalId'] as String)],
    ).getSingle())
        .data['payload'] as String;
    expect((jsonDecode(payload) as Map)['amount'], 125.500);

    // الدورةُ الثانية: لا إعادة محاولة (تنتظر المشغّل) ولا سندات.
    final r2 = await sync.runOnce();
    expect(r2.conflicts, 0);
    expect(r2.skippedConflicts, 2);
    expect(pendingCalls, 2);
    expect(await db.select(db.safeTransactions).get(), isEmpty);
  });
}

class _StubParties implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('not used here');
}

class _StubTreasury implements ITreasuryRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('not used here');
}

class _StubProducts implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('not used here');
}

class _StubInventory implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('not used here');
}

class _StubSettings implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('not used here');
}

class _StubAudit implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation inv) => throw UnsupportedError('not used here');
}