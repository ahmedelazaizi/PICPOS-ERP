// BLK-1: what the operator sees. The shift-close question lists the cash that has
// not reached the main and offers a way out (م-5), a refused row shows its reason
// (م-4), and a failed backup is said on screen (م-6).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/backup_diagnostics.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/presentation/shift_close_picpos/widgets/picpos_cash_not_delivered_notice.dart';
import 'package:picpos_erp/presentation/widgets/backup_alert_banner.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/network_service.dart';

void main() {
  group('closing the shift', () {
    late AppDatabase db;
    late int shiftId;
    late int sale;

    setUp(() async {
      db = AppDatabase.forTesting();
      final user = (await db.select(db.users).get()).first.id;
      shiftId = await db.openShift(user, 100, globalId: 'shift');
      sale = await db.addToSyncOutbox(
          tableName: 'sales',
          recordId: 'sale',
          operation: 'insert',
          payload: {
            'globalId': 'sale',
            'invoiceNumber': 'INV-7',
            'paid': 6.960,
            'cashAmount': 10.0,
            'paymentMethod': 'cash',
            'userId': user,
          });
      NetworkService.instance.debugSetModeForTests(NetworkMode.client);
      ClientWriteInterceptor.setup();
      ClientWriteInterceptor.initialize(db);
    });
    tearDown(() async {
      NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
      SyncInterceptor.instance = null;
      await db.close();
    });

    Future<List<bool>> ask(WidgetTester tester) async {
      final stopped = <bool>[];
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async =>
                stopped.add(await stopForUnsentVouchers(c, shiftId)),
            child: const Text('close'),
          ),
        ),
      ));
      await tester.tap(find.text('close'));
      await _settle(tester);
      return stopped;
    }

    testWidgets('a sale on its way: listed, and the user chooses',
        (tester) async {
      final stopped = await ask(tester);
      expect(find.textContaining('بيع نقدي 6.960 — INV-7'), findsOneWidget);
      expect(find.text('إرسال الآن'), findsOneWidget);
      await tester.tap(find.text('إقفال بعد وصولها'));
      await _settle(tester);
      expect(stopped, [false]);
    });

    testWidgets('cancelling leaves the shift alone', (tester) async {
      final stopped = await ask(tester);
      await tester.tap(find.text('إلغاء'));
      await _settle(tester);
      expect(stopped, [true]);
    });

    testWidgets('a refused sale: listed with the reason, no way to close over '
        'it, the sync screen one tap away', (tester) async {
      await tester.runAsync(() => db.markAsSyncDeadLetter(
          sale,
          'Server error (422): {"error":"x","message":"الكمية المتوفرة حالياً 0"}'));
      final stopped = await ask(tester);
      expect(
          find.textContaining('بيع نقدي 6.960 — INV-7: رفضه الجهاز الرئيسي. '
              'الكمية المتوفرة حالياً 0'),
          findsOneWidget);
      expect(find.text('إقفال بعد وصولها'), findsNothing);
      expect(find.text('شاشة المزامنة'), findsOneWidget);
      await tester.tap(find.text('حسناً'));
      await _settle(tester);
      expect(stopped, [true]);
    });
  });

  test('the reason of a refused transfer is a sentence, not JSON', () {
    expect(
        outboxReasonText('DEAD_LETTER: Server error (409): '
            '{"error":"insufficient_stock"}'),
        'رصيد الصنف على الجهاز الرئيسي لا يكفي.');
    expect(
        outboxReasonText('Exception: Server error after 3 attempts (500): '
            '{"error":"x","message":"خاص بمستودع آخر"}'),
        'خاص بمستودع آخر');
    expect(outboxReasonText('SocketException: x'), 'SocketException: x');
  });

  testWidgets('a failed backup shows until it is hidden or succeeds',
      (tester) async {
    BackupDiagnostics.alert.value = null;
    await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: Scaffold(body: BackupAlertBanner()))));
    expect(find.byType(TextButton), findsNothing);
    BackupDiagnostics.raiseAlert(
        const BackupAlert(BackupAlertKind.secondCopy, r'E:\backup'));
    await tester.pump();
    expect(find.textContaining(r'E:\backup'), findsOneWidget);
    BackupDiagnostics.clearAlert(BackupAlertKind.secondCopy);
    await tester.pump();
    expect(find.byType(TextButton), findsNothing);
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}
