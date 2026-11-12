import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_warehouse/printing/desktop_label_destination.dart';
import 'package:picpos_warehouse/printing/label_printer.dart';
import 'package:picpos_warehouse/screens/printer_settings_page.dart';
import 'package:picpos_warehouse/session/wh_session.dart';
import 'package:picpos_warehouse/store/wh_local_store.dart';
import 'package:picpos_warehouse/sync/wh_ops.dart';

void main() {
  testWidgets('desktop chooser lists printers and restores selected printer and destination', (tester) async {
    final secrets = MemorySecretStore();
    final session = WhSession(secrets)
      ..serverUrl = Uri.parse('https://office')
      ..branchId = 3
      ..client = WarehouseLanClient(
        transport: FakeTransport(TransportKind.lan, handler: (_) => const ApiResponse(200,
          '{"defaultPrinterId":4,"defaultSource":"branch","printers":['
          '{"id":4,"name":"Branch thermal","role":"receipt","connectionType":"usb"},'
          '{"id":5,"name":"Labels","role":"label","connectionType":"usb"}]}')),
        headers: const ApiHeaderBuilder(appVersion: 'test'),
        credentials: const ApiCredentials(deviceId: 'wh', deviceToken: 'dt', sessionToken: 'st'));
    final destination = DesktopLabelDestination(session);
    final store = WhLocalStore.memory();
    final service = PrintService(store: store.store, transports: []);
    await service.init();
    final ops = WhOps(session: session, store: store,
      printer: ServiceLabelPrinter(service, desktop: destination));
    await tester.pumpWidget(MaterialApp(home: PrinterSettingsPage(ops: ops)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('printer.desktop')));
    await tester.pumpAndSettle();
    expect(find.text('Branch thermal'), findsWidgets);
    await tester.tap(find.byKey(const Key('printer.desktop.5')));
    await tester.pumpAndSettle();
    final restored = DesktopLabelDestination(session);
    await restored.restore();
    expect(restored.selected, isTrue);
    expect(restored.printerId, 5);
    expect(restored.printerName, 'Labels');
    await tester.tap(find.byKey(const Key('printer.bluetooth')));
    await tester.pumpAndSettle();
    await restored.restore();
    expect(restored.selected, isFalse);
    expect(tester.takeException(), isNull);
  });
}
