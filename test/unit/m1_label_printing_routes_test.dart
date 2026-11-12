import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart'
    show debugResetM1PrintReplays;
import 'package:picpos_erp/services/printing/remote_label_print.dart';
import 'package:picpos_erp/services/printing/remote_receipt_print.dart';
import 'package:picpos_erp/services/printing/terminal_printer_assignment.dart';

import '../helpers/wh_api_harness.dart';

void main() {
  late WhHarness h;
  late int printerId, hiddenPrinterId;
  var printed = 0;
  Map<String, Object?> body() => {
    'kind': 'item',
    'ref': 'LABEL-001',
    'printerId': printerId,
    'requestId': 'label-request-1',
  };

  setUp(() async {
    printed = 0;
    debugResetM1PrintReplays();
    h = await WhHarness.create();
    await h.product('LABEL', barcode: 'LABEL-001');
    printerId = await h.db.insertPrinter(name: 'Labels', printerType: 'usb');
    hiddenPrinterId = await h.db.insertPrinter(
      name: 'Other branch',
      printerType: 'usb',
    );
    final terminal = await h.db
        .into(h.db.posTerminals)
        .insert(
          PosTerminalsCompanion.insert(
            name: 'Other terminal',
            deviceId: 'other',
            branchId: h.branchB,
          ),
        );
    await h.db.setTerminalReceiptPrinter(terminal, hiddenPrinterId);
    RemoteLabelPrintBridge.printer = (label, printer) async {
      expect(label.barcode, 'LABEL-001');
      expect(printer.id, printerId);
      printed++;
      return const RemotePrintOutcome(RemotePrintStatus.printed);
    };
  });
  tearDown(() async {
    RemoteLabelPrintBridge.printer = null;
    await h.dispose();
  });

  test(
    'warehouse lists visible printers and repeated label request prints once',
    () async {
      final listing = await h.call('GET', '/api/m1/printers', user: h.admin);
      expect(listing.status, 200, reason: listing.text);
      final ids = (listing.json['printers'] as List).map(
        (p) => (p as Map)['id'],
      );
      expect(ids, contains(printerId));
      expect(ids, isNot(contains(hiddenPrinterId)));
      final first = await h.call(
        'POST',
        '/api/m1/print/label',
        body: body(),
        user: h.admin,
      );
      expect(first.status, 200, reason: first.text);
      final second = await h.call(
        'POST',
        '/api/m1/print/label',
        body: body(),
        user: h.admin,
      );
      expect(second.status, 200, reason: second.text);
      expect(second.json['duplicate'], true);
      expect(printed, 1);
    },
  );

  test('missing inventory permission blocks labels before printing', () async {
    final user = await h.db.getUserById(h.clerk);
    final permissions = await h.db.getAllPermissions();
    await h.db.setRolePermissions(
      user!.user.roleId!,
      permissions
          .where((p) => p.code == 'warehouse_mobile_access')
          .map((p) => p.id)
          .toList(),
    );
    expect(
      (await h.call(
        'POST',
        '/api/m1/print/label',
        body: body(),
        user: h.clerk,
      )).status,
      403,
    );
    expect(printed, 0);
  });

  test('other branch printer and receipt route are refused', () async {
    final payload = body()..['printerId'] = hiddenPrinterId;
    expect(
      (await h.call(
        'POST',
        '/api/m1/print/label',
        body: payload,
        user: h.admin,
      )).status,
      404,
    );
    expect(
      (await h.call(
        'POST',
        '/api/m1/print/receipt',
        body: {},
        user: h.admin,
      )).status,
      403,
    );
    expect(printed, 0);
  });

  test('wrong device kind cannot print warehouse labels', () async {
    await h.pairKind('pos-label', 'pos');
    expect(
      (await h.call(
        'POST',
        '/api/m1/print/label',
        body: body(),
        user: h.admin,
        device: 'pos-label',
      )).status,
      403,
    );
    expect(printed, 0);
  });

  test(
    'headless desktop returns actionable failure without a successful replay',
    () async {
      RemoteLabelPrintBridge.printer = null;
      final response = await h.call(
        'POST',
        '/api/m1/print/label',
        body: body(),
        user: h.admin,
      );
      expect(response.status, 503);
      expect(response.error, 'print_unavailable');
      expect(printed, 0);
    },
  );
}
