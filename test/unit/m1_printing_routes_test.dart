import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart'
    show debugResetM1PrintReplays;
import 'package:picpos_erp/services/api/lan_pairing_service.dart';
import 'package:picpos_erp/services/printing/remote_receipt_print.dart';
import 'package:picpos_erp/services/printing/terminal_printer_assignment.dart';

import '../helpers/lan_host_harness.dart';

/// Cashier phone → desktop printers: `GET /api/m1/printers` and
/// `POST /api/m1/print/receipt` (scope, terminal binding, idempotency).
void main() {
  late LanHost host;
  late HostFixture fixture;
  late int branch;
  late int terminalA, terminalB, otherBranchTerminal;
  late int printerA, printerB, kitchen, a4, otherBranchPrinter;
  late int invoiceId;
  late String invoiceNumber;
  final printed = <({int invoiceId, int printerId})>[];

  Future<LanDevice> pairPos({int? terminalId, String? tag}) async {
    final device = LanDevice(
      host.overHttp(await host.serve()),
      'print-pos-${tag ?? ''}-${DateTime.now().microsecondsSinceEpoch}',
      rolesFrom: host.db,
    );
    final offer = await host.issue(kind: 'pos', branchId: branch);
    host.pairing.rememberTerminalChoice(offer, terminalId);
    final paired = await device.pair(offer.code, kind: 'pos', branchId: branch);
    expect(paired.status, 200, reason: '$paired');
    final login = await device.login('mgr1', HostFixture.mgrPw);
    expect(login.status, 200, reason: '$login');
    return device;
  }

  setUp(() async {
    printed.clear();
    debugResetM1PrintReplays();
    RemotePrintBridge.printer = (id, printer) async {
      printed.add((invoiceId: id, printerId: printer.id));
      return const RemotePrintOutcome(RemotePrintStatus.printed);
    };
    host = await LanHost.start();
    fixture = await HostFixture.seed(host.db);
    branch = fixture.branch1;
    final db = host.db;
    await (db.update(db.branches)..where((b) => b.id.equals(branch))).write(
      const BranchesCompanion(code: Value('B1')),
    );
    final permissions = await db.getAllPermissions();
    await db.setRolePermissions(
      fixture.mgrRoleId,
      permissions
          .where(
            (p) => {
              PermissionCodes.posAccess,
              PermissionCodes.salesCreate,
            }.contains(p.code),
          )
          .map((p) => p.id)
          .toList(),
    );
    Future<int> terminal(String name, int branchId) => db
        .into(db.posTerminals)
        .insert(
          PosTerminalsCompanion.insert(
            name: name,
            deviceId: 'dev-$name',
            branchId: branchId,
          ),
        );
    terminalA = await terminal('Counter A', branch);
    terminalB = await terminal('Counter B', branch);
    otherBranchTerminal = await terminal('Remote', fixture.branch2);
    printerA = await db.insertPrinter(
      name: 'Counter A thermal',
      printerType: 'usb',
      paperWidthMm: 80,
    );
    printerB = await db.insertPrinter(
      name: 'Back office receipt',
      printerType: 'network',
      paperWidthMm: 80,
    );
    kitchen = await db.insertPrinter(
      name: 'Kitchen',
      printerType: 'thermal',
      purpose: 'kitchen',
      paperWidthMm: 80,
    );
    a4 = await db.insertPrinter(
      name: 'Laser A4',
      printerType: 'usb',
      paperWidthMm: 210,
    );
    otherBranchPrinter = await db.insertPrinter(
      name: 'Remote branch printer',
      printerType: 'usb',
    );
    await db.setTerminalReceiptPrinter(terminalA, printerA);
    await db.setTerminalReceiptPrinter(otherBranchTerminal, otherBranchPrinter);
    final warehouse = (await (db.select(
      db.warehouses,
    )..where((w) => w.branchId.equals(branch))).get()).first;
    invoiceNumber = 'INV-PRINT-1';
    invoiceId = await db
        .into(db.salesInvoices)
        .insert(
          SalesInvoicesCompanion.insert(
            invoiceNumber: invoiceNumber,
            warehouseId: warehouse.id,
            userId: fixture.mgrId,
            invoiceDate: DateTime(2026, 11, 8),
            branchId: Value(branch),
          ),
        );
  });

  tearDown(() async {
    RemotePrintBridge.printer = null;
    await host.close();
  });

  Future<ApiResp> printReceipt(LanDevice d, Map<String, Object?> body) =>
      d.post('/api/m1/print/receipt', body);

  group('GET /api/m1/printers', () {
    test('lists the visible printers and marks the bound terminal default', () async {
      final phone = await pairPos(terminalId: terminalA);
      addTearDown(phone.dispose);
      final res = await phone.get('/api/m1/printers');
      expect(res.status, 200, reason: '$res');
      expect(res.json['terminal'], {'id': terminalA, 'name': 'Counter A'});
      expect(res.json['defaultPrinterId'], printerA);
      expect(res.json['defaultSource'], 'terminal');
      final printers = (res.json['printers'] as List).cast<Map>();
      final byId = {for (final p in printers) p['id']: p};
      expect(byId.keys, containsAll([printerA, printerB, kitchen, a4]));
      // Printer of a terminal of ANOTHER branch is not visible.
      expect(byId.containsKey(otherBranchPrinter), isFalse);
      expect(byId[printerA]!['isTerminalDefault'], isTrue);
      expect(byId[printerA]!['terminalName'], 'Counter A');
      expect(byId[printerA]!['connectionType'], 'usb');
      expect(byId[printerB]!['isTerminalDefault'], isFalse);
      expect(byId[printerB]!['connectionType'], 'network');
      expect(byId[printerB]!['terminalId'], isNull);
      expect(byId[kitchen]!['role'], 'kitchen');
      expect(byId[kitchen]!['connectionType'], 'com');
      expect(byId[a4]!['role'], 'a4');
      expect(byId[printerA]!['role'], 'receipt');
      expect(byId[printerA]!['paperWidthMm'], 80);
    });

    test('a phone without a terminal falls back to the branch default', () async {
      final phone = await pairPos();
      addTearDown(phone.dispose);
      final res = await phone.get('/api/m1/printers');
      expect(res.status, 200, reason: '$res');
      expect(res.json['terminal'], isNull);
      expect(res.json['defaultSource'], 'branch');
      expect(res.json['defaultPrinterId'], isNotNull);
    });

    test('an inactive terminal printer assignment falls back to the branch', () async {
      await host.db.setTerminalReceiptPrinter(terminalB, printerB);
      await (host.db.update(host.db.printers)
            ..where((p) => p.id.equals(printerB)))
          .write(const PrintersCompanion(isActive: Value(false)));
      final phone = await pairPos(terminalId: terminalB);
      addTearDown(phone.dispose);
      final res = await phone.get('/api/m1/printers');
      expect(res.json['terminal'], {'id': terminalB, 'name': 'Counter B'});
      expect(res.json['defaultSource'], 'branch');
      final ids = [for (final p in res.json['printers'] as List) (p as Map)['id']];
      expect(ids, isNot(contains(printerB)));
    });
  });

  group('POST /api/m1/print/receipt', () {
    test('prints on the printer of the bound terminal', () async {
      final phone = await pairPos(terminalId: terminalA);
      addTearDown(phone.dispose);
      final res = await printReceipt(phone, {
        'documentType': 'sales_receipt',
        'invoiceNumber': invoiceNumber,
      });
      expect(res.status, 200, reason: '$res');
      expect(res.json['status'], 'accepted');
      expect(res.json['duplicate'], false);
      expect(res.json['printer'], {'id': printerA, 'name': 'Counter A thermal'});
      expect(res.json['printerSource'], 'terminal');
      expect(printed, [(invoiceId: invoiceId, printerId: printerA)]);
    });

    test('falls back to the branch default receipt printer', () async {
      final phone = await pairPos(terminalId: terminalB);
      addTearDown(phone.dispose);
      final res = await printReceipt(phone, {'invoiceNumber': invoiceNumber});
      expect(res.status, 200, reason: '$res');
      expect(res.json['printerSource'], 'branch');
      final branchDefault = (await host.db.getActivePrinterByPurpose(
        'pos_receipt',
      ))!.id;
      expect(printed.single.printerId, branchDefault);
    });

    test('an explicit printer wins; one the phone cannot see is refused', () async {
      final phone = await pairPos(terminalId: terminalA);
      addTearDown(phone.dispose);
      final chosen = await printReceipt(phone, {
        'invoiceId': invoiceId,
        'printerId': printerB,
      });
      expect(chosen.status, 200, reason: '$chosen');
      expect(chosen.json['printerSource'], 'selected');
      expect(printed.single.printerId, printerB);
      final hidden = await printReceipt(phone, {
        'invoiceNumber': invoiceNumber,
        'printerId': otherBranchPrinter,
      });
      expect(hidden.status, 404);
      expect(hidden.json['error'], 'printer_not_found');
      expect(printed, hasLength(1));
    });

    test('is idempotent per requestId and prints again for a new one', () async {
      final phone = await pairPos(terminalId: terminalA);
      addTearDown(phone.dispose);
      final body = {'invoiceNumber': invoiceNumber, 'requestId': 'r-1'};
      final first = await printReceipt(phone, body);
      final replay = await printReceipt(phone, body);
      expect(first.json['duplicate'], false);
      expect(replay.status, 200);
      expect(replay.json['duplicate'], true);
      expect(printed, hasLength(1));
      final again = await printReceipt(phone, {...body, 'requestId': 'r-2'});
      expect(again.json['duplicate'], false);
      expect(printed, hasLength(2));
    });

    test('without a requestId a double tap prints once', () async {
      final phone = await pairPos(terminalId: terminalA);
      addTearDown(phone.dispose);
      final results = await Future.wait([
        printReceipt(phone, {'invoiceNumber': invoiceNumber}),
        printReceipt(phone, {'invoiceNumber': invoiceNumber}),
      ]);
      expect(results.map((r) => r.status), everyElement(200));
      expect(printed, hasLength(1));
    });

    test('a headless server answers a clear print_unavailable', () async {
      RemotePrintBridge.printer = null;
      final phone = await pairPos(terminalId: terminalA);
      addTearDown(phone.dispose);
      final res = await printReceipt(phone, {'invoiceNumber': invoiceNumber});
      expect(res.status, 503);
      expect(res.json['status'], 'failed');
      expect(res.json['error'], 'print_unavailable');
      expect(res.json['message'], contains('الطباعة من الحاسوب غير متاحة'));
    });

    test('reports an unreachable printer and a failed print with a reason', () async {
      final phone = await pairPos(terminalId: terminalA);
      addTearDown(phone.dispose);
      RemotePrintBridge.printer = (_, _) async =>
          const RemotePrintOutcome(RemotePrintStatus.printerUnreachable);
      final unreachable = await printReceipt(phone, {
        'invoiceNumber': invoiceNumber,
        'requestId': 'u',
      });
      expect(unreachable.status, 502);
      expect(unreachable.json['error'], 'printer_unreachable');
      expect(unreachable.json['message'], contains('Counter A thermal'));
      RemotePrintBridge.printer = (_, _) async => const RemotePrintOutcome(
        RemotePrintStatus.notPrinted,
        'لا يوجد قالب صالح',
      );
      final failed = await printReceipt(phone, {
        'invoiceNumber': invoiceNumber,
        'requestId': 'f',
      });
      expect(failed.status, 502);
      expect(failed.json['error'], 'print_failed');
      expect(failed.json['message'], 'لا يوجد قالب صالح');
      // A failure is not remembered as accepted: a retry prints.
      RemotePrintBridge.printer = (id, p) async {
        printed.add((invoiceId: id, printerId: p.id));
        return const RemotePrintOutcome(RemotePrintStatus.printed);
      };
      final retry = await printReceipt(phone, {
        'invoiceNumber': invoiceNumber,
        'requestId': 'f',
      });
      expect(retry.json['status'], 'accepted');
      expect(printed, hasLength(1));
    });

    test('unknown invoice, other users invoice and bad documents are refused', () async {
      final phone = await pairPos(terminalId: terminalA);
      addTearDown(phone.dispose);
      final missing = await printReceipt(phone, {'invoiceNumber': 'NOPE'});
      expect(missing.status, 404);
      expect(missing.json['error'], 'invoice_not_found');
      final warehouse = (await host.db.select(host.db.warehouses).get()).first;
      await host.db
          .into(host.db.salesInvoices)
          .insert(
            SalesInvoicesCompanion.insert(
              invoiceNumber: 'INV-OTHER',
              warehouseId: warehouse.id,
              userId: fixture.outsiderId,
              invoiceDate: DateTime(2026, 11, 8),
              branchId: Value(branch),
            ),
          );
      final foreign = await printReceipt(phone, {'invoiceNumber': 'INV-OTHER'});
      expect(foreign.status, 404);
      final wrongType = await printReceipt(phone, {
        'documentType': 'purchase_invoice',
        'invoiceNumber': invoiceNumber,
      });
      expect(wrongType.status, 422);
      expect(wrongType.json['error'], 'unsupported_document');
      expect(printed, isEmpty);
    });

    test('no receipt printer configured is a clear no_printer', () async {
      await host.db.delete(host.db.printers).go();
      final phone = await pairPos();
      addTearDown(phone.dispose);
      final res = await printReceipt(phone, {'invoiceNumber': invoiceNumber});
      expect(res.status, 409);
      expect(res.json['error'], 'no_printer');
    });
  });

  group('device-kind scope', () {
    test('warehouse and mirror devices cannot list or print', () async {
      final warehouse = LanDevice(
        host.overHttp(await host.serve()),
        'wh-${DateTime.now().microsecondsSinceEpoch}',
        rolesFrom: host.db,
      );
      addTearDown(warehouse.dispose);
      final whOffer = await host.issue(
        kind: 'warehouse',
        branchId: branch,
        fingerprint: 'AA:BB',
      );
      expect((await warehouse.pair(whOffer.code, kind: 'warehouse', branchId: branch)).status, 200);
      for (final res in [
        await warehouse.get('/api/m1/printers'),
        await warehouse.post('/api/m1/print/receipt', {'invoiceNumber': invoiceNumber}),
      ]) {
        expect(res.status, 403);
        expect(res.body, contains('device_scope'));
      }

      final mirror = LanDevice(
        host.overHttp(await host.serve()),
        'mirror-${DateTime.now().microsecondsSinceEpoch}',
        rolesFrom: host.db,
      );
      addTearDown(mirror.dispose);
      final mirrorOffer = await host.issue(kind: 'mirror');
      expect((await mirror.pair(mirrorOffer.code, kind: 'mirror')).status, 200);
      final res = await mirror.get('/api/m1/printers');
      expect(res.status, 403);
      expect(res.body, contains('device_scope'));
      expect(printed, isEmpty);
    });

    test('a pos device whose user lacks pos_access is refused', () async {
      final phone = await pairPos();
      addTearDown(phone.dispose);
      await host.db.setRolePermissions(fixture.mgrRoleId, const []);
      final res = await phone.get('/api/m1/printers');
      expect(res.status, 403);
    });
  });

  group('terminal binding at pairing', () {
    test('the chosen terminal is bound, returned and the slot code still allocated', () async {
      final device = LanDevice(
        host.overHttp(await host.serve()),
        'bind-${DateTime.now().microsecondsSinceEpoch}',
        rolesFrom: host.db,
      );
      addTearDown(device.dispose);
      await host.pairing.validateTerminalChoice(
        deviceKind: 'pos',
        branchId: branch,
        terminalId: terminalA,
      );
      final offer = await host.issue(kind: 'pos', branchId: branch);
      host.pairing.rememberTerminalChoice(offer, terminalA);
      final paired = await device.pair(offer.code, kind: 'pos', branchId: branch);
      expect(paired.status, 200, reason: '$paired');
      expect(paired.json['terminalId'], terminalA);
      expect(paired.json['terminalName'], 'Counter A');
      expect(paired.json['terminalCode'], 'T01');
      final bound = await host.db.lanDeviceTerminal(device.id);
      expect(bound?.id, terminalA);
      expect(await host.pairing.terminalBindingOf(device.id), (
        id: terminalA,
        name: 'Counter A',
      ));
    });

    test('no choice keeps today\'s auto allocation and a later pairing clears the binding', () async {
      final device = LanDevice(
        host.overHttp(await host.serve()),
        'auto-${DateTime.now().microsecondsSinceEpoch}',
        rolesFrom: host.db,
      );
      addTearDown(device.dispose);
      final first = await host.issue(kind: 'pos', branchId: branch);
      host.pairing.rememberTerminalChoice(first, terminalA);
      expect((await device.pair(first.code, kind: 'pos', branchId: branch)).status, 200);
      expect((await host.db.lanDeviceTerminal(device.id))?.id, terminalA);

      final second = await host.issue(kind: 'pos', branchId: branch);
      host.pairing.rememberTerminalChoice(second, null);
      final paired = await device.pair(second.code, kind: 'pos', branchId: branch);
      expect(paired.status, 200, reason: '$paired');
      expect(paired.json.containsKey('terminalId'), isFalse);
      expect(paired.json['terminalCode'], 'T01', reason: 'same device keeps its slot');
      expect(await host.db.lanDeviceTerminal(device.id), isNull);
    });

    test('a terminal of another branch, an inactive one or a non-pos code is rejected', () async {
      await (host.db.update(host.db.posTerminals)
            ..where((t) => t.id.equals(terminalB)))
          .write(const PosTerminalsCompanion(isActive: Value(false)));
      for (final id in [otherBranchTerminal, terminalB, 99999]) {
        await expectLater(
          host.pairing.validateTerminalChoice(
            deviceKind: 'pos',
            branchId: branch,
            terminalId: id,
          ),
          throwsArgumentError,
          reason: 'terminal $id',
        );
      }
      await expectLater(
        host.pairing.validateTerminalChoice(
          deviceKind: 'warehouse',
          branchId: branch,
          terminalId: terminalA,
        ),
        throwsArgumentError,
      );
    });

    test('the picker source lists the branch terminals with their printers', () async {
      final choices = await host.pairing.terminalChoices(branch);
      expect(choices.map((t) => t.name), ['Counter A', 'Counter B']);
      expect(choices.first.printerName, 'Counter A thermal');
      expect(choices.last.printerId, isNull);
      expect(jsonEncode(choices.map((t) => t.branchId).toSet().toList()), '[$branch]');
    });
  });
}
