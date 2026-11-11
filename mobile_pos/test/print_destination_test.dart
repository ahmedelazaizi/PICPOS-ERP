import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/l10n/printing_strings.dart';
import 'package:picpos_pos/printing/pos_printing.dart';
import 'package:picpos_pos/printing/print_destination.dart';
import 'package:picpos_pos/screens/sale_receipt_page.dart';
import 'package:picpos_pos/screens/settings_page.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'fake_desktop.dart';
import 'support.dart';

class _FakeBluetooth implements PrinterTransport {
  List<PrinterDevice> devices = const [
    PrinterDevice('Mobile thermal', 'AA:BB:CC:DD:EE:FF'),
  ];
  Object? pairedError;
  Object? sendError;
  final sent = <({String address, List<int> bytes})>[];

  @override
  PrinterKind get kind => PrinterKind.bluetooth;

  @override
  Future<List<PrinterDevice>> pairedDevices() async {
    if (pairedError != null) throw pairedError!;
    return devices;
  }

  @override
  Future<void> send(String address, List<int> bytes) async {
    if (sendError != null) throw sendError!;
    sent.add((address: address, bytes: bytes));
  }
}

const _data = ReceiptViewData(
  invoiceNumber: 'INV-77',
  lines: [ReceiptLine(name: 'Tea', quantity: '2', unitPrice: '1.00', total: '2.00')],
  subtotal: '2.00',
  discount: '0.00',
  tax: '0.00',
  total: '2.00',
  paid: '2.00',
  change: '0.00',
  paymentMethod: 'cash',
);

/// Scrolls the settings list to [finder] before tapping it.
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  late FakeDesktop desktop;
  late _FakeBluetooth bluetooth;
  late MemorySecretStore secrets;
  late PosPrinting printing;

  setUp(() {
    desktop = FakeDesktop();
    bluetooth = _FakeBluetooth();
    secrets = MemorySecretStore();
    printing = PosPrinting(
      secrets: secrets,
      posApi: () => desktop.api(),
      bluetooth: bluetooth,
      rasterizer: (receipt, width) async => Uint8List.fromList([1, 2, 3]),
    );
  });

  Future<void> pumpSettings(WidgetTester tester, {Locale locale = const Locale('ar')}) async {
    setSurface(tester, kPhone);
    await tester.pumpWidget(
      PicPosMaterialApp(
        settings: PicPosAppSettings(locale: locale),
        title: (_) => 'Test',
        home: Scaffold(
          body: SettingsPage(onOpenPairing: () {}, printing: printing),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpReceipt(WidgetTester tester, {Locale locale = const Locale('ar')}) async {
    setSurface(tester, kPhone);
    await tester.pumpWidget(
      PicPosMaterialApp(
        settings: PicPosAppSettings(locale: locale),
        title: (_) => 'Test',
        home: SaleReceiptPage(data: _data, printing: printing),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('settings «الطباعة»', () {
    testWidgets('lists the desktop printers with the terminal printer preselected', (tester) async {
      await printing.setDestination(const PrintDestination.desktop());
      await pumpSettings(tester);

      expect(find.text('الطباعة'), findsWidgets);
      expect(find.text('طابعة الحاسوب'), findsOneWidget);
      expect(find.text('طابعة بلوتوث'), findsOneWidget);
      expect(find.text('نقطة البيع: Counter A'), findsOneWidget);
      expect(desktop.requests.where((r) => r.path == M1Routes.printers), hasLength(1));
      // Default = the bound terminal's printer, shown and selected.
      expect(find.text('الطابعة الافتراضية لنقطة البيع'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('print.printer.default')),
          matching: find.text('Counter A thermal'),
        ),
        findsOneWidget,
      );
      // The group is on «default» (no explicit printer id stored).
      expect(tester.widget<RadioGroup<int?>>(find.byType(RadioGroup<int?>)).groupValue, isNull);
      expect(printing.destination.printerId, isNull);
      expect(find.byKey(const Key('print.printer.2')), findsOneWidget);
      expect(find.byKey(const Key('print.printer.3')), findsOneWidget);
      expect(find.textContaining('a4 · network · 210 mm'), findsOneWidget);
    });

    testWidgets('choosing a printer is persisted and restored', (tester) async {
      await printing.setDestination(const PrintDestination.desktop());
      await pumpSettings(tester);
      await tester.ensureVisible(find.byKey(const Key('print.printer.3')));
      await tapVisible(tester, find.byKey(const Key('print.printer.3')));

      expect(printing.destination.kind, PrintDestinationKind.desktop);
      expect(printing.destination.printerId, 3);
      expect(printing.destination.printerName, 'Laser A4');
      expect(secrets.values['pos.print.destination'], contains('"printerId":3'));

      final restored = PosPrinting(secrets: secrets);
      await restored.load();
      expect(restored.destination.kind, PrintDestinationKind.desktop);
      expect(restored.destination.printerId, 3);
    });

    testWidgets('switching destination from PDF to desktop loads the list', (tester) async {
      await pumpSettings(tester);
      expect(find.byKey(const Key('print.printer.default')), findsNothing);
      await tapVisible(tester, find.byKey(const Key('print.dest.desktop')));
      expect(printing.destination.kind, PrintDestinationKind.desktop);
      expect(printing.destination.printerId, isNull);
      expect(find.byKey(const Key('print.printer.default')), findsOneWidget);
    });

    testWidgets('a terminal-less phone says so and uses the branch default', (tester) async {
      desktop.printersBody = {
        'terminal': null,
        'defaultPrinterId': 3,
        'defaultSource': 'branch',
        'printers': (desktop.printersBody['printers'] as List),
      };
      await printing.setDestination(const PrintDestination.desktop());
      await pumpSettings(tester);
      expect(find.textContaining('نقطة البيع: غير محددة'), findsOneWidget);
      expect(find.text('الطابعة الافتراضية للفرع'), findsOneWidget);
    });

    testWidgets('an unreachable desktop shows an Arabic error with retry', (tester) async {
      desktop.printersFailure = ApiError.network('down');
      await printing.setDestination(const PrintDestination.desktop());
      await pumpSettings(tester);
      expect(find.byKey(const Key('print.error')), findsOneWidget);
      expect(find.textContaining('تعذّر الاتصال بالحاسوب'), findsOneWidget);
      desktop.printersFailure = null;
      await tapVisible(
        tester,
        find.descendant(of: find.byKey(const Key('print.error')), matching: find.byType(TextButton)),
      );
      expect(find.byKey(const Key('print.printer.default')), findsOneWidget);
    });

    testWidgets('Bluetooth: paired printers are listed, chosen and persisted', (tester) async {
      await printing.setDestination(const PrintDestination.bluetooth());
      await pumpSettings(tester);
      await tapVisible(tester, find.byKey(const Key('print.bt.find')));
      await tapVisible(tester, find.byKey(const Key('print.bt.AA:BB:CC:DD:EE:FF')));
      expect(printing.destination.address, 'AA:BB:CC:DD:EE:FF');
      expect(printing.destination.deviceName, 'Mobile thermal');
      expect(find.byKey(const Key('print.bt.selected')), findsOneWidget);
      await tapVisible(tester, find.text('58 مم'));
      expect(printing.destination.paper, PaperWidth.mm58);
      expect(printing.destination.address, 'AA:BB:CC:DD:EE:FF');
      expect(secrets.values['pos.print.destination'], contains('"paper":"mm58"'));
    });

    testWidgets('Bluetooth off is explained in Arabic', (tester) async {
      bluetooth.pairedError = PrinterException('bluetoothOff');
      await printing.setDestination(const PrintDestination.bluetooth());
      await pumpSettings(tester);
      await tapVisible(tester, find.byKey(const Key('print.bt.find')));
      expect(find.textContaining('بلوتوث مغلق'), findsOneWidget);
    });

    testWidgets('English strings', (tester) async {
      await printing.setDestination(const PrintDestination.desktop());
      await pumpSettings(tester, locale: const Locale('en'));
      expect(find.text('Desktop printer'), findsOneWidget);
      expect(find.text('Point of sale: Counter A'), findsOneWidget);
    });
  });

  group('receipt print button', () {
    testWidgets('desktop destination calls the print route with the invoice', (tester) async {
      await printing.setDestination(const PrintDestination.desktop(printerId: 3));
      await pumpReceipt(tester);
      await tester.tap(find.byKey(const Key('receipt.print')));
      await tester.pumpAndSettle();
      expect(desktop.printCalls, hasLength(1));
      final call = desktop.printCalls.single;
      expect(call['invoiceNumber'], 'INV-77');
      expect(call['documentType'], 'sales_receipt');
      expect(call['printerId'], 3);
      expect(call['requestId'], isA<String>());
      expect(find.byKey(const Key('receipt.printOk')), findsOneWidget);
      expect(find.textContaining('Printer 3'), findsOneWidget);
    });

    testWidgets('the default printer sends no printerId (the terminal decides)', (tester) async {
      await printing.setDestination(const PrintDestination.desktop());
      await pumpReceipt(tester);
      await tester.tap(find.byKey(const Key('receipt.print')));
      await tester.pumpAndSettle();
      expect(desktop.printCalls.single.containsKey('printerId'), isFalse);
    });

    testWidgets('a headless desktop shows the Arabic reason', (tester) async {
      desktop.printFailure = rejection(503, 'print_unavailable');
      await printing.setDestination(const PrintDestination.desktop());
      await pumpReceipt(tester);
      await tester.tap(find.byKey(const Key('receipt.print')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('receipt.printError')), findsOneWidget);
      expect(find.textContaining('الطباعة من الحاسوب غير متاحة'), findsOneWidget);
    });

    testWidgets('Bluetooth destination sends the raster job to the printer', (tester) async {
      await printing.setDestination(
        const PrintDestination.bluetooth(
          address: 'AA:BB:CC:DD:EE:FF',
          deviceName: 'Mobile thermal',
        ),
      );
      await pumpReceipt(tester);
      await tester.tap(find.byKey(const Key('receipt.print')));
      await tester.pumpAndSettle();
      expect(bluetooth.sent.single.address, 'AA:BB:CC:DD:EE:FF');
      expect(bluetooth.sent.single.bytes, [1, 2, 3]);
      expect(desktop.printCalls, isEmpty);
      expect(find.byKey(const Key('receipt.printOk')), findsOneWidget);
    });

    testWidgets('a Bluetooth failure is explained', (tester) async {
      bluetooth.sendError = PrinterException('connectFailed');
      await printing.setDestination(
        const PrintDestination.bluetooth(address: 'AA:BB', deviceName: 'P'),
      );
      await pumpReceipt(tester);
      await tester.tap(find.byKey(const Key('receipt.print')));
      await tester.pumpAndSettle();
      expect(find.textContaining('تعذّر الاتصال بطابعة البلوتوث'), findsOneWidget);
    });
  });

  test('every printing string has Arabic and English with the same placeholders', () {
    expect(PrintStrings.table.coverageProblems(), isEmpty);
  });

  group('PosPrinting', () {
    test('PDF destination only asks for the phone sheet', () async {
      final result = await printing.printReceipt(
        invoiceNumber: 'INV-1',
        bluetoothReceipt: () => throw StateError('not for PDF'),
      );
      expect(result.status, PosPrintStatus.useSheet);
      expect(desktop.printCalls, isEmpty);
    });

    test('a lost answer retries with the SAME request id; a definitive one does not', () async {
      await printing.setDestination(const PrintDestination.desktop());
      desktop.printFailure = ApiError.network('lost');
      final first = await printing.printReceipt(
        invoiceNumber: 'INV-9',
        bluetoothReceipt: () => throw StateError('n/a'),
      );
      expect(first.status, PosPrintStatus.failed);
      expect(first.code, 'network');
      desktop.printFailure = null;
      final second = await printing.printReceipt(
        invoiceNumber: 'INV-9',
        bluetoothReceipt: () => throw StateError('n/a'),
      );
      expect(second.status, PosPrintStatus.printed);
      expect(desktop.printCalls, hasLength(2));
      expect(desktop.printCalls.first['requestId'], desktop.printCalls.last['requestId']);

      final third = await printing.printReceipt(
        invoiceNumber: 'INV-9',
        bluetoothReceipt: () => throw StateError('n/a'),
      );
      expect(third.status, PosPrintStatus.printed);
      expect(desktop.printCalls.last['requestId'], isNot(desktop.printCalls.first['requestId']));
    });

    test('server error codes and plain messages are kept', () async {
      await printing.setDestination(const PrintDestination.desktop());
      desktop.printFailure = rejection(404, 'printer_not_found');
      final result = await printing.printReceipt(
        invoiceNumber: 'INV-9',
        bluetoothReceipt: () => throw StateError('n/a'),
      );
      expect(result.code, 'printer_not_found');
      expect(result.serverMessage, 'server says printer_not_found');
    });

    test('a signed-out phone cannot print on the desktop', () async {
      final signedOut = PosPrinting(secrets: secrets, posApi: () => null);
      await signedOut.setDestination(const PrintDestination.desktop());
      final result = await signedOut.printReceipt(
        invoiceNumber: 'INV-9',
        bluetoothReceipt: () => throw StateError('n/a'),
      );
      expect(result.code, 'unauthorized');
    });
  });
}
