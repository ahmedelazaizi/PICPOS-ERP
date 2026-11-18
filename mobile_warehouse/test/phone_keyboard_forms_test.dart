// DEFECT-077 follow-up: warehouse forms, keypad and modal inputs with the IME.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_warehouse/printing/label_printer.dart';
import 'package:picpos_warehouse/screens/count_pages.dart';
import 'package:picpos_warehouse/screens/purchase_invoice_page.dart';
import 'package:picpos_warehouse/screens/receive_pages.dart';
import 'package:picpos_warehouse/screens/supervisor_proof.dart';
import 'package:picpos_warehouse/screens/transfer_pages.dart';
import 'package:picpos_warehouse/store/wh_local_store.dart';
import 'package:picpos_warehouse/sync/wh_ops.dart';

import 'docs_flow_test.dart' show kSupervisor, signedIn, scan, typeQty;
import 'fake_office.dart';
import 'layout_checks.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      for (final form in ['purchase', 'receive', 'count', 'transfer', 'voucher', 'batch', 'supervisor']) {
        testWidgets('warehouse $form $locale $scale keyboard remains usable', (tester) async {
          setSurface(tester, const Size(360, 640));
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final office = FakeOffice()..permissions = [...kSupervisor, 'purchases_create', 'purchases_cost_edit'];
          final ops = WhOps(session: await signedIn(office), store: WhLocalStore.memory(), printer: const NoPrinter());
          final Widget page = switch (form) {
            'purchase' => PurchaseInvoicePage(ops: ops),
            'receive' => PoReceivePage(ops: ops, order: WhPurchaseOrder.fromJson(office.orders.first)),
            'count' => CountPage(ops: ops, task: WhCountTask.fromJson(office.countTasks.first)),
            'transfer' => NewTransferPage(ops: ops),
            'supervisor' => Scaffold(body: Builder(builder: (context) => TextButton(
              onPressed: () => askSupervisorProof(context, ops, kind: 'transfer', ref: 'T1', action: 'approve'),
              child: const Text('Supervisor')))),
            _ => VoucherPage(ops: ops),
          };
          await tester.pumpWidget(PicPosMaterialApp(
            settings: PicPosAppSettings(locale: Locale(locale)), title: (_) => 'Test', home: page));
          await tester.pumpAndSettle();
          if (form == 'supervisor') {
            await tester.tap(find.text('Supervisor'));
            await tester.pumpAndSettle();
          }
          if (form == 'batch') {
            await tester.tap(find.text(locale == 'ar' ? 'إدخال' : 'In'));
            await tester.pumpAndSettle();
            await tester.ensureVisible(find.byKey(const Key('scan.field')));
            await scan(tester, '6221234567890');
            await typeQty(tester, '2');
          }
          expect(tester.takeException(), isNull);
          // WH-2..WH-4: 48 dp targets, 12 dp text, the save button in #15803D, and the
          // first field is not rebuilt when the keyboard opens (DEFECT-078).
          expectTargets(tester, where: '$form $locale $scale');
          expectMinFont(tester, where: '$form $locale $scale');
          const saveKeys = {'purchase': 'pi.submit', 'receive': 'receive.send', 'count': 'count.send', 'transfer': 'transfer.send', 'voucher': 'voucher.send'};
          if (saveKeys[form] != null) {
            expect(tester.widget<FilledButton>(find.byKey(Key(saveKeys[form]!))).style?.backgroundColor?.resolve({}), PicPosTokens.successStrong);
          }
          if (form != 'supervisor') await expectFirstFieldSurvivesKeyboard(tester);
          tester.view.viewInsets = const FakeViewPadding(bottom: 260);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (form == 'supervisor' || form == 'batch') {
            await tester.enterText(find.byType(TextField).last, 'ملاحظة عربية طويلة لإيضاح سبب الحركة والتحقق من إمكانية القراءة والإدخال');
            await tester.pumpAndSettle();
            final action = find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton));
            await tester.ensureVisible(action);
            expect(action.hitTestable(), findsOneWidget);
          } else {
            final key = switch (form) {
              'purchase' => 'pi.submit', 'receive' => 'receive.send',
              'count' => 'count.send', 'transfer' => 'transfer.send', _ => 'voucher.send',
            };
            final action = find.byKey(Key(key));
            await tester.ensureVisible(action);
            expect(action.hitTestable(), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
