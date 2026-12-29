// خ-1: سجل ما قبله الرئيسي صفوف `synced` في `sync_outbox`. لا يُعاد إرسالها، ولا
// تُعدّ معلقة أمام المستخدم، ولا تنمو بلا حد.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/repositories/sync_repository_impl.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/stranded_outbox_triage.dart';
import 'package:picpos_erp/services/sync/host_epoch_follow.dart';
import 'package:picpos_erp/services/sync/sent_ledger.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUp(() async {
    db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
  });
  tearDown(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    await db.close();
  });

  Future<void> send(String gid) => SentLedger.send<int>(db, 'sales', 'insert',
      {'globalId': gid, 'total': 1}, 'key-$gid', () async => 1);

  Future<int> row(String status, {required DateTime created, DateTime? sent}) =>
      db.into(db.syncOutbox).insert(SyncOutboxCompanion.insert(
          targetTable: 'sales',
          recordId: '1',
          operation: 'insert',
          payload: '{"globalId":"x"}',
          status: Value(status),
          createdAt: Value(created),
          lastAttemptAt: Value(sent)));

  Future<List<String>> statuses() async => [
        for (final o in await db.select(db.syncOutbox).get()) o.status,
      ];

  test('المُرسل لا يُعاد إرساله من أي باب، ولا يظهر معلقاً', () async {
    await send('a');
    expect(await statuses(), ['synced']);

    // ما يقرؤه الإرسال، وأزرار إعادة المحاولة، وفرز العالق.
    expect(await db.getPendingSyncItems(), isEmpty);
    expect(await db.resetFailedSyncItems(), 0);
    expect(await db.retryAllDeadLetterItems(), 0);
    await StrandedOutboxTriage.run(db, mode: 'standalone');
    expect(await statuses(), ['synced']);

    // ما يراه المستخدم.
    expect(await db.watchSyncPendingCount().first, 0);
    expect(await db.watchSyncPendingCountForTable('sales').first, 0);
    expect(await db.watchSyncDeadLetterCount().first, 0);
    expect(await SyncRepositoryImpl(db).watchPendingItems().first, isEmpty);
  });

  test('رفض الرئيسي لا يُسجَّل مُرسلاً، وما لا يُراجع لا يُحفظ', () async {
    await expectLater(
        SentLedger.send<int>(db, 'sales', 'insert', {'globalId': 'r'}, 'k',
            () async => throw Exception('Server error (422): {}')),
        throwsException);
    // حمولة المستخدم تحمل كلمة مروره.
    await SentLedger.send<int>(
        db, 'users', 'insert', {'password': 'p'}, 'k', () async => 1);
    expect(await statuses(), isEmpty);
  });

  test('التقليم بوقت الإرسال، ولا يمس ما لم يُرسل', () async {
    final now = DateTime.now();
    final old = now.subtract(SentLedger.kept + const Duration(days: 1));
    await row('synced', created: old, sent: old);
    final late = await row('synced', created: old, sent: now);
    final waiting = await row('pending', created: old);
    final refused = await row('dead_letter', created: old, sent: old);
    expect(await SentLedger.prune(db), 1);
    expect([for (final o in await db.select(db.syncOutbox).get()) o.id],
        [late, waiting, refused]);
  });

  test('العدد له سقف، والأقدم إرسالاً يخرج أولاً', () async {
    final now = DateTime.now();
    await db.batch((b) => b.insertAll(db.syncOutbox, [
          for (var i = 0; i < SentLedger.maxRows + 30; i++)
            SyncOutboxCompanion.insert(
                targetTable: 'sales',
                recordId: '$i',
                operation: 'insert',
                payload: '{"items":"${'x' * 3000}"}',
                status: const Value('synced'),
                createdAt: Value(now),
                lastAttemptAt: Value(now.subtract(Duration(minutes: i)))),
        ]));
    await row('pending', created: now);
    expect(await SentLedger.prune(db), 30);
    final kept = await db.select(db.syncOutbox).get();
    expect(kept, hasLength(SentLedger.maxRows + 1));
    expect(kept.any((o) => o.recordId == '${SentLedger.maxRows}'), isFalse);

    final clock = Stopwatch()..start();
    expect(await db.watchSyncPendingCount().first, 1);
    // ignore: avoid_print
    print('pending count over ${kept.length} rows: '
        '${clock.elapsedMilliseconds} ms');
  });

  test('جهاز لا يُغلق يقلّم كل يوم، ولا يقلّم وهو ينتظر المراجعة', () async {
    final old =
        DateTime.now().subtract(SentLedger.kept + const Duration(days: 1));
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    final follow = HostEpochFollow.instance;

    await row('synced', created: old, sent: old);
    await db.setSetting('host_data_epoch_known', 'one');
    await db.setSetting('host_data_epoch_pending', 'two');
    follow.attach(db);
    await follow.beforeSync();
    expect(await statuses(), ['synced'], reason: 'قد يُعاد منه');

    await db.setSetting('host_data_epoch_pending', '');
    final other = AppDatabase.forTesting();
    follow.attach(other); // كإعادة تشغيل
    follow.attach(db);
    await follow.beforeSync();
    expect(await statuses(), isEmpty);
    follow.attach(other);
    await other.close();
  });
}
