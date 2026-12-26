// LAN-3: what the operator sees of a voucher that waits for its invoice: its row
// in the sync screen, and the shift-close dialog that stops for it.
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/quick_sale_policy_providers.dart';
import 'package:picpos_erp/domain/models/quick_sale_policy.dart';
import 'package:picpos_erp/domain/repositories/sync_repository.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_closing_controller.dart';
import 'package:picpos_erp/presentation/shift_close_picpos/widgets/picpos_cashier_closing_dialog.dart';
import 'package:picpos_erp/presentation/widgets/sync_management_dialog.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/sync/sync_worker.dart';

const _why = 'ينتظر وصول فاتورته إلى الجهاز الرئيسي.';

class _IdleWorker extends SyncWorker {
  @override
  SyncState build() => SyncState(pendingCount: 1);
}

class _Rows extends Fake implements ISyncRepository {
  _Rows(this.rows);
  final List<SyncOutboxItem> rows;
  @override
  Stream<List<SyncOutboxItem>> watchPendingItems() => Stream.value(rows);
}

class _Admin extends AuthNotifier {
  @override
  AuthState build() => AuthState(
        isAuthenticated: true,
        userWithRole: UserWithRole(
          user: User(
              id: 1,
              username: 'closer',
              displayName: 'المُغلِق',
              passwordHash: 'h',
              passwordSalt: 's',
              isActive: true,
              isLocked: false,
              defaultScreen: 'pos',
              discountLimitIsPercent: true,
              forcePasswordChange: false,
              createdAt: DateTime(2026),
              rowVersion: 1),
          role: Role(
              id: 2,
              name: 'مدير النظام',
              isSystemRole: true,
              createdAt: DateTime(2026),
              rowVersion: 1),
        ),
      );
}

class _Closing extends PosClosingController {
  _Closing(this.shiftId);
  final int shiftId;
  int calls = 0;

  @override
  PosClosingState build() => PosClosingState(
        isLoading: false,
        resolvedShiftId: shiftId,
        aggregates: const ShiftClosingAggregates(openingBalance: 100),
      );

  @override
  Future<bool> handleClosing({
    String password = '',
    String cardCode = '',
    String? varianceReason,
    String? varianceApprovedBy,
    bool printReport = true,
  }) async {
    calls++;
    return true;
  }
}

void main() {
  late AppDatabase db;
  late int shiftId;

  setUp(() async {
    db = AppDatabase.forTesting();
    final user = (await db.select(db.users).get()).first.id;
    shiftId = await db.openShift(user, 100, globalId: 'shift');
    await db.addToSyncOutbox(
        tableName: 'sales',
        recordId: 'sale',
        operation: 'insert',
        payload: {'globalId': 'sale'});
    final row = await db.addToSyncOutbox(
        tableName: 'vouchers',
        recordId: 'voucher',
        operation: 'insert',
        payload: {
          'kind': 'receipt',
          'globalId': 'voucher',
          'amount': 1000.0,
          'partyName': 'محل النور',
          'userId': user,
          'allocations': [
            {'invoiceGlobalId': 'sale', 'amount': 1000.0}
          ],
        });
    await (db.update(db.syncOutbox)..where((o) => o.id.equals(row)))
        .write(const SyncOutboxCompanion(lastError: Value(_why)));
    NetworkService.instance.debugSetModeForTests(NetworkMode.client);
    ClientWriteInterceptor.setup();
    ClientWriteInterceptor.initialize(db);
  });
  tearDown(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    SyncInterceptor.instance = null;
    await db.close();
  });

  Future<void> show(
      WidgetTester tester, List overrides, Widget dialog) async {
    tester.view.physicalSize = const Size(1400, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        ...overrides,
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () =>
                  showDialog<void>(context: c, builder: (_) => dialog),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('the sync screen names the voucher and says what it waits for',
      (tester) async {
    final rows = (await tester.runAsync(db.getAllSyncItems))!;
    await show(
        tester,
        [
          syncRepositoryProvider.overrideWithValue(_Rows(rows)),
          syncWorkerProvider.overrideWith(_IdleWorker.new),
        ],
        const SyncManagementDialog());
    expect(find.text('سند قبض 1000.000 — محل النور'), findsOneWidget);
    expect(find.text(_why), findsOneWidget);
    expect(find.textContaining('فاتورة مبيعات #sale'), findsOneWidget);
  });

  testWidgets('the close dialog lists it and asks nothing else',
      (tester) async {
    final closing = _Closing(shiftId);
    await show(
        tester,
        [
          authProvider.overrideWith(_Admin.new),
          currentUserPermissionsProvider.overrideWith((ref) async => []),
          quickSalePolicyProvider.overrideWith((ref) async =>
              const QuickSalePolicyValues({
                'pos_blind_close': 'false',
                'pos_shift_diff_threshold': '1',
              })),
          posClosingControllerProvider.overrideWith(() => closing),
        ],
        const PicposCashierClosingDialog(logoutAfterClose: false));
    await tester.enterText(find.byType(TextField).first, '1100');
    await tester.pump();
    await tester.tap(find.text('تأكيد إغلاق الوردية'));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.textContaining('سند قبض 1000.000 — محل النور: $_why'),
        findsOneWidget);
    expect(find.widgetWithText(TextField, 'سبب الفرق'), findsNothing);
    expect(closing.calls, 0);

    await tester.tap(find.text('حسناً'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(PicposCashierClosingDialog), findsOneWidget);
  });
}
