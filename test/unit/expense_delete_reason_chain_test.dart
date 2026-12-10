// S-EXP, client side: the host refuses an expense cancel/reversal without a
// reason, so the whole client chain must carry one:
//   dialog (reason required) -> ClientWriteInterceptor.deleteExpense(reason)
//   -> ServerProxy.deleteExpense -> DELETE body {"reason": ...}
//   and the offline outbox payload + its replay.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_expense_delete_reason_dialog.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart';
import 'package:picpos_erp/services/server_proxy.dart';

class _Seen {
  _Seen(this.method, this.path, this.body);
  final String method;
  final String path;
  final String body;
}

/// OfflineSyncWorker.initialize fires a delayed (1 s) startup drain; let it
/// run before the test closes its database.
Future<void> _settleWorkerKick() =>
    Future<void>.delayed(const Duration(milliseconds: 1300));

void main() {
  setUpAll(() => HttpOverrides.global = null);

  group('dialog', () {
    Future<void> open(WidgetTester t, void Function(String?) onResult) async {
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async => onResult(
                await showExpenseDeleteReasonDialog(c, amountText: '12.000')),
            child: const Text('open'),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
    }

    ElevatedButton confirm(WidgetTester t) => t.widget<ElevatedButton>(
        find.byKey(const Key('expense_delete_confirm')));

    testWidgets('delete is disabled until a non-blank reason is typed',
        (t) async {
      String? result = 'unset';
      await open(t, (r) => result = r);
      expect(confirm(t).onPressed, isNull);
      await t.enterText(find.byKey(const Key('expense_delete_reason')), '   ');
      await t.pump();
      expect(confirm(t).onPressed, isNull, reason: 'whitespace is not a reason');
      await t.tap(find.byKey(const Key('expense_delete_confirm')),
          warnIfMissed: false);
      await t.pumpAndSettle();
      expect(result, 'unset', reason: 'no result: the dialog is still open');
      await t.enterText(
          find.byKey(const Key('expense_delete_reason')), '  مبلغ خاطئ ');
      await t.pump();
      expect(confirm(t).onPressed, isNotNull);
      await t.tap(find.byKey(const Key('expense_delete_confirm')));
      await t.pumpAndSettle();
      expect(result, 'مبلغ خاطئ');
    });

    testWidgets('cancel returns null (nothing is sent)', (t) async {
      String? result = 'unset';
      await open(t, (r) => result = r);
      await t.tap(find.byKey(const Key('expense_delete_cancel')));
      await t.pumpAndSettle();
      expect(result, isNull);
    });
  });

  group('chain over real HTTP', () {
    late AppDatabase db;
    late HttpServer server;
    late List<_Seen> seen;

    Future<HttpServer> serve() async {
      final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      unawaited(s.forEach((req) async {
        final body = await utf8.decoder.bind(req).join();
        seen.add(_Seen(req.method, req.uri.path, body));
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write('{"success":true,"status":"ok"}');
        await req.response.close();
      }));
      return s;
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      ClientWriteInterceptor.setup();
      ClientWriteInterceptor.initialize(db);
      NetworkService.instance.debugSetModeForTests(NetworkMode.client);
      seen = [];
      server = await serve();
      NetworkService.instance
          .setServerAddress('http://127.0.0.1:${server.port}');
      ServerProxy.instance.setApiToken('tok');
    });

    tearDown(() async {
      await server.close(force: true);
      NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
      SyncInterceptor.instance = null;
      await db.close();
    });

    test('deleteExpense sends the reason as the DELETE body', () async {
      await ClientWriteInterceptor.deleteExpense(5, reason: 'مصروف مكرر');
      final del = seen.where((s) => s.method == 'DELETE').single;
      expect(del.path, '/api/expenses/5');
      expect(jsonDecode(del.body), {'reason': 'مصروف مكرر'});
    });

    test('offline: the queued payload carries the reason and the replay '
        'sends it', () async {
      await server.close(force: true);
      final queued =
          await ClientWriteInterceptor.deleteExpense(6, reason: 'خطأ إدخال');
      expect(queued, isTrue);
      final rows = await db.select(db.syncOutbox).get();
      expect(rows, hasLength(1));
      expect(jsonDecode(rows.single.payload),
          containsPair('reason', 'خطأ إدخال'));

      seen.clear();
      server = await serve();
      NetworkService.instance
          .setServerAddress('http://127.0.0.1:${server.port}');
      OfflineSyncWorker.instance.initialize(db);
      await OfflineSyncWorker.instance.drainOutbox(force: true);
      final del = seen.where((s) => s.method == 'DELETE').single;
      expect(del.path, '/api/expenses/6');
      expect(jsonDecode(del.body), {'reason': 'خطأ إدخال'});
      await _settleWorkerKick();
    });

    test('a row queued BEFORE the fix (no reason) is dead-lettered clearly, '
        'never sent', () async {
      await db.into(db.syncOutbox).insert(SyncOutboxCompanion.insert(
            targetTable: 'expenses',
            recordId: '9',
            operation: 'delete',
            payload: jsonEncode({'id': 9}),
          ));
      OfflineSyncWorker.instance.initialize(db);
      await OfflineSyncWorker.instance.drainOutbox(force: true);
      expect(seen.where((s) => s.method == 'DELETE'), isEmpty);
      final row = (await db.select(db.syncOutbox).get()).single;
      expect(row.status, isNot('pending'));
      expect('${row.lastError}', contains('missing reason'));
      await _settleWorkerKick();
    });
  });
}
