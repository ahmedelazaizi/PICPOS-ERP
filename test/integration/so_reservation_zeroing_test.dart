// قرار الشركة 24/11/2026 (ب-1): تصفير محجوز طلبات البيع القديم مرّةً واحدة على
// المضيف/المستقل فقط (`zeroSalesOrderReservationsOnce`، مستدعاة من الإقلاع المؤجَّل).
// لا يُحذف عمود ولا يُغيَّر مخطط. أرقام بثلاث خانات.
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';

import '../scenarios/scenario_world.dart';

void main() {
  late ScenarioWorld w;

  setUp(() async {
    w = await ScenarioWorld.create();
    // الإقلاع المؤجَّل لـScenarioWorld شغّل التصفير فعلاً على القاعدة الفارغة
    // (فالعلم مضبوط): نُعيد ضبطه لنحاكي قاعدة قديمة لم يمرّ عليها الإصلاح.
    await w.db.setSetting('so_reservation_zeroed_done', 'false');
  });
  tearDown(() => w.dispose());

  Future<({String qty, String reserved})> bal(int product) async {
    final b = await (w.db.select(w.db.inventoryBalances)
          ..where((t) =>
              t.productId.equals(product) &
              t.warehouseId.equals(w.warehouseId)))
        .getSingle();
    return (
      qty: b.quantity.toStringAsFixed(3),
      reserved: b.reservedQuantity.toStringAsFixed(3),
    );
  }

  Future<int> seedReserved(String code) async {
    final p = await w.addProduct(code, cost: 60, stock: 10);
    await w.db.customStatement(
        'update inventory_balances set reserved_quantity = 6 '
        'where product_id = $p');
    expect(await bal(p), (qty: '10.000', reserved: '6.000'));
    return p;
  }

  test('(ح1) محجوز 6.000 وكمية 10.000 ⇒ يصير 0.000 وتبقى الكمية؛ والتشغيل الثاني لا يفعل شيئاً',
      () async {
    final p = await seedReserved('Z1');
    final p2 = await seedReserved('Z2');

    final n = await w.db.zeroSalesOrderReservationsOnce();

    expect(n, 2);
    expect(await bal(p), (qty: '10.000', reserved: '0.000'));
    expect(await bal(p2), (qty: '10.000', reserved: '0.000'));
    expect(await w.db.getSettingValue('so_reservation_zeroed_done'), 'true');

    // محجوزٌ جديد بعد العلم (لا يحدث بعد الإزالة) يدلّ على أن التشغيل الثاني نائم.
    await w.db.customStatement(
        'update inventory_balances set reserved_quantity = 3 '
        'where product_id = $p');
    expect(await w.db.zeroSalesOrderReservationsOnce(), -1);
    expect(await bal(p), (qty: '10.000', reserved: '3.000'),
        reason: 'العلم يمنع التكرار');
  });

  test('(ح2) على عميل أو مرآة لا يعمل ولا يضبط العلم', () async {
    for (final mode in ['client', 'mirror']) {
      final p = await seedReserved('Z_$mode');
      await w.db.setSetting('network_mode', mode);

      expect(await w.db.zeroSalesOrderReservationsOnce(), -1);

      expect(await bal(p), (qty: '10.000', reserved: '6.000'),
          reason: '$mode: المضيف يصفّر والمزامنة تصل');
      expect(await w.db.getSettingValue('so_reservation_zeroed_done'), 'false');
    }
  });

  test('(ح3) يصفّر مرآة location_stock أيضاً إن وُجدت ويبقى quantity', () async {
    final p = await seedReserved('Z3');
    await w.db.customStatement(
        "insert into warehouse_locations (warehouse_id, bin_code, barcode, is_default) "
        "values (${w.warehouseId}, 'ZBIN', 'ZBIN', 1)");
    final loc = (await w.db
            .customSelect("select id from warehouse_locations where bin_code = 'ZBIN'")
            .getSingle())
        .data['id'];
    await w.db.customStatement(
        'insert into location_stock (product_id, warehouse_id, location_id, '
        'quantity, reserved_quantity) '
        'values ($p, ${w.warehouseId}, $loc, 10, 6)');

    await w.db.zeroSalesOrderReservationsOnce();

    final row = (await w.db
            .customSelect('select quantity q, reserved_quantity r '
                'from location_stock where product_id = $p and location_id = $loc')
            .getSingle())
        .data;
    expect((row['q'] as num).toStringAsFixed(3), '10.000');
    expect((row['r'] as num).toStringAsFixed(3), '0.000');
  });

  test('(ح4) الإقلاع المؤجَّل يستدعي التصفير (بنيوي)', () {
    final src = File('lib/data/database/database_startup.dart')
        .readAsStringSync();
    final i = src.indexOf('Future<void> _scheduleDeferredTasks()');
    expect(i, greaterThan(0));
    final body = src.substring(i, src.indexOf('Future<void> _runFinancialIntegrityChecks'));
    expect(body.contains('await zeroSalesOrderReservationsOnce();'), isTrue);
  });
}
