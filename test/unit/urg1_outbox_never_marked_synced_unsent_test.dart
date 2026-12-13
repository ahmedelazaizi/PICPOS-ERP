// URG-1 (م-ح-34): لا مسار يعلّم صفّ outbox معلّقاً/فاشلاً/دائم الفشل «مُزامَناً»
// دون إرساله فعلاً. قاعدة SQLite في الذاكرة.
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  Future<int> add(String id) => db.addToSyncOutbox(
        tableName: 'sales',
        recordId: id,
        operation: 'insert',
        payload: {'globalId': 'g-$id'},
        idempotencyKey: 'k-$id',
      );

  Future<Map<int, String>> statuses() async {
    final rows = await db.getAllSyncItems();
    return {for (final r in rows) r.id: r.status};
  }

  Future<int> countOf(String table) async {
    final r = await db.customSelect('SELECT COUNT(*) AS c FROM $table').getSingle();
    return r.read<int>('c');
  }

  test('markAllAsSyncedReconciled لا يعلّم معلّقاً/فاشلاً/دائم الفشل مُزامَناً',
      () async {
    final pending = await add('1');
    final failed = await add('2');
    await db.markAsSyncFailed(failed, 'timeout');
    final dead = await add('3');
    await (db.update(db.syncOutbox)..where((t) => t.id.equals(dead)))
        .write(const SyncOutboxCompanion(status: Value('dead_letter')));
    final before = await statuses();
    final activityBefore = await countOf('activity_logs');
    final fieldAuditBefore = await countOf('field_audit_logs');

    await expectLater(db.markAllAsSyncedReconciled(), throwsStateError);

    final after = await statuses();
    expect(after, before, reason: 'لا صفّ يتغيّر');
    expect(after.values.where((s) => s == 'synced'), isEmpty);
    expect(after[pending], 'pending');
    expect(after[dead], 'dead_letter');
    // سجلّ التدقيق لا يتأثر
    expect(await countOf('activity_logs'), activityBefore);
    expect(await countOf('field_audit_logs'), fieldAuditBefore);
    final rows = await db.getAllSyncItems();
    expect(rows.where((r) => r.lastError == 'reconciled_by_operator'), isEmpty);
  });

  test('المسار السليم الوحيد: markAsSyncSuccess بعد إرسال فعلي يعمل كما كان',
      () async {
    final id = await add('9');
    await db.markAsSyncSuccess(id, remoteId: 'srv-9');
    expect((await statuses())[id], 'synced');
  });

  test('بنيوي: لا مستدعٍ للدالة المتقاعدة في lib ولا كتابة «synced» إلا بعد الإرسال',
      () {
    final callers = <String>[];
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      if (e.path.replaceAll('\\', '/').endsWith('daos/sync_dao.dart')) continue;
      if (e.readAsStringSync().contains('markAllAsSyncedReconciled')) {
        callers.add(e.path);
      }
    }
    expect(callers, isEmpty);
    final dao = File('lib/data/database/daos/sync_dao.dart').readAsStringSync();
    expect("Value('synced')".allMatches(dao).length, 1,
        reason: 'markAsSyncSuccess وحدها تكتب synced');
  });
}
