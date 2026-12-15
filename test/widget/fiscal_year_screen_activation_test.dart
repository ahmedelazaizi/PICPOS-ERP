// FYA-C / d6: the fiscal-year screen asks for the activation code, not for the
// developer password.
//   - "سنة مالية جديدة" opens the activation dialog;
//   - only an accepted code opens the create-year dialog (mutation M20);
//   - the file no longer mentions the developer password at all.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/fiscal_activation/fiscal_year_activation_gate.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_errors.dart';
import 'package:picpos_erp/presentation/screens/fiscal_year_screen.dart';
import 'package:picpos_erp/services/fiscal_activation/fiscal_year_activation_service.dart';

import 'fy_activation_widget_kit.dart';

void main() {
  late FakeActivationService service;
  late FakeAccountingRepo repo;

  setUp(() {
    repo = FakeAccountingRepo();
    service = FakeActivationService(FyPreflightResult.ok(fakePayload(DateTime(2041, 1, 1))));
    FiscalYearActivationGate.clear();
  });

  Future<void> openScreen(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(activationApp(
      service: service,
      repo: repo,
      home: const FiscalYearScreen(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> pressNewYear(WidgetTester tester) async {
    await tester.tap(find.text('سنة مالية جديدة'));
    await tester.pumpAndSettle();
  }

  Future<void> acceptCode(WidgetTester tester) async {
    await tester.enterText(find.byKey(const Key('fy_activation_code_field')), kTypedCode);
    await tester.tap(find.byKey(const Key('fy_activation_verify')));
    await tester.pumpAndSettle();
  }

  // The create-year dialog of the screen is the only place with these fields.
  final createDialogTitle = find.descendant(of: find.byType(AlertDialog), matching: find.text('سنة مالية جديدة'));
  final createDialogDateLabel = find.text('من تاريخ');

  testWidgets('the button shows the activation dialog, not the developer-password dialog', (tester) async {
    await openScreen(tester);
    await pressNewYear(tester);

    expect(find.byKey(const Key('fy_activation_code_field')), findsOneWidget);
    expect(find.text('رقم تعريف هذا الجهاز'), findsOneWidget);
    expect(find.textContaining('كلمة مرور'), findsNothing);
    expect(find.textContaining('صلاحية المطور'), findsNothing);
    expect(createDialogTitle, findsNothing, reason: 'the create dialog waits for the code');
  });

  testWidgets('an accepted code opens the create-year dialog', (tester) async {
    await openScreen(tester);
    await pressNewYear(tester);
    await acceptCode(tester);
    await tester.tap(find.byKey(const Key('fy_activation_continue')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('fy_activation_code_field')), findsNothing);
    expect(createDialogTitle, findsOneWidget);
    expect(createDialogDateLabel, findsOneWidget);
    expect(find.text('إلى تاريخ'), findsOneWidget);
  });

  testWidgets('a refused code never opens the create-year dialog', (tester) async {
    service.next = FyPreflightResult.refused(
        FyActivationFailure.signature, fyActivationMessage(FyActivationFailure.signature));
    await openScreen(tester);
    await pressNewYear(tester);
    await acceptCode(tester);

    expect(find.byKey(const Key('fy_activation_error')), findsOneWidget);
    expect(createDialogTitle, findsNothing);

    await tester.tap(find.byKey(const Key('fy_activation_cancel')));
    await tester.pumpAndSettle();
    expect(createDialogTitle, findsNothing);
    expect(createDialogDateLabel, findsNothing);
  });

  testWidgets('cancelling the activation dialog does not open the create-year dialog', (tester) async {
    await openScreen(tester);
    await pressNewYear(tester);
    await tester.tap(find.byKey(const Key('fy_activation_cancel')));
    await tester.pumpAndSettle();
    expect(createDialogTitle, findsNothing);
    expect(createDialogDateLabel, findsNothing);
  });

  testWidgets('cancelling after an accepted code does not open it either', (tester) async {
    await openScreen(tester);
    await pressNewYear(tester);
    await acceptCode(tester);
    await tester.tap(find.byKey(const Key('fy_activation_cancel')));
    await tester.pumpAndSettle();
    expect(createDialogTitle, findsNothing);
    expect(FiscalYearActivationGate.peek(), isNull, reason: 'an unused code is not left pending');
  });

  test('the screen file no longer reaches the developer password', () {
    final src = File('lib/presentation/screens/fiscal_year_screen.dart').readAsStringSync();
    expect(src, isNot(contains('developerAuthServiceProvider')));
    expect(src, isNot(contains('كلمة مرور المطور')));
    expect(src, isNot(contains('business_profile_provider')));
    expect(src, isNot(contains('_verifyAndConfirm')));
    expect(src, contains('FiscalYearActivationDialog.show(context)'));
  });

  test('the periods part file has no developer-password path either', () {
    final src = File('lib/presentation/screens/fiscal_year_screen_periods.dart').readAsStringSync();
    expect(src, isNot(contains('developerAuthServiceProvider')));
  });
}
