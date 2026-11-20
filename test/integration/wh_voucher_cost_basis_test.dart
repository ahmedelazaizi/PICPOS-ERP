// DEFECT-028: قسيمة الإخراج/التالف من هاتف المستودع تُقيَّد بتكلفة الصنف
// (products.cost_price) لا بمتوسط المستودع، وتُرفض 422 cost_required عند
// zero_cost_policy=block وعدم وجود تكلفة. تمرّ عبر مسار الخادم نفسه (WhHarness).
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/wh_api_harness.dart';

void main() {
  late WhHarness h;

  setUp(() async => h = await WhHarness.create());
  tearDown(() => h.dispose());

  Future<WhReply> create(int user, String type, String qty, int product, {String gid = 'voucher-c001'}) =>
      h.call('POST', '/api/m1/wh/vouchers', user: user, body: {
        'globalId': gid,
        'type': type,
        'warehouseId': h.a1,
        'reason': 'تالف',
        'lines': [
          {'lineGlobalId': 'vline-$gid', 'productId': product, 'quantity': qty},
        ],
      });

  Future<WhReply> approve(String gid) => h.call('POST', '/api/m1/wh/vouchers/$gid/approve', user: h.supervisor);

  test('تالف 2: تكلفة الوحدة 61.250 (cost_price) لا 61.215 (متوسط المستودع) والقيد 122.500', () async {
    final p = await h.product('WAC', cost: 61.25);
    await h.db.adjustStock(productId: p, warehouseId: h.a1, quantity: 10, type: 'purchase', unitCost: 61.25);
    await h.db.customStatement(
        'UPDATE inventory_balances SET average_cost = 61.215 WHERE product_id = $p AND warehouse_id = ${h.a1}');

    expect((await create(h.keeper, 'damage', '2', p)).status, 200);
    final r = await approve('voucher-c001');
    expect(r.status, 200, reason: r.text);

    final mv = await h.db.customSelect(
        "SELECT unit_cost c FROM stock_movements WHERE reference_type = 'wh_voucher'").getSingle();
    expect((mv.data['c'] as num).toStringAsFixed(3), '61.250');
    final je = await h.db.customSelect(
        'SELECT COALESCE(SUM(l.debit),0) d, COALESCE(SUM(l.credit),0) c FROM journal_entry_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id WHERE e.is_deleted = 0')
        .getSingle(); // the damage entry is the only one in this fresh harness DB
    expect((je.data['d'] as num).toStringAsFixed(3), '122.500');
    expect((je.data['c'] as num).toStringAsFixed(3), '122.500');
    expect(await h.stock(p, h.a1), 8);
  });

  test('block بلا أي تكلفة: 422 cost_required، لا تتحرك الكمية وتبقى القسيمة معلّقة', () async {
    final p = await h.product('FREE', cost: 0);
    await h.db.adjustStock(productId: p, warehouseId: h.a1, quantity: 5, type: 'adjustment');
    await h.db.setSetting('zero_cost_policy', 'block');

    expect((await create(h.keeper, 'out', '1', p)).status, 200);
    final r = await approve('voucher-c001');
    expect([r.status, r.error], [422, 'cost_required'], reason: r.text);
    expect(await h.stock(p, h.a1), 5);
    final list = await h.call('GET', '/api/m1/wh/vouchers', user: h.manager);
    expect(list.text, contains('pending'));
    expect(list.text, isNot(contains('approved')));
  });

  test('allow: تُصرف بتكلفة صفر', () async {
    final p = await h.product('FREE2', cost: 0);
    await h.db.adjustStock(productId: p, warehouseId: h.a1, quantity: 5, type: 'adjustment');
    await h.db.setSetting('zero_cost_policy', 'allow');
    expect((await create(h.keeper, 'out', '2', p)).status, 200);
    final r = await approve('voucher-c001');
    expect(r.status, 200, reason: r.text);
    expect(await h.stock(p, h.a1), 3);
  });
}
