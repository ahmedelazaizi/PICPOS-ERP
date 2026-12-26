// CASH-1: بيعةٌ قديمةٌ مصطفّةٌ بنقصٍ بلا عميل: يرفضها الخادم (422) فتبقى في
// الطابور «فشل نهائي» وتُظهر شاشةُ المزامنة السببَ بالعربية، لا نصَّ HTTP الخام.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/sale_credit_party_guard.dart';
import 'package:picpos_erp/domain/repositories/sync_repository.dart';
import 'package:picpos_erp/presentation/widgets/sync_management_dialog.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:picpos_erp/services/sync/sync_worker.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _ownerText =
    'البيع النقدي يتطلب دفع كامل المبلغ؛ اختر عميلاً للبيع الآجل';

/// جسمُ رفض الخادم كما يبنيه `creditPartyDenial`.
final _refusal = jsonEncode({
  'error': kCustomerRequiredForCreditCode,
  'code': kCustomerRequiredForCreditCode,
  'message': _ownerText,
});

class _IdleWorker extends SyncWorker {
  @override
  SyncState build() => SyncState(pendingCount: 1);
}

class _Repo extends Fake implements ISyncRepository {
  _Repo(this.lastError);
  final String lastError;
  @override
  Stream<List<SyncOutboxItem>> watchPendingItems() => Stream.value([
        SyncOutboxItem(
          id: 7,
          targetTable: 'sales',
          recordId: 'gid-old',
          operation: 'insert',
          payload: '{}',
          status: 'dead_letter',
          attempts: 0,
          lastError: lastError,
          createdAt: DateTime(2026, 1, 1),
        ),
      ]);
}

void main() {
  test('إعادة إرسال بيعة قديمة ناقصة: تبقى في الطابور بسببها ولا تُرمى', () async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting();
    ClientWriteInterceptor.setup();
    ClientWriteInterceptor.initialize(db);
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(server.forEach((req) async {
      await utf8.decoder.bind(req).drain<void>();
      final sale = req.uri.path == '/api/sales';
      req.response
        ..statusCode = sale ? 422 : 200
        ..headers.contentType = ContentType.json
        ..write(sale ? _refusal : '{"success":true,"status":"ok","apiToken":"tok"}');
      await req.response.close();
    }));
    addTearDown(() async {
      NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
      await server.close(force: true);
      await db.close();
    });
    NetworkService.instance.setServerAddress('http://127.0.0.1:${server.port}');
    ServerProxy.instance.setApiToken('tok');

    await db.addToSyncOutbox(
      tableName: 'sales',
      recordId: 'gid-old',
      operation: 'insert',
      payload: {
        'globalId': 'gid-old',
        'invoiceNumber': 'OLD-1',
        'total': 12.343,
        'paid': 12.34,
        'items': <Map<String, dynamic>>[],
        'idempotency_key': 'k-old',
      },
      idempotencyKey: 'k-old',
    );
    OfflineSyncWorker.instance.initialize(db);
    await OfflineSyncWorker.instance.drainOutbox(force: true);
    final row = (await db.select(db.syncOutbox).get()).single;
    expect(row.status, 'dead_letter');
    expect(row.lastError, contains(_ownerText));
    await Future<void>.delayed(const Duration(milliseconds: 1300));
  });

  testWidgets('شاشة المزامنة تعرض السبب العربي وحدَه', (t) async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    await t.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        syncRepositoryProvider.overrideWithValue(
            _Repo('DEAD_LETTER: Server error (422): $_refusal')),
        syncWorkerProvider.overrideWith(_IdleWorker.new),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => SyncManagementDialog.show(c),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.textContaining(_ownerText), findsOneWidget);
    expect(find.textContaining('Server error'), findsNothing);
    expect(find.textContaining(kCustomerRequiredForCreditCode), findsNothing);
  });
}
