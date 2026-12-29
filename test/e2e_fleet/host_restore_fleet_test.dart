// خ-1: استعادة نسخة على الرئيسي بعد أن أرسلت الأجهزة مبيعاتها.
//
// الرئيسي هنا SQLite في ملف، والاستعادة بمسار البرنامج نفسه (`PendingRestore`).
// التوأم على PostgreSQL، بـpg_dump وpg_restore: test/http_e2e/.
//
// قبل الإصلاح: الجهاز لا يحفظ ما أرسله مباشرة ولا يعلم بالاستعادة، فالبيع الذي
// بعد النسخة لا يبقى على الرئيسي ولا في الصادر.
@Timeout(Duration(minutes: 6))
library;

import 'dart:io';

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/database/pending_restore.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/id_namespace_service.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart';
import 'package:picpos_erp/services/pos_customer_receipt_rules.dart';
import 'package:picpos_erp/services/sync/host_epoch_follow.dart';
import 'package:picpos_erp/services/sync/sent_ledger.dart';

import '../helpers/fleet_harness.dart';
import '../helpers/pg_lan_host_harness.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  Fleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);

  late Directory dir;
  late Fleet fleet;
  late String mainFile;

  AppDatabase openMain() =>
      AppDatabase.withExecutor(NativeDatabase(File(mainFile)));

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('picpos_host_restore_');
    mainFile = p.join(dir.path, 'main.db');
    fleet = await Fleet.startMain(mainDb: openMain());
    await fleet.main.db.setSetting('pos_default_tax_rate', '0');
    for (final (device, user, password) in [
      (fleet.cashier, 'cashier', kCashPw),
      (fleet.accountant, 'accountant', kAcctPw),
    ]) {
      final report = await fleet.installClient(device, user, password);
      expect(report.ok, isTrue, reason: '$report');
      await IdNamespaceService.instance.ensureClientFloor(device.db);
    }
    await Fleet.grantPermissions(
        fleet.main.db, 'محاسب', ['sales_create', 'pos_payment_cash']);
    PendingRestore.openerOverride = (_) async => true;
  });
  tearDown(() async {
    PendingRestore.openerOverride = null;
    await fleet.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<void> signIn(FleetDevice d) => fleet.login(
      d,
      identical(d, fleet.cashier) ? 'cashier' : 'accountant',
      identical(d, fleet.cashier) ? kCashPw : kAcctPw);

  Future<void> sell(FleetDevice d, String gid, double total) async {
    await fleet.sell(d,
        invoiceNo: gid,
        globalId: gid,
        total: total,
        username: identical(d, fleet.cashier) ? 'cashier' : 'accountant');
    await fleet.settle();
  }

  Future<List<String?>> onMain() async => [
        for (final i
            in await fleet.main.db.select(fleet.main.db.salesInvoices).get())
          i.globalId
      ]..sort();

  Future<String> takeBackup() async {
    final file = p.join(dir.path, 'backup.db');
    await fleet.main.db.customStatement("VACUUM INTO '$file'");
    return file;
  }

  /// ما يفعله المستخدم: استعادة من البرنامج، ثم إغلاقه وفتحه.
  Future<void> restoreMain(String backup) async {
    await fleet.mainDown();
    await fleet.main.db.close();
    expect(await PendingRestore.schedule(backup, mainFile), isTrue);
    expect(await PendingRestore.apply(mainFile), isTrue);
    fleet.main = await PgLanHost.start(
      db: openMain(),
      legacyToken: true,
      now: () => fleet.now,
      innerShim: (inner) =>
          hostIsolation()(fleetDefectShim(() => fleet.shimOn)(inner)),
    );
    await fleet.main.serve(port: fleet.port);
  }

  /// صادر [d] بلا سجل النشاط (يُصفّ كغيره والمزامنة موقوفة).
  Future<List<SyncOutboxItem>> outbox(FleetDevice d) =>
      (d.db.select(d.db.syncOutbox)
            ..where((o) => o.targetTable.equals('activity_logs').not()))
          .get();

  test('بيع من فرعين، نسخة، بيع، استعادة: لا مبيعة تختفي ولا تتكرر', () async {
    await signIn(fleet.cashier);
    await sell(fleet.cashier, 'a-before', 10);
    final backup = await takeBackup();
    await sell(fleet.cashier, 'a-after-1', 5.8);
    await sell(fleet.cashier, 'a-after-2', 7);
    await signIn(fleet.accountant);
    await sell(fleet.accountant, 'b-after', 11.6);
    expect(await onMain(), ['a-after-1', 'a-after-2', 'a-before', 'b-after']);
    final lostIds = {
      for (final i
          in await fleet.main.db.select(fleet.main.db.salesInvoices).get())
        i.id: i.globalId,
    };

    await restoreMain(backup);
    expect(await onMain(), ['a-before']);

    // الجهاز يكتشف ويقف؛ والبيع مستمر ويبقى عنده.
    await signIn(fleet.cashier);
    await fleet.startWorker(fleet.cashier);
    await fleet.settle();
    await fleet.deltaPull(fleet.cashier, const ['products']);
    expect(HostEpochFollow.instance.pending.value, isNotNull);
    await sell(fleet.cashier, 'a-while-stopped', 3);
    await OfflineSyncWorker.instance.drainOutbox(force: true);
    expect(await onMain(), ['a-before'], reason: 'لا إرسال قبل الموافقة');
    expect(
        (await outbox(fleet.cashier))
            .where((o) => o.status == 'pending')
            .single
            .payload,
        contains('a-while-stopped'));

    final report = await HostEpochFollow.instance.recover();
    expect((report.resent, report.toReview, report.kept), (2, 0, 1));
    expect(HostEpochFollow.instance.pending.value, isNull);
    await fleet.drain(fleet.cashier);
    await fleet.settle();
    expect(await onMain(),
        ['a-after-1', 'a-after-2', 'a-before', 'a-while-stopped']);

    // الجهاز الثاني له مراجعته، ولا يمسّ ما أعاده الأول.
    await signIn(fleet.accountant);
    await fleet.startWorker(fleet.accountant);
    await fleet.deltaPull(fleet.accountant, const ['products']);
    expect(HostEpochFollow.instance.pending.value, isNotNull);
    expect((await HostEpochFollow.instance.recover()).resent, 1);
    await fleet.drain(fleet.accountant);
    await fleet.settle();
    const all = [
      'a-after-1', 'a-after-2', 'a-before', 'a-while-stopped', 'b-after', //
    ];
    expect(await onMain(), all);

    // ولا رقم صف لفاتورتين: ما ضاع مع النسخة لا يُعطى رقمه لغيره.
    for (final i
        in await fleet.main.db.select(fleet.main.db.salesInvoices).get()) {
      expect(lostIds[i.id], anyOf(isNull, i.globalId), reason: '#${i.id}');
    }

    // إعادة كل شيء ثانية لا تزيد فاتورة.
    await fleet.use(fleet.cashier);
    await fleet.startWorker(fleet.cashier);
    await fleet.cashier.db
        .customStatement("UPDATE sync_outbox SET status = 'pending'");
    await fleet.drain(fleet.cashier);
    expect(await onMain(), all);
  });

  test('ما لا يفحص الرئيسي هويته يُراجع ولا يُعاد، وفاتورة بلا حمولة تُسجَّل',
      () async {
    await signIn(fleet.cashier);
    await sell(fleet.cashier, 'a-before', 10);
    final backup = await takeBackup();
    final db = fleet.cashier.db;
    // تعديل قبله الرئيسي، وبيع أرسله إصدار سابق لا يحفظ الحمولة.
    await SentLedger.send<bool>(db, 'sales', 'update',
        {'id': 1, 'notes': 'x'}, 'key-update', () async => true);
    final wh = (await db.select(db.warehouses).get()).first.id;
    await db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
        invoiceNumber: 'OLD-1',
        invoiceDate: DateTime.now(),
        warehouseId: wh,
        userId: fleet.userIds['cashier']!,
        subtotal: const Value(4),
        total: const Value(4),
        globalId: const Value('old-build-sale')));

    await restoreMain(backup);
    await signIn(fleet.cashier);
    await fleet.deltaPull(fleet.cashier, const ['products']);
    final report = await HostEpochFollow.instance.recover();
    expect((report.resent, report.toReview), (0, 2));
    final refused =
        (await outbox(fleet.cashier)).where((o) => o.status == 'dead_letter');
    expect(refused.single.operation, 'update');
    expect(refused.single.lastError, contains('النسخة المستعادة'));
    final logged = (await db.select(db.syncConflictLog).get())
        .where((c) => c.clientPayload.contains('old-build-sale'));
    expect(logged.single.resolution, 'pending_review');
  });

  test('سند قبض البيع السريع: لا يُصفّ ولا صف له على الجهاز، ويعود مرة واحدة',
      () async {
    final main = fleet.main.db;
    await Fleet.grantPermissions(main, 'كاشير', ['pos_customer_receipt']);
    final cashierId = fleet.userIds['cashier']!;
    final till = await giveTill(main, cashierId);
    await main.openShift(cashierId, 0, branchId: fleet.branch1);
    final partyId = await main.insertParty(PartiesCompanion.insert(
        name: 'عميل السند',
        isCustomer: const Value(true),
        globalId: const Value('party-receipt')));
    await signIn(fleet.cashier);
    await fleet.deltaPull(fleet.cashier, const ['parties']);
    final backup = await takeBackup();
    Future<void> collect() => ClientPosReceiptInterceptor.submit(
        amount: 7,
        partyId: partyId,
        safeId: till!,
        userId: cashierId,
        description: 'قبض',
        globalId: 'receipt-after');
    Future<int> receipts() async => (await (fleet.main.db
                .select(fleet.main.db.safeTransactions)
              ..where((t) => t.globalId.equals('receipt-after')))
            .get())
        .length;
    await collect();
    await fleet.settle();
    expect(await receipts(), 1);

    await restoreMain(backup);
    expect(await receipts(), 0);
    await signIn(fleet.cashier);
    await fleet.startWorker(fleet.cashier);
    await fleet.deltaPull(fleet.cashier, const ['products']);
    // والمزامنة موقوفة يُقال السبب، لا «لا يُعرف هل قُيّد».
    await expectLater(collect(), throwsA(isA<PosReceiptRejected>()));
    expect((await HostEpochFollow.instance.recover()).resent, 1);
    await fleet.drain(fleet.cashier);
    await fleet.settle();
    expect(await receipts(), 1);
    expect((await outbox(fleet.cashier)).map((o) => o.status), ['synced']);
  });

  Future<List<double>> variances(String category) async => [
        for (final t in await (fleet.main.db
                .select(fleet.main.db.safeTransactions)
              ..where((t) => t.category.equals(category)))
            .get())
          t.amount,
      ];

  test('عجز وزيادة إقفال ثم نسخة ثم استعادة: مصروف واحد وقبض واحد', () async {
    await Fleet.grantPermissions(fleet.main.db, 'كاشير',
        ['pos_expense', 'treasury_receipts_create']);
    await signIn(fleet.cashier);
    // ما ترسله شاشة الإقفال: بلا معرّف.
    await ClientWriteInterceptor.createExpense(
        amount: 20, category: 'عجز خزينة', description: 'عجز عند إقفال اليوم');
    await ClientWriteInterceptor.createReceipt(
        amount: 5, category: 'زيادة خزينة', description: 'زيادة عند الإقفال');
    await fleet.settle();
    expect(await variances('عجز خزينة'), [20]);
    expect(await variances('زيادة خزينة'), [5]);

    final backup = await takeBackup();
    await restoreMain(backup);
    await signIn(fleet.cashier);
    await fleet.startWorker(fleet.cashier);
    await fleet.deltaPull(fleet.cashier, const ['products']);
    final report = await HostEpochFollow.instance.recover();
    await fleet.drain(fleet.cashier);
    await fleet.settle();
    expect(await variances('عجز خزينة'), [20]);
    expect(await variances('زيادة خزينة'), [5]);
    expect((report.resent, report.toReview, report.kept), (0, 0, 2));
  });

  test('ما أرسله إصدار سابق بلا معرّف، والشيك، يُراجع ولا يُعاد؛ والإلغاء '
      'وإقفال الوردية تحميهما حالتهما', () async {
    await signIn(fleet.cashier);
    final backup = await takeBackup();
    final db = fleet.cashier.db;
    Future<void> sent(String table, String op, Map<String, dynamic> body) =>
        SentLedger.send<bool>(
            db, table, op, body, 'key-$table-$op-${body.length}',
            () async => true);
    await sent('expenses', 'insert', {'amount': 20, 'category': 'عجز خزينة'});
    // الرئيسي لا يحفظ معرّف سند الشيك، فغيابه لا يعني أنه لم يصل.
    await sent('receipts', 'insert', {
      'amount': 9, 'category': 'x', 'globalId': 'cheque-1', //
      'paperType': 'cheque',
    });
    await sent('sales', 'void', {'id': 1, 'globalId': 'v', 'reason': 'r'});
    await sent('shifts', 'close', {'userId': 1});

    await restoreMain(backup);
    await signIn(fleet.cashier);
    await fleet.deltaPull(fleet.cashier, const ['products']);
    final report = await HostEpochFollow.instance.recover();
    expect((report.resent, report.toReview), (2, 2));
    final rows = await outbox(fleet.cashier);
    expect({
      for (final o in rows) '${o.targetTable}/${o.operation}': o.status,
    }, {
      'expenses/insert': 'dead_letter',
      'receipts/insert': 'dead_letter',
      'sales/void': isNot('dead_letter'),
      'shifts/close': isNot('dead_letter'),
    });
    expect(
        rows.firstWhere((o) => o.targetTable == 'expenses').lastError,
        contains('النسخة المستعادة'));
  });

  test('رئيسي لم يُستعَد: إعادة تشغيله لا توقف جهازاً', () async {
    await signIn(fleet.cashier);
    await sell(fleet.cashier, 'one', 10);
    await fleet.mainDown();
    await fleet.main.db.close();
    fleet.main = await PgLanHost.start(
        db: openMain(),
        legacyToken: true,
        now: () => fleet.now,
        innerShim: (inner) =>
            hostIsolation()(fleetDefectShim(() => fleet.shimOn)(inner)));
    await fleet.main.serve(port: fleet.port);
    await signIn(fleet.cashier);
    await sell(fleet.cashier, 'two', 10);
    expect(HostEpochFollow.instance.header, isNotNull);
    expect(HostEpochFollow.instance.pending.value, isNull);
    expect(await onMain(), ['one', 'two']);
  });

  test('رئيسي لا يجيب وقت المراجعة: لا يتغير شيء وتُعاد لاحقاً', () async {
    await signIn(fleet.cashier);
    final backup = await takeBackup();
    await sell(fleet.cashier, 'after', 10);
    await restoreMain(backup);
    await signIn(fleet.cashier);
    await fleet.deltaPull(fleet.cashier, const ['products']);
    final waiting = HostEpochFollow.instance.pending.value;
    expect(waiting, isNotNull);

    await fleet.main.stopServing();
    await expectLater(HostEpochFollow.instance.recover(), throwsA(anything));
    expect(HostEpochFollow.instance.pending.value, waiting);
    expect((await outbox(fleet.cashier)).single.status, 'synced');

    await fleet.mainUp();
    expect((await HostEpochFollow.instance.recover()).resent, 1);
  });
}
