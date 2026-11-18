// WH-4: transfers, vouchers, labels, approvals and the app lock on the new
// design system: targets >= 48, text >= 12, scale 0.85 / 1.0 / 1.3, AR + EN,
// keyboard, green save button, first field identity.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_warehouse/printing/label_printer.dart';
import 'package:picpos_warehouse/screens/approvals_page.dart';
import 'package:picpos_warehouse/screens/labels_page.dart';
import 'package:picpos_warehouse/screens/transfer_pages.dart';
import 'package:picpos_warehouse/session/app_lock.dart';
import 'package:picpos_warehouse/store/wh_local_store.dart';
import 'package:picpos_warehouse/sync/wh_ops.dart';
import 'package:picpos_warehouse/widgets/wh_page.dart';

import 'docs_flow_test.dart' show kSupervisor, signedIn;
import 'fake_office.dart';
import 'layout_checks.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      for (final page in ['transfers', 'newTransfer', 'voucher', 'labels', 'approvals', 'lockSetup', 'lockUnlock']) {
        testWidgets('WH-4 $page $locale x$scale: targets >= 48, fonts >= 12, keyboard, field identity', (tester) async {
          setSurface(tester, const Size(360, 640));
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final office = FakeOffice()..permissions = [...kSupervisor];
          final session = await signedIn(office);
          final ops = WhOps(session: session, store: WhLocalStore.memory(), printer: const NoPrinter());
          if (page == 'lockUnlock') await tester.runAsync(() => session.setLocalPin('1234'));
          final Widget home = switch (page) {
            'transfers' => TransfersPage(ops: ops),
            'newTransfer' => NewTransferPage(ops: ops),
            'voucher' => VoucherPage(ops: ops),
            'labels' => LabelsPage(ops: ops),
            'approvals' => ApprovalsPage(ops: ops),
            _ => AppLockGate(session: session, child: const Text('inside')),
          };
          await tester.pumpWidget(PicPosMaterialApp(settings: PicPosAppSettings(locale: Locale(locale)), title: (_) => 'Test', home: home));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (page.startsWith('lock')) {
            expect(find.byType(PicPosHeroBar), findsOneWidget, reason: 'lock screen: hero bar');
          } else {
            expect(find.byType(WhPageScaffold), findsOneWidget);
          }
          expectTargets(tester, where: '$page $locale x$scale');
          expectMinFont(tester, where: '$page $locale x$scale');
          for (final key in ['transfer.send', 'voucher.send', 'wh.appPinSave']) {
            if (find.byKey(Key(key)).evaluate().isEmpty) continue;
            expect(tester.widget<FilledButton>(find.byKey(Key(key))).style?.backgroundColor?.resolve({}), PicPosTokens.successStrong, reason: key);
            expect(tester.getSize(find.byKey(Key(key))).height, greaterThanOrEqualTo(PicPosTargets.primary), reason: key);
          }
          await expectFirstFieldSurvivesKeyboard(tester);
          tester.view.viewInsets = const FakeViewPadding(bottom: 260);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          for (final key in ['transfer.send', 'voucher.send']) {
            final action = find.byKey(Key(key));
            if (action.evaluate().isEmpty) continue;
            await tester.ensureVisible(action);
            expect(action.hitTestable(), findsOneWidget, reason: '$key reachable with the keyboard');
          }
        });
      }
    }
  }
}
