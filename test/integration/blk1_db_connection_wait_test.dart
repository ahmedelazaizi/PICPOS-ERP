// BLK-1 (م-2, NET-11): a main whose database is PostgreSQL waits for it. It never
// opens for work on a local file, and nothing local is written over its rows.
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/presentation/startup_guard/pg_waiting_app.dart';
import 'package:picpos_erp/services/offline_fallback_sync_service.dart';

void main() {
  const config = PostgresConfig(
      host: 'h', port: 5432, database: 'd', username: 'u', password: '');

  setUp(DiagnosticLogger.enableTestMode);

  test('main() has no way left onto the local file', () {
    final source = File('lib/main.dart').readAsStringSync();
    expect(source, isNot(contains('setOfflineFallback(true)')));
    expect(source, contains('waitForPostgres('));
  });

  test('a database that answers at once: no screen', () async {
    final shown = <Widget>[];
    final got = await waitForPostgres(
        onClose: () {},
        load: () async => config,
        probe: (_) async => null,
        show: shown.add);
    expect(got, same(config));
    expect(shown, isEmpty);
  });

  testWidgets('a late one: the screen says so, and the wait ends when it '
      'answers', (tester) async {
    var answers = false;
    var closed = 0;
    PostgresConfig? got;
    final waiting = waitForPostgres(
        onClose: () => closed++,
        load: () async => config,
        probe: (_) async => answers ? null : 'Connection refused',
        show: runApp)
      ..then((c) => got = c);
    await tester.pump();
    await tester.pump();
    expect(find.text('بانتظار قاعدة البيانات'), findsOneWidget);
    expect(find.text('Connection refused'), findsOneWidget);
    expect(find.text('المحاولات: 1'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('المحاولات: 2'), findsOneWidget);
    expect(got, isNull);

    await tester.tap(find.text('إغلاق البرنامج'));
    expect(closed, 1);

    answers = true;
    await tester.tap(find.text('إعادة المحاولة الآن'));
    await tester.pump();
    await tester.pump();
    expect(await waiting, same(config));
    await tester.pump(const Duration(seconds: 5));
  });

  group('rows written on the local file during an old outage', () {
    late AppDatabase local;
    late AppDatabase main;
    final start = DateTime(2026, 12, 26, 8);

    setUp(() {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      local = AppDatabase.forTesting();
      main = AppDatabase.forTesting();
    });
    tearDown(() async {
      await local.close();
      await main.close();
    });

    Future<void> invoice(AppDatabase db, int id, String gid, double total) async {
      final warehouse = (await db.select(db.warehouses).get()).first.id;
      final user = (await db.select(db.users).get()).first.id;
      await db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
          id: Value(id),
          invoiceNumber: 'N-$gid',
          warehouseId: warehouse,
          userId: user,
          invoiceDate: start,
          total: Value(total),
          createdAt: Value(start.add(const Duration(minutes: 5))),
          globalId: Value(gid)));
    }

    Future<List<double>> totals() async => [
          for (final i in await main.select(main.salesInvoices).get()) i.total,
        ];

    test('an id the database gave to another invoice: refused, nothing changes',
        () async {
      await invoice(main, 1, 'original', 32.160);
      await invoice(local, 1, 'during-outage', 10);
      await invoice(local, 2, 'during-outage-2', 10);
      await expectLater(
          OfflineFallbackSyncService.instance
              .syncTableForTest(local, main, 'sales_invoices', start),
          throwsA(isA<OfflineIdClash>()));
      expect(await totals(), [32.160]);
    });

    test('the same invoice and a new one still go up', () async {
      await invoice(main, 1, 'same', 10);
      await invoice(local, 1, 'same', 12);
      await invoice(local, 2, 'new', 20);
      expect(
          await OfflineFallbackSyncService.instance
              .syncTableForTest(local, main, 'sales_invoices', start),
          2);
      expect(await totals(), [12, 20]);
    });
  });
}
