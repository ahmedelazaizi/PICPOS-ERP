import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/interceptor/pre_init_write_buffer.dart';

PendingWrite _w(int i) => PendingWrite(
      tableName: 'journal_entries',
      operation: 'insert',
      recordId: 'je-$i',
      payload: {'globalId': 'g$i', 'n': i},
      idempotencyKey: 'idem-$i',
    );

void main() {
  late AppDatabase db;
  setUp(() {
    db = AppDatabase.forTesting();
    PreInitWriteBuffer.clearForTest();
  });
  tearDown(() async {
    PreInitWriteBuffer.clearForTest();
    await db.close();
  });

  test('a write made before initialize(db) is held, then replayed into the '
      'outbox when initialize(db) runs (no WRITE LOST)', () async {
    PreInitWriteBuffer.add(_w(1));
    PreInitWriteBuffer.add(_w(2));
    expect(PreInitWriteBuffer.length, 2);
    expect(await db.select(db.syncOutbox).get(), isEmpty);

    ClientWriteInterceptor.initialize(db); // production entry point
    // initialize() flushes asynchronously; wait for the outbox rows.
    List<SyncOutboxItem> rows = [];
    for (var i = 0; i < 50 && rows.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      rows = await db.select(db.syncOutbox).get();
    }
    expect(rows.map((r) => r.recordId), containsAll(['je-1', 'je-2']));
    expect(rows.every((r) => r.status == 'pending'), isTrue);
    expect(rows.map((r) => r.idempotencyKey), containsAll(['idem-1', 'idem-2']));
    expect(jsonDecode(rows.first.payload), containsPair('globalId', anyOf('g1', 'g2')));
    expect(PreInitWriteBuffer.length, 0);
  });

  test('the buffer is bounded and overflow is loud (throws), never silent', () {
    for (var i = 0; i < PreInitWriteBuffer.maxItems; i++) {
      PreInitWriteBuffer.add(_w(i));
    }
    expect(() => PreInitWriteBuffer.add(_w(-1)), throwsStateError);
  });

  test('interceptor no longer has a silent drop branch', () {
    final src =
        File('lib/services/interceptor/cwi_core_support.dart').readAsStringSync();
    expect(src.contains('WRITE LOST'), isFalse);
    expect('PreInitWriteBuffer.add('.allMatches(src).length, 2,
        reason: 'both tryOrQueue and tryOrQueueVoid');
  });

  test('startup ordering: interceptor is wired as soon as the DB object '
      'exists, and client/mirror skip the local failed-autopost retry', () {
    final main = File('lib/main.dart').readAsStringSync().replaceAll('\r\n', '\n');
    final create = main.indexOf('sharedDb = pgDb ?? AppDatabase();');
    final init = main.indexOf('ClientWriteInterceptor.initialize(sharedDb);');
    expect(create, greaterThan(0));
    expect(init, greaterThan(create));
    expect(init - create, lessThan(300),
        reason: 'initialize must directly follow the DB creation');
    final startup = File('lib/data/database/database_startup.dart').readAsStringSync();
    expect(startup.contains('if (!await _isClientMode()) await retryFailedAutoposts();'),
        isTrue);
  });

  // Keep the unused-import linter honest about Value.
  test('smoke', () => expect(const Value(1).value, 1));
}
