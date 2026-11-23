// DEFECT-104: حدث record_deleted الواصل عبر WebSocket كان يكتب deleted_at وحده (UPDATE عام) فيبقى
// قيد اليومية is_deleted=0 ومحتسَباً في أرصدة الحسابات. الآن يكتب الخانتين معاً ويعيد الأرصدة بالدالة المشتركة،
// وكذلك الفواتير والدفعات (is_deleted). كل سيناريو ينتهي برصيد/علم خاطئ قبل الإصلاح (بأرقام ثلاث خانات).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/sync_service.dart';
import 'package:picpos_erp/services/websocket_sync_client.dart';

import '../helpers/ledger_balance_oracles.dart';

void main() {
  late AppDatabase db;
  late List<int> acc;
  final date = DateTime(2026, 8, 27);
  final ws = WebSocketSyncClient.instance;

  Future<int> storedMilli(int id) async =>
      milli((await (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle()).balance);

  Future<int> post(List<(int, double, double)> ls) => db.createJournalEntry(
        description: 't',
        date: date,
        lines: [for (final (a, dr, cr) in ls) JournalLine(accountId: a, debit: dr, credit: cr)],
        referenceType: 'manual',
      );

  Future<JournalEntryData> entry(int id) =>
      (db.select(db.journalEntries)..where((e) => e.id.equals(id))).getSingle();

  setUp(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    DiagnosticLogger.enableTestMode();
    db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
    final n = DateTime.now();
    try {
      await db.into(db.fiscalYears).insert(FiscalYearsCompanion.insert(
          name: '${n.year}', startDate: DateTime(n.year, 1, 1), endDate: DateTime(n.year, 12, 31), isClosed: const Value(false)));
    } catch (_) {}
    acc = [for (final a in (await db.select(db.accounts).get()).where((a) => a.accountNature == 'detail').take(3)) a.id];
    expect(acc.length, 3);
    SyncService(serverUrl: 'http://fake-server', localDb: db); // يضبط SyncService.instance
  });
  tearDown(() => db.close());

  group('journal_entries', () {
    test('قيد مدين 250.125 يُحذف عبر الحدث: is_deleted=1 وdeleted_at معاً والرصيد يعود 0.000', () async {
      final id = await post([(acc[0], 250.125, 0), (acc[1], 0, 250.125)]);
      expect(await storedMilli(acc[0]), 250125);
      expect(await storedMilli(acc[1]), -250125);

      await ws.handleRecordDeletedForTest('journal_entries', id);

      final e = await entry(id);
      expect(e.isDeleted, isTrue, reason: 'كان يبقى false');
      expect(e.deletedAt, isNotNull);
      expect(await storedMilli(acc[0]), 0, reason: 'كان يبقى 250.125');
      expect(await storedMilli(acc[1]), 0, reason: 'كان يبقى -250.125');
      expect(await compareAllAccounts(db, ctx: 'ws delete'), lessThan(1e-6));
    });

    test('قيد واحد من اثنين على الحساب نفسه: يُستبعد 0.001 فقط ويبقى 100.500', () async {
      await post([(acc[0], 100.5, 0), (acc[2], 0, 100.5)]);
      final id = await post([(acc[0], 0.001, 0), (acc[2], 0, 0.001)]);
      expect(await storedMilli(acc[0]), 100501);
      await ws.handleRecordDeletedForTest('journal_entries', id);
      expect(await storedMilli(acc[0]), 100500, reason: 'كان يبقى 100.501');
      expect(await storedMilli(acc[2]), -100500);
      await compareAllAccounts(db, ctx: 'ws delete partial');
    });

    test('صف تالف سابقاً (deleted_at بلا is_deleted): الحدث يشفيه ويبقي deleted_at الأقدم', () async {
      final id = await post([(acc[0], 77.777, 0), (acc[1], 0, 77.777)]);
      final old = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
      await (db.update(db.journalEntries)..where((e) => e.id.equals(id))).write(JournalEntriesCompanion(deletedAt: Value(old)));
      expect(await storedMilli(acc[0]), 77777, reason: 'تمهيد: الحذف وحده لا يُنزل الرصيد');

      await ws.handleRecordDeletedForTest('journal_entries', id);

      final e = await entry(id);
      expect(e.isDeleted, isTrue);
      expect(e.deletedAt!.millisecondsSinceEpoch, old.millisecondsSinceEpoch, reason: 'deleted_at الأقدم لا يُستبدل');
      expect(await storedMilli(acc[0]), 0, reason: 'كان يبقى 77.777');
    });

    test('تكرار الحدث idempotent ولا يغيّر الأرصدة', () async {
      await post([(acc[0], 9.999, 0), (acc[1], 0, 9.999)]);
      final id = await post([(acc[0], 250.125, 0), (acc[1], 0, 250.125)]);
      await ws.handleRecordDeletedForTest('journal_entries', id);
      await ws.handleRecordDeletedForTest('journal_entries', id);
      expect(await storedMilli(acc[0]), 9999);
      await compareAllAccounts(db, ctx: 'ws delete twice');
    });

    test('معرّف خادم غير موجود محلياً: لا يرمي ولا يمسّ الأرصدة', () async {
      await post([(acc[0], 5.5, 0), (acc[1], 0, 5.5)]);
      await ws.handleRecordDeletedForTest('journal_entries', 987654);
      expect(await storedMilli(acc[0]), 5500);
    });
  });

  group('بقية الجداول التي فيها is_deleted', () {
    late int wh, user, customer, supplier, safe;
    setUp(() async {
      wh = await db.into(db.warehouses).insert(WarehousesCompanion.insert(name: 'W'));
      user = await db.into(db.users).insert(UsersCompanion.insert(username: 'user1', passwordHash: 'x', displayName: 'U'));
      customer = await db.into(db.parties).insert(PartiesCompanion.insert(name: 'C'));
      supplier = await db.into(db.parties).insert(PartiesCompanion.insert(name: 'S', isSupplier: const Value(true)));
      safe = await db.into(db.safes).insert(SafesCompanion.insert(name: 'SF'));
    });

    test('فاتورة بيع 123.456', () async {
      final id = await db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
          invoiceNumber: 'S-1', warehouseId: wh, userId: user, customerId: Value(customer), invoiceDate: date, total: const Value(123.456)));
      await ws.handleRecordDeletedForTest('sales_invoices', id);
      final r = await (db.select(db.salesInvoices)..where((s) => s.id.equals(id))).getSingle();
      expect(r.isDeleted, isTrue, reason: 'كان يبقى false فتظلّ في التقارير');
      expect(r.deletedAt, isNotNull);
    });

    test('فاتورة شراء 321.654', () async {
      final id = await db.into(db.purchaseInvoices).insert(PurchaseInvoicesCompanion.insert(
          invoiceNumber: 'P-1', supplierId: supplier, warehouseId: wh, invoiceDate: date, total: const Value(321.654)));
      await ws.handleRecordDeletedForTest('purchase_invoices', id);
      final r = await (db.select(db.purchaseInvoices)..where((s) => s.id.equals(id))).getSingle();
      expect(r.isDeleted, isTrue);
      expect(r.deletedAt, isNotNull);
    });

    test('دفعة 400.125', () async {
      final id = await db.into(db.payments).insert(PaymentsCompanion.insert(
          paymentNumber: 'PAY-1', paymentDate: date, amount: 400.125, partyId: Value(customer), safeId: safe, paymentType: 'receipt'));
      await ws.handleRecordDeletedForTest('payments', id);
      final r = await (db.select(db.payments)..where((s) => s.id.equals(id))).getSingle();
      expect(r.isDeleted, isTrue);
      expect(r.deletedAt, isNotNull);
    });

    test('جدول بلا is_deleted (parties): السلوك القديم حرفياً — deleted_at فقط', () async {
      await ws.handleRecordDeletedForTest('parties', customer);
      final r = await (db.select(db.parties)..where((s) => s.id.equals(customer))).getSingle();
      expect(r.deletedAt, isNotNull);
    });
  });
}
