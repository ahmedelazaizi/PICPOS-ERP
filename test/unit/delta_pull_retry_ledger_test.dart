import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/delta_pull_retry_ledger.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  late AppDatabase db;
  late DateTime now;
  late DeltaPullRetryLedger ledger;

  setUp(() {
    DiagnosticLogger.enableTestMode();
    db = AppDatabase.forTesting();
    now = DateTime(2026, 11, 12, 10);
    ledger = DeltaPullRetryLedger(now: () => now);
  });
  tearDown(() => db.close());

  Future<bool> failingCycle({int id = 7, String table = 'units'}) {
    ledger.begin(table);
    ledger.recordFailure(table, {'id': id, 'global_id': 'g$id', 'name': 'n'},
        Exception('UNIQUE constraint failed: $table.barcode'));
    return ledger.commit(db, table);
  }

  test('a failing row holds the watermark and is kept in the retry list',
      () async {
    expect(await failingCycle(), isFalse, reason: 'watermark must be held');
    final stored = await ledger.load(db);
    expect(stored.keys, ['units#7']);
    expect(stored['units#7']!['n'], 1);
    expect(stored['units#7']!['err'], contains('UNIQUE constraint failed'));
    expect(stored['units#7']!['gid'], 'g7');
  });

  test('retried on later pulls; success clears the entry and advances',
      () async {
    await failingCycle();
    now = now.add(const Duration(minutes: 1));
    expect(await failingCycle(), isFalse);
    expect((await ledger.load(db))['units#7']!['n'], 2);

    ledger.begin('units'); // the row applied this time
    expect(await ledger.commit(db, 'units'), isTrue);
    expect(await ledger.load(db), isEmpty);
  });

  test('attempts closer than 30 s count once (WS-triggered pull bursts)',
      () async {
    for (var i = 0; i < 10; i++) {
      now = now.add(const Duration(seconds: 2));
      expect(await failingCycle(), isFalse);
    }
    expect((await ledger.load(db))['units#7']!['n'], 1);
  });

  test('after 5 spaced attempts the row is dead-lettered: logged, stored in '
      'sync_conflict_log, and only then the watermark may advance', () async {
    for (var i = 1; i <= 4; i++) {
      expect(await failingCycle(), isFalse, reason: 'attempt $i holds');
      now = now.add(const Duration(minutes: 1));
    }
    expect(await failingCycle(), isTrue, reason: '5th attempt dead-letters');

    expect(await ledger.load(db), isEmpty);
    final log = DiagnosticLogger.testLog.join('\n');
    expect(log, contains('[SYNC-DEAD-LETTER] table=units id=7 reason='));
    expect(log, contains('UNIQUE constraint failed'));
    final rows = await db.select(db.syncConflictLog).get();
    expect(rows, hasLength(1));
    expect(rows.single.resolution, 'dead_letter');
    expect(rows.single.conflictTable, 'units');
    expect(rows.single.recordId, '7');
    expect(jsonDecode(rows.single.serverPayload!), containsPair('id', 7));
  });

  test('one dead-lettered row does not release a different failing row',
      () async {
    ledger.begin('units');
    ledger.recordFailure('units', {'id': 1}, 'a');
    ledger.recordFailure('units', {'id': 2}, 'b');
    expect(await ledger.commit(db, 'units'), isFalse);
    expect((await ledger.load(db)).keys, containsAll(['units#1', 'units#2']));
  });

  test('retry list is capped at 500 entries', () async {
    ledger.begin('units');
    for (var i = 0; i < 650; i++) {
      ledger.recordFailure('units', {'id': i}, 'x');
    }
    await ledger.commit(db, 'units');
    expect((await ledger.load(db)).length, DeltaPullRetryLedger.maxEntries);
  });

  test('other tables are untouched by a table commit', () async {
    await failingCycle(table: 'units', id: 1);
    await failingCycle(table: 'regions', id: 2);
    ledger.begin('units');
    await ledger.commit(db, 'units');
    expect((await ledger.load(db)).keys, ['regions#2']);
  });

  test('a corrupt stored list does not block syncing', () async {
    await db.setSetting(DeltaPullRetryLedger.settingsKey, '{broken');
    expect(await failingCycle(), isFalse);
    expect((await ledger.load(db)).keys, ['units#7']);
  });

  group('through DeltaPullService.pullTable with a fake server', () {
    test('a permanently bad row holds the watermark, then is dead-lettered '
        'and the watermark moves past it; good rows are applied', () async {
      HttpOverrides.global = null;
      final server = await HttpServer.bind('127.0.0.1', 0);
      server.listen((req) async {
        final rows = [
          {'id': 9001, 'name': 'good-unit', 'symbol': 'g', 'last_modified_at': 100},
          // NOT NULL violation => cannot be applied, ever
          {'id': 9002, 'name': null, 'symbol': null, 'last_modified_at': 100},
        ];
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode(
            {'rows': rows, 'count': 2, 'serverTime': 5000, 'hasMore': false}));
        await req.response.close();
      });
      final ns = NetworkService.instance;
      ns.debugSetModeForTests(NetworkMode.client);
      ns.setServerAddress('127.0.0.1', port: server.port);
      final svc = DeltaPullService.instance;
      svc.initialize(db);
      final l = svc.retryLedgerForTest;
      var t = DateTime(2026, 11, 12, 10);
      l.clock = () => t;

      Future<String?> wm() => db.getSettingValue('_watermark__units');
      for (var i = 1; i <= 4; i++) {
        final n = await svc.pullTable('units');
        expect(n, 2, reason: 'both rows fetched on attempt $i');
        expect((await l.load(db)).keys, ['units#9002'], reason: 'bad row in retry list');
        expect(await wm() ?? '', isEmpty, reason: 'held on attempt $i');
        t = t.add(const Duration(minutes: 1));
      }
      await svc.pullTable('units');
      expect(await wm(), '5000', reason: 'advanced after dead-letter');
      final good = await db.customSelect(
          "SELECT id FROM units WHERE id = 9001").get();
      expect(good, hasLength(1), reason: 'good row applied in the same pull');
      expect(DiagnosticLogger.testLog.join('\n'),
          contains('[SYNC-DEAD-LETTER] table=units id=9002'));
      expect((await db.select(db.syncConflictLog).get()).single.recordId, '9002');
      await server.close(force: true);
    }, timeout: const Timeout(Duration(seconds: 60)));
  });
}
