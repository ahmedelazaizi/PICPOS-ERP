// adjustStock لا يخفّض مهلة الانشغال (60s من connection_io.dart) إلى 5s لبقية
// الجلسة (اتصال sqlite واحد). تحقيق H4: .agents/qa/db_corruption_bulk_invoices.md
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';

import 'qa_world.dart';

void main() {
  test('adjustStock يُبقي busy_timeout=60000 على الاتصال', () async {
    final dir = await Directory.systemTemp.createTemp('busyto_');
    final file = File('${dir.path}${Platform.pathSeparator}app.db');
    final db = AppDatabase.withExecutor(markTestExecutor(
      NativeDatabase.createInBackground(file, setup: (d) {
        d.execute('PRAGMA journal_mode = WAL;');
        d.execute('PRAGMA busy_timeout = 60000;');
      }),
    ));
    addTearDown(() async {
      await db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    Future<int> timeout() async =>
        (await db.customSelect('PRAGMA busy_timeout').getSingle()).data.values.first as int;

    final productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'BT-01',
      name: 'منتج مهلة',
      salePrice: const Value(10.0),
      costPrice: const Value(5.0),
      trackInventory: const Value(true),
    ));
    final warehouseId = (await db.getDefaultWarehouse())!.id;
    expect(await timeout(), 60000, reason: 'قبل أي بيع');

    await db.adjustStock(
        productId: productId, warehouseId: warehouseId, quantity: 5.0, type: 'adjustment');
    expect(await timeout(), 60000, reason: 'بعد adjustStock تبقى مهلة الإنتاج');
  });
}
