// FYA-D / d7: the start-up gate says a year the program opened by itself waits
// for an activation code (a notice, never a block), and its button opens the
// activation dialog in the `activateExisting` mode.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/edition/license_claims.dart' show kEditionFull;
import 'package:picpos_erp/core/fiscal_activation/fy_pending.dart';
import 'package:picpos_erp/data/database/fiscal_year_pending.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/widgets/fiscal_year_gate_dialog.dart';
import 'package:picpos_erp/services/fiscal_activation/fiscal_year_activation_service.dart';

import 'fy_activation_widget_kit.dart';

void main() {
  late AppDatabase db;
  late FakeActivationService service;
  late int pendingId;
  late DateTime pendingStart;

  setUp(() async {
    EffectiveEdition.debugOverride = kEditionFull;
    db = AppDatabase.forTesting();
    pendingStart = DateTime(2150, 1, 1);
    pendingId = await db.ensureAutoFiscalYear(
      name: 'السنة المالية 2150',
      startDate: pendingStart,
      endDate: DateTime(2150, 12, 31, 23, 59, 59),
    );
    service = FakeActivationService(
        FyPreflightResult.ok(fakePayload(pendingStart)));
  });

  tearDown(() async {
    EffectiveEdition.debugOverride = null;
    await db.close();
  });

  Future<void> raise(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(activationApp(
      service: service,
      repo: FakeAccountingRepo(),
      extraOverrides: [databaseProvider.overrideWithValue(db)],
      home: Consumer(
        builder: (context, ref, _) => Scaffold(
          body: ElevatedButton(
            key: const Key('open'),
            onPressed: () => FiscalYearGateDialog.check(context, ref),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('open')));
    for (var i = 0; i < 80; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
      if (find.byKey(const Key('fy_pending_notice')).evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();
  }

  testWidgets('inside the grace period: days left, nothing is refused',
      (tester) async {
    await raise(tester);
    expect(find.byKey(const Key('fy_pending_notice')), findsOneWidget);
    final text = tester.widget<Text>(find.byKey(const Key('fy_pending_notice_text'))).data!;
    expect(text, contains('السنة المالية «السنة المالية 2150»'));
    expect(text, contains('متبقٍ'));
    expect(text, contains('لا تتأثر'));
    expect(text, isNot(contains(kFyPendingBlockedMessage)));
    // It is a notice: it can be dismissed.
    await tester.tap(find.byKey(const Key('fy_pending_notice_later')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fy_pending_notice')), findsNothing);
  });

  testWidgets('after the grace period: the refusal message', (tester) async {
    final y = await (db.select(db.fiscalYears)..where((f) => f.id.equals(pendingId))).getSingle();
    await tester.runAsync(() => db.setSetting(
        fyPendingKey(globalId: y.globalId, yearId: y.id),
        DateTime.now().toUtc().subtract(const Duration(days: 40)).toIso8601String()));
    await raise(tester);
    expect(tester.widget<Text>(find.byKey(const Key('fy_pending_notice_text'))).data,
        kFyPendingBlockedMessage);
  });

  testWidgets('the button opens the activation dialog in the existing-year '
      'mode and activates through the service', (tester) async {
    await raise(tester);
    await tester.tap(find.byKey(const Key('fy_pending_notice_activate')));
    await tester.pumpAndSettle();
    expect(find.textContaining('أُنشئت تلقائياً وتنتظر رمز تفعيل'), findsWidgets);

    await tester.enterText(find.byKey(const Key('fy_activation_code_field')), kTypedCode);
    await tester.tap(find.byKey(const Key('fy_activation_verify')));
    await tester.pumpAndSettle();
    expect(service.activateFlags, [true]);
    expect(find.byKey(const Key('fy_activation_create')), findsNothing);

    await tester.tap(find.byKey(const Key('fy_activation_activate_existing')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6)); // the toast leaves
    expect(service.activated, [DateTime(2150, 1, 1)]);
    expect(find.byKey(const Key('fy_pending_notice')), findsNothing,
        reason: 'both dialogs closed after the activation');
  });

  testWidgets('a refusal stays in the dialog and never closes it with true',
      (tester) async {
    service.activateError = StateError('boom');
    await raise(tester);
    await tester.tap(find.byKey(const Key('fy_pending_notice_activate')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('fy_activation_code_field')), kTypedCode);
    await tester.tap(find.byKey(const Key('fy_activation_verify')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fy_activation_activate_existing')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fy_activation_error')), findsOneWidget);
    expect(find.byKey(const Key('fy_pending_notice')), findsOneWidget);
  });
}
