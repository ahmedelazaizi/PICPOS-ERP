// FYA-C / d5: the start-up fiscal-year gate dialog has NO password any more.
//   - no password field and no "developer password" text on screen;
//   - the buttons are Skip / Enter the activation code / Go to fiscal years;
//   - "Enter the activation code" opens the activation dialog in
//     `createDirectly` mode and the year is created there;
//   - the source no longer reaches `developerAuthServiceProvider` (M19).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/widgets/fiscal_year_gate_dialog.dart';
import 'package:picpos_erp/services/fiscal_activation/fiscal_year_activation_service.dart';

import 'fy_activation_widget_kit.dart';

void main() {
  late AppDatabase db;
  late FakeActivationService service;
  late FakeAccountingRepo repo;
  bool? result;

  setUp(() async {
    db = AppDatabase.forTesting();
    // The state that raises the gate: no fiscal year at all.
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.delete(db.accountingPeriods).go();
    await db.delete(db.fiscalYears).go();
    repo = FakeAccountingRepo();
    service = FakeActivationService(FyPreflightResult.ok(fakePayload(DateTime(2041, 1, 1))));
    result = null;
  });

  tearDown(() async => db.close());

  Future<void> raiseGate(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(activationApp(
      service: service,
      repo: repo,
      extraOverrides: [databaseProvider.overrideWithValue(db)],
      home: Consumer(
        builder: (context, ref, _) => Scaffold(
          body: ElevatedButton(
            key: const Key('open'),
            onPressed: () async => result = await FiscalYearGateDialog.check(context, ref),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('open')));
    for (var i = 0; i < 80; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
      if (find.text('تنبيه السنة المالية').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();
    expect(find.text('تنبيه السنة المالية'), findsOneWidget, reason: 'the gate is raised');
  }

  testWidgets('no password field and no developer-password text', (tester) async {
    await raiseGate(tester);
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('كلمة مرور المطور'), findsNothing);
    expect(find.textContaining('كلمة المرور'), findsNothing);
    expect(find.text('إدخال رمز التفعيل'), findsOneWidget);
    expect(find.text('تخطي'), findsOneWidget);
    expect(find.text('الانتقال إلى السنوات المالية'), findsOneWidget);
  });

  testWidgets('Skip returns false', (tester) async {
    await raiseGate(tester);
    await tester.tap(find.text('تخطي'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('Go to fiscal years returns true (the existing navigation)', (tester) async {
    await raiseGate(tester);
    await tester.tap(find.text('الانتقال إلى السنوات المالية'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('Enter the activation code opens the dialog and the year is created there', (tester) async {
    await raiseGate(tester);
    await tester.tap(find.text('إدخال رمز التفعيل'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('fy_activation_code_field')), kTypedCode);
    await tester.tap(find.byKey(const Key('fy_activation_verify')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fy_activation_name_field')), findsOneWidget, reason: 'createDirectly mode');

    await tester.tap(find.byKey(const Key('fy_activation_create')));
    await tester.pumpAndSettle();

    expect(repo.created.single.name, 'السنة المالية 2041');
    expect(repo.periods, hasLength(1));
    expect(result, isFalse, reason: 'the year exists now: nothing to navigate to');
    expect(find.text('تنبيه السنة المالية'), findsNothing);
    await tester.pump(const Duration(seconds: 6)); // the toast leaves
  });

  testWidgets('cancelling the activation dialog leaves the gate open', (tester) async {
    await raiseGate(tester);
    await tester.tap(find.text('إدخال رمز التفعيل'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fy_activation_cancel')));
    await tester.pumpAndSettle();
    expect(find.text('تنبيه السنة المالية'), findsOneWidget);
    expect(result, isNull);
    expect(repo.created, isEmpty);
  });

  test('the source never reaches the developer password (mutation M19)', () {
    final src = File('lib/presentation/widgets/fiscal_year_gate_dialog.dart').readAsStringSync();
    expect(src, isNot(contains('developerAuthServiceProvider')));
    expect(src, isNot(contains('business_profile_provider')));
    expect(src, isNot(contains('كلمة مرور المطور')));
    expect(src, isNot(contains('obscureText')));
    expect(src, contains('FiscalYearActivationDialog.show('));
  });
}
