// Quick-sale report item 4 — ONE barcode resolver for lookup AND uniqueness.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/barcode_resolver.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  late AppDatabase db;

  Future<int> prod(String code,
          {String? barcode, bool active = true, DateTime? deletedAt}) =>
      db.into(db.products).insert(ProductsCompanion.insert(
            code: code,
            name: 'صنف $code',
            barcode: Value(barcode),
            isActive: Value(active),
            deletedAt: Value(deletedAt),
            globalId: Value('gid-$code'),
          ));

  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  test('primary barcode: found by lookup and flagged by uniqueness', () async {
    final id = await prod('A', barcode: '6281000000012');
    expect((await db.getProductByBarcode('6281000000012'))!.id, id);
    expect(await db.barcodeExists('6281000000012'), isTrue);
    expect(await db.barcodeExists('6281000000012', excludeProductId: id),
        isFalse);
  });

  test('Arabic-Indic digits and scanner whitespace resolve to the same item',
      () async {
    final id = await prod('A', barcode: '12345678');
    expect((await db.getProductByBarcode('١٢٣٤٥٦٧٨'))!.id, id);
    expect((await db.getProductByBarcode(' 12345678\r\n'))!.id, id);
    expect(await db.barcodeExists('١٢٣٤٥٦٧٨'), isTrue);
  });

  test('legacy row stored with Arabic digits is still found', () async {
    final id = await prod('A', barcode: '١٢٣٤٥٦٧٨');
    expect((await db.getProductByBarcode('12345678'))!.id, id);
  });

  test('UPC-A (12) and EAN-13 with leading zero are the same code', () async {
    final id = await prod('A', barcode: '012345678905');
    expect((await db.getProductByBarcode('0012345678905'))!.id, id);
    expect(await db.barcodeExists('0012345678905'), isTrue);
  });

  test('alternate barcode is found and conflicts', () async {
    final id = await prod('A');
    await db.insertProductBarcode(id, '999111');
    expect((await db.getProductByBarcode('999111'))!.id, id);
    expect(await db.barcodeExists('999111'), isTrue);
  });

  test('unit barcode is found and conflicts (was missed before)', () async {
    final id = await prod('A');
    await db.into(db.productUnits).insert(ProductUnitsCompanion.insert(
          productId: id,
          unitName: 'كرتون',
          barcode: const Value('777222'),
          globalId: const Value('gid-unit-a'),
        ));
    expect((await db.getProductByBarcode('777222'))!.id, id);
    expect(await db.barcodeExists('777222'), isTrue);
  });

  test('inactive holder: not sellable, but uniqueness names it', () async {
    final id = await prod('OLD', barcode: '555', active: false);
    expect(await db.getProductByBarcode('555'), isNull);
    expect(await db.barcodeExists('555'), isTrue);
    final msg = await barcodeConflictMessage(db, '555');
    expect(msg, contains('صنف OLD'));
    expect(msg, contains('غير نشط'));
    expect((await db.getProductAnyStatusByBarcode('555'))!.id, id);
  });

  test('soft-deleted holder frees its barcode (DEL-1)', () async {
    final gone =
        await prod('GONE', barcode: '556', deletedAt: DateTime(2026, 1, 1));
    expect(await db.getProductByBarcode('556'), isNull);
    expect(await barcodeConflictMessage(db, '556'), isNull);
    // Still named by the scan diagnostic; a disabled holder outranks it.
    expect((await db.getProductAnyStatusByBarcode('556'))!.id, gone);
    final disabled = await prod('OFF', barcode: '556', active: false);
    expect((await db.getProductAnyStatusByBarcode('556'))!.id, disabled);
  });

  test('live item wins over an inactive duplicate in lookup', () async {
    await prod('OLD', barcode: '600', active: false);
    final live = await prod('NEW', barcode: '600');
    expect((await db.getProductByBarcode('600'))!.id, live);
  });

  test('tombstoned alternate does not hold the barcode', () async {
    final id = await prod('A');
    final bid = await db.insertProductBarcode(id, '888');
    await (db.update(db.productBarcodes)..where((b) => b.id.equals(bid)))
        .write(ProductBarcodesCompanion(deletedAt: Value(DateTime(2026, 1, 1))));
    expect(await db.getProductByBarcode('888'), isNull);
    expect(await db.barcodeExists('888'), isFalse);
  });

  test('free barcode has no conflict message', () async {
    expect(await barcodeConflictMessage(db, '424242'), isNull);
  });
}
