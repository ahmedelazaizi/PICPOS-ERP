import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/stranded_outbox_triage.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  Future<int> add(String table, String op, Map<String, dynamic> payload,
      {String recordId = '1'}) {
    return db.addToSyncOutbox(
      tableName: table,
      recordId: recordId,
      operation: op,
      payload: payload,
      idempotencyKey: 'k-$table-$recordId',
    );
  }

  Future<SyncOutboxItem> row(int id) =>
      (db.select(db.syncOutbox)..where((t) => t.id.equals(id))).getSingle();

  test('stranded rows leave pending: unprovable -> dead_letter (kept, with '
      'reason); financial rows are never deleted', () async {
    final money = await add('journal_entries', 'insert', {'globalId': 'je-1'});
    final sale = await add('sales', 'insert', {'invoiceNumber': 'POS-9'},
        recordId: 'POS-9');
    final result = await StrandedOutboxTriage.run(db, mode: 'server');

    expect(result.deadLettered, 2);
    expect(result.financialDeadLettered, 2);
    expect(StrandedOutboxTriage.deadLetteredByTriage.value, 2);
    for (final id in [money, sale]) {
      final r = await row(id);
      expect(r.status, 'dead_letter');
      expect(r.lastError, contains('STRANDED'));
    }
    expect((await db.select(db.syncOutbox).get()).length, 2,
        reason: 'nothing deleted');
    expect(await db.getPendingSyncItems(), isEmpty);
  });

  test('a row whose insert is provably already in the local DB is marked '
      'synced instead of dead-lettered', () async {
    await db.customStatement(
        "INSERT INTO units (name, symbol, global_id) VALUES ('kg', 'kg', 'unit-gid-1')");
    final applied = await add('units', 'insert', {'globalId': 'unit-gid-1'});
    final unapplied = await add('units', 'insert', {'globalId': 'unit-gid-2'},
        recordId: '2');
    final result = await StrandedOutboxTriage.run(db, mode: 'standalone');

    expect(result.alreadyApplied, 1);
    expect(result.deadLettered, 1);
    expect((await row(applied)).status, 'synced');
    expect((await row(unapplied)).status, 'dead_letter');
  });

  test('a clean outbox is a no-op and clears the banner count', () async {
    final result = await StrandedOutboxTriage.run(db, mode: 'server');
    expect(result.total, 0);
    expect(StrandedOutboxTriage.deadLetteredByTriage.value, 0);
  });

  test('malformed payload does not break triage', () async {
    final id = await db.into(db.syncOutbox).insert(SyncOutboxCompanion.insert(
          targetTable: 'weird table!',
          recordId: 'x',
          operation: 'insert',
          payload: '{not json',
        ));
    final result = await StrandedOutboxTriage.run(db, mode: 'server');
    expect(result.deadLettered, 1);
    expect((await row(id)).status, 'dead_letter');
    expect(jsonEncode(result.total), '1');
  });
}
