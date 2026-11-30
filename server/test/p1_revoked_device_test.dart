@Tags(['postgres'])
library;

// P-1/3 (قرار الإدارة rd 8): جهازٌ أُلغي ربطُه وفيه مستنداتٌ لم تُرسل — السحابةُ
// تقبل **دفعَ** ما أُنشئ قبل الإلغاء (برقمه من عقد الأرقام المُلغى) وتُسجّل ذلك
// للإدارة في سجل المراجعة، وتبقى باقي المسارات 401 device_revoked.
import 'package:picpos_cloud/picpos_cloud.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'support/harness.dart';

const _uuid = Uuid();

void main() {
  late Harness h;
  setUp(() async => h = await Harness.start());
  tearDown(() async => h.stop());

  Map<String, Object?> invoice(String number) => {
        'kind': 'sales_invoice',
        'globalId': _uuid.v4(),
        'number': number,
        'date': '2026-05-01T10:00:00.000Z',
        'customerGlobalId': Demo.cust2Gid,
        'lines': [
          {'productGlobalId': Demo.prodWaterGid, 'quantity': 2, 'unitPrice': 2.5},
        ],
        'paid': 0,
      };

  test('revoked device: push of 3 pre-revocation invoices is accepted and audited; '
      'bootstrap/pull/login/rotate stay 401 device_revoked', () async {
    final rep = await h.repDevice(Demo.rep1Gid, Demo.rep1Pin);
    final (_, boot) = await h.call('GET', '/mobile/bootstrap', headers: rep.headers);
    final lease = (boot['leases'] as List).firstWhere((l) => l['docType'] == 'sales_invoice');
    final first = lease['nextNumber'] as int;
    final docs = [for (var i = 0; i < 3; i++) invoice('${lease['prefix']}${first + i}')];

    final admin = {'x-admin-key': Harness.adminKey};
    expect((await h.call('POST', '/admin/devices/${rep.deviceId}/revoke', headers: admin)).$1, 200);

    for (final path in ['/mobile/bootstrap', '/mobile/sync/pull?since=0']) {
      final (st, b) = await h.call('GET', path, headers: rep.headers);
      expect((st, b['error']), (401, 'device_revoked'), reason: path);
    }
    final (rs, rb) = await h.call('POST', '/mobile/token/rotate', headers: rep.headers);
    expect((rs, rb['error']), (401, 'device_revoked'));

    final (st, b) = await h.call('POST', '/mobile/sync/push', headers: rep.headers, body: {'documents': docs});
    expect(st, 200, reason: '$b');
    final results = (b['results'] as List).cast<Map<String, dynamic>>();
    expect(results.map((r) => r['status']).toList(), ['accepted', 'accepted', 'accepted'], reason: '$results');

    final invoices = await h.db.query('SELECT count(*) FROM sales_invoices');
    expect(invoices.first[0], 3);
    final audit = await h.db.query("SELECT detail FROM audit_log WHERE action='revoked_device_push'");
    expect(audit.single[0], 'accepted=3 of 3');
    final leases = await h.db.query('SELECT DISTINCT status FROM device_number_leases');
    expect(leases.single[0], 'revoked', reason: 'العقد يبقى مُلغى لا يعود فعّالاً');
  });
}
