// URG-1 (م-ح-34): زر «مطابقة الكل» غير موجود في حوار إدارة المزامنة،
// وبقيت وظائف «إعادة المحاولة» و«مزامنة الآن» سليمة.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/sync_repository.dart';
import 'package:picpos_erp/presentation/widgets/sync_management_dialog.dart';
import 'package:picpos_erp/services/sync/sync_worker.dart';

class _IdleWorker extends SyncWorker {
  int processed = 0;
  @override
  SyncState build() => SyncState(pendingCount: 1);
  @override
  Future<void> processOutbox() async => processed++;
}

class _FakeRepo extends Fake implements ISyncRepository {
  final retried = <int>[];
  final item = SyncOutboxItem(
    id: 7,
    targetTable: 'sales',
    recordId: '1',
    operation: 'insert',
    payload: '{}',
    status: 'dead_letter',
    attempts: 5,
    createdAt: DateTime(2026, 1, 1),
  );
  @override
  Stream<List<SyncOutboxItem>> watchPendingItems() => Stream.value([item]);
  @override
  Future<void> retryItem(int id) async => retried.add(id);
}

void main() {
  late AppDatabase db;
  late _FakeRepo repo;
  late _IdleWorker worker;

  setUp(() {
    db = AppDatabase.forTesting();
    repo = _FakeRepo();
    worker = _IdleWorker();
  });
  tearDown(() => db.close());

  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        syncRepositoryProvider.overrideWithValue(repo),
        syncWorkerProvider.overrideWith(() => worker),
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
  }

  testWidgets('لا زر «مطابقة الكل» ولا نص تأكيدها', (t) async {
    await open(t);
    expect(find.byType(SyncManagementDialog), findsOneWidget);
    expect(find.text('مطابقة الكل'), findsNothing);
    expect(find.textContaining('مطابقة'), findsNothing);
    expect(find.byIcon(Icons.check_circle), findsNothing);
    // الوظائف السليمة باقية
    expect(find.text('مزامنة الآن'), findsOneWidget);
    expect(find.text('إغلاق'), findsOneWidget);
    expect(find.text('إعادة محاولة الكل'), findsOneWidget);
  });

  testWidgets('«إعادة المحاولة» لصفّ واحد و«مزامنة الآن» تعملان', (t) async {
    await open(t);
    await t.tap(find.byTooltip('إعادة محاولة'));
    await t.pump();
    expect(repo.retried, [7]);
    await t.tap(find.text('مزامنة الآن'));
    await t.pump();
    expect(worker.processed, 1);
  });
}
