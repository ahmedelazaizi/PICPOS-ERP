// Round 2 / numbering: a SECOND client device (HTTP harness, real router over a
// real loopback socket, PgLanHost) sells against the SAME database as the phone
// (picpos_qa_phone). Never resets anything: only POSTs through the production API.
// SD_STEP=A|B tags the run; results are printed and written to second_device_<step>.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import '../../test/helpers/lan_host_harness.dart' show LanDevice;
import '../../test/helpers/pg_lan_host_harness.dart';
import '../../test/pg_e2e/pg_world.dart' show extraPg, safePgConfig;

void main() {
  test('second client device sells offline-style against the phone database', () async {
    if (Platform.environment['PHONE_HOST'] != '1') {
      fail('Opt in with PHONE_HOST=1 and PG_TEST_DSN for picpos_qa_phone');
    }
    expect(safePgConfig().database, 'picpos_qa_phone');
    final dir = Directory(Platform.environment['PICPOS_DATA_DIR'] ?? '');
    expect(dir.absolute.path.startsWith(r'D:\qa\phone-tmp\'), isTrue);
    final step = Platform.environment['SD_STEP'] ?? 'A';
    final firstLocal = int.parse(Platform.environment['SD_FIRST'] ?? '1');
    DiagnosticLogger.enableTestMode();
    final db = extraPg();
    final host = await PgLanHost.start(db: db);
    addTearDown(host.close);
    final base = await host.serve();
    final dev = LanDevice(host.overHttp(base), 'harness-device-second-pos-0001', name: 'Harness POS 2');
    final offer = await host.issue(kind: 'pos', branchId: 1, actor: 1);
    final paired = await dev.pair(offer.code, kind: 'pos', branchId: 1);
    expect(paired.status, 200, reason: paired.body);
    final login = await dev.login('cashier', 'PhoneCash#2026');
    expect(login.status, 200, reason: login.body);
    final reg = await dev.post('/api/pos-terminals/register',
        {'deviceId': dev.id, 'name': 'Harness POS 2'}, withSession: false);
    expect(reg.status, 200, reason: reg.body);
    final terminalId = (reg.json['id'] as num).toInt();
    final product = (await db.customSelect(
            "SELECT id, global_id FROM products WHERE code='PHONE-A'").get())
        .single
        .data;
    final out = <Map<String, Object?>>[];
    // The device is "offline": it numbers locally POS-<n> (n continues its own
    // counter) and stamps B1-T<terminalId>- exactly like the production client.
    for (var i = 0; i < 2; i++) {
      final local = 'POS-${firstLocal + i}';
      final stamped = 'B1-T$terminalId-$local';
      final r = await dev.post('/api/sales', {
        'globalId': 'harness-$step-${DateTime.now().microsecondsSinceEpoch}-$i',
        'invoiceNumber': stamped,
        'clientIpSuffix': 'CL',
        'terminalId': terminalId,
        'warehouseId': 1,
        'userId': 2,
        'createdByUsername': 'cashier',
        'branchId': 1,
        'subtotal': 10.0, 'discount': 0.0, 'tax': 0.0, 'total': 10.0, 'paid': 10.0,
        'roundingAdjustment': 0.0, 'paymentMethod': 'cash', 'deliveryFee': 0.0,
        'cashAmount': 10.0, 'bankAmount': 0.0, 'saleType': 'default',
        'items': [
          {
            'productId': product['id'], 'productGlobalId': product['global_id'],
            'quantity': 1.0, 'unitPrice': 10.0, 'discount': 0.0, 'taxRate': 0.0,
            'taxAmount': 0.0, 'total': 10.0, 'costPrice': 0.0, 'quantityInBase': 1.0,
          }
        ],
        'invoiceDate': DateTime.now().toIso8601String(),
        'cashSafeId': 1,
      });
      out.add({'printedOnDevice': stamped, 'status': r.status, 'body': r.body});
      // ignore: avoid_print
      print('SECOND_DEVICE step=$step printed=$stamped status=${r.status} body=${r.body}');
    }
    File('${dir.path}/second_device_$step.json').writeAsStringSync(jsonEncode({
      'terminalId': terminalId, 'sales': out}));
  },
      timeout: Timeout.none,
      // Harness, not a regression test: runs only with PHONE_HOST=1 (same
      // opt-in as serve_phone_test.dart / resume_pos_test.dart).
      skip: Platform.environment['PHONE_HOST'] != '1' ? 'PHONE_HOST!=1' : false);
}
