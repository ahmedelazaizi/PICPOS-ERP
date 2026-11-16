import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_warehouse/printing/label_printer.dart';
import 'package:picpos_warehouse/screens/count_pages.dart';
import 'package:picpos_warehouse/screens/receive_pages.dart';
import 'package:picpos_warehouse/store/wh_local_store.dart';
import 'package:picpos_warehouse/sync/wh_ops.dart';

import 'fakes.dart';
import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  for (final document in ['count', 'receipt']) {
    testWidgets('$document: Arabic local hit without a barcode selects the document line by product id', (tester) async {
      setSurface(tester, kPhone);
      final desktop = FakeDesktop();
      final session = desktop.session(MemorySecretStore());
      await session.restore();
      await session.pair(PairingPayload.parse(desktop.qr()));
      await session.login('ali', 'pw');
      session.catalog.items = [const WhItem(id: 71, code: 'P71', barcode: null, name: 'أَلْبَان', stock: [])];
      desktop.transports.last.failWith = ApiError.network('offline');
      final ops = WhOps(session: session, store: WhLocalStore.memory(), printer: const NoPrinter());
      final page = document == 'count'
          ? CountPage(ops: ops, task: const WhCountTask(ref: 'count-71', warehouseId: 1,
              warehouse: 'Main', draftGlobalId: null,
              items: [WhCountItem(productId: 71, code: 'P71', name: 'أَلْبَان', barcode: null)]))
          : PoReceivePage(ops: ops, order: const WhPurchaseOrder(ref: 'po-71', orderNumber: 'PO71',
              status: 'approved', warehouseId: 1,
              items: [WhPoItem(itemId: 1, productId: 71, name: 'أَلْبَان', barcode: null,
                trackExpiry: false, ordered: '10', received: '0')]));
      await tester.pumpWidget(PicPosMaterialApp(settings: PicPosAppSettings(locale: const Locale('en')),
        title: (_) => 'Test', home: page));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('scan.field')), 'البان');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wh.suggestion-71')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('qty.confirm')), findsOneWidget);
      expect(find.descendant(of: find.byType(BottomSheet), matching: find.text('أَلْبَان')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
