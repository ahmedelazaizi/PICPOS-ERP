// P9 — products Excel «الموقع» column (column 24, index 23): import resolves
// the cell as a location CODE inside the row's own warehouse; export appends
// the product's primary location code.
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:excel/excel.dart' as xl;
import 'package:file_picker/file_picker.dart';
// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/file_utils_io.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/data/repositories/branch_repository_impl.dart';
import 'package:picpos_erp/data/repositories/drift_product_repository.dart';
import 'package:picpos_erp/data/repositories/inventory_repository_impl.dart';
import 'package:picpos_erp/data/repositories/parties_repository_impl.dart';
import 'package:picpos_erp/data/services/excel_service.dart';
import 'package:picpos_erp/data/services/product_location_import.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';

import 'xlsx_defect_fixture.dart';

class _FakePurchases extends Fake implements PurchasesRepository {}

class _SavePicker extends FilePickerPlatform {
  _SavePicker(this.path);
  final String path;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async => path;
}

const _header = [
  'كود الصنف', 'اسم الصنف', 'الباركود', 'التصنيف', 'سعر التكلفة',
  'سعر البيع', 'سعر طلبات', 'سعر كريم', 'سعر أشياء', 'نسبة الضريبة %',
  'الرصيد الافتتاحي', 'الحد الأدنى', 'يتتبع الصلاحية', 'أيام الصلاحية',
  'تنبيه قبل', 'نوع الميزان', 'سعر الوحدة', 'رقم PLU', 'السماح بالسالب',
  'نوع الصنف', 'المخزن', 'الخيارات', 'الإضافات', 'الموقع',
];

/// 24 columns: the last one is the location cell.
List<Object?> _row(String code, {String? wh, int open = 0, Object? loc}) => [
  code, 'صنف $code', null, 'عام', 1.0, 2.0, 0, 0, 0, 16, open, 0, 'لا', 0, 30,
  'عدد', 0, 0, 'لا', '', wh, '', '', loc,
];

void main() {
  late AppDatabase db;
  late ExcelService service;
  late String whName;
  late int wh;
  late int wh2;
  late String wh2Name;
  late int locA;
  late int locB;
  late FilePickerPlatform previousPicker;

  setUpAll(() {
    try {
      initFileUtils();
    } catch (_) {/* already initialised by another suite helper */}
  });

  setUp(() async {
    db = AppDatabase.forTesting();
    previousPicker = FilePickerPlatform.instance;
    final w = (await db.getDefaultWarehouse())!;
    wh = w.id;
    whName = w.name;
    wh2Name = 'مستودع ثانٍ';
    wh2 = await db.insertWarehouse(WarehousesCompanion.insert(name: wh2Name));
    locA = await db.saveWarehouseLocation(warehouseId: wh, binCode: 'A-01');
    locB = await db.saveWarehouseLocation(warehouseId: wh, binCode: 'B-02');
    await db.saveWarehouseLocation(warehouseId: wh2, binCode: 'Z-99');
    service = ExcelService(
      DriftProductRepository(db),
      PartiesRepositoryImpl(db),
      BranchRepositoryImpl(db),
      _FakePurchases(),
      inventoryRepo: InventoryRepositoryImpl(db),
      locationLinker: DriftProductLocationLinker(db),
    );
  });

  tearDown(() async {
    FilePickerPlatform.instance = previousPicker;
    await db.close();
  });

  Future<ImportResult> import(List<List<Object?>> rows) =>
      service.importProductsFromBytes(buildXlsx([_header, ...rows]));

  Future<int> productId(String code) async =>
      (await (db.select(db.products)..where((p) => p.code.equals(code)))
              .getSingle())
          .id;

  Future<List<Map<String, dynamic>>> assigned(String code) async =>
      db.productLocations(await productId(code), warehouseId: wh);

  test('a known code links the product to that location as primary', () async {
    final r = await import([_row('K1', wh: whName, loc: 'a-01')]);
    expect(r.imported, 1, reason: r.message);
    expect(r.errors, 0);
    expect(r.warnings, isEmpty);
    final rows = await assigned('K1');
    expect(rows, hasLength(1));
    expect(rows.single['location_id'], locA);
    expect(rows.single['is_primary'], 1);
  });

  test('a known code on an UPDATED product links it too', () async {
    await import([_row('U1', wh: whName)]);
    expect(await assigned('U1'), isEmpty);
    final r = await import([_row('U1', wh: whName, loc: 'B-02')]);
    expect(r.updated, 1, reason: r.message);
    expect((await assigned('U1')).single['location_id'], locB);
  });

  test('re-importing the same file creates no duplicate assignment', () async {
    await import([_row('R1', wh: whName, loc: 'A-01')]);
    await import([_row('R1', wh: whName, loc: 'A-01')]);
    final all = await db.customSelect('SELECT * FROM product_locations').get();
    expect(all, hasLength(1));
  });

  test('opening stock lands in that location when bins are on', () async {
    await db.enableWarehouseBins();
    final r = await import([_row('S1', wh: whName, open: 5, loc: 'A-01')]);
    expect(r.errors, 0, reason: r.rowErrors.map((e) => e.toLine()).join('\n'));
    final id = await productId('S1');
    expect(await db.locationStockQuantity(id, wh, locA), 5);
    expect(r.warnings, isEmpty);
  });

  test('opening stock is not placed twice on a re-import', () async {
    await db.enableWarehouseBins();
    await import([_row('S2', wh: whName, open: 5, loc: 'A-01')]);
    await import([_row('S2', wh: whName, open: 5, loc: 'A-01')]);
    expect(await db.locationStockQuantity(await productId('S2'), wh, locA), 5);
  });

  test('an unknown location is a WARNING: the row is still imported', () async {
    final r = await import([
      _row('W1', wh: whName, loc: 'NOPE-1'),
      _row('W2', wh: whName, loc: 'A-01'),
    ]);
    expect(r.errors, 0);
    expect(r.imported, 2);
    expect(r.rowErrors, isEmpty);
    expect(r.warnings, hasLength(1));
    final w = r.warnings.single;
    expect(w.row, 2);
    expect(w.code, 'W1');
    expect(w.message, contains('NOPE-1'));
    expect(w.message, contains(whName));
    expect(await assigned('W1'), isEmpty); // «بدون موقع»
    expect(await assigned('W2'), hasLength(1));
    expect(r.message, contains('تنبيه'));
  });

  test('a location of ANOTHER warehouse counts as unknown', () async {
    final r = await import([_row('X1', wh: whName, loc: 'Z-99')]);
    expect(r.imported, 1);
    expect(r.warnings, hasLength(1));
    expect(await assigned('X1'), isEmpty);
    // …and resolves in its own warehouse.
    final ok = await import([_row('X2', wh: wh2Name, loc: 'Z-99')]);
    expect(ok.warnings, isEmpty);
    expect((await db.productLocations(await productId('X2'),
            warehouseId: wh2))
        .single['bin_code'], 'Z-99');
  });

  test('a location without a warehouse cell warns and imports the row', () async {
    final r = await import([_row('N1', loc: 'A-01')]);
    expect(r.imported, 1);
    expect(r.warnings, hasLength(1));
    expect(r.warnings.single.message, contains('المخزن'));
  });

  test('an empty location cell does nothing (no link, no warning)', () async {
    final r = await import([
      _row('E1', wh: whName, loc: ''),
      _row('E2', wh: whName, loc: '   '),
      _row('E3', wh: whName),
    ]);
    expect(r.imported, 3);
    expect(r.warnings, isEmpty);
    expect(await db.customSelect('SELECT * FROM product_locations').get(),
        isEmpty);
  });

  test('a «بدون موقع» / DEFAULT cell means no location, silently', () async {
    final r = await import([
      _row('D1', wh: whName, loc: 'DEFAULT'),
      _row('D2', wh: whName, loc: 'بدون موقع'),
    ]);
    expect(r.imported, 2);
    expect(r.warnings, isEmpty);
  });

  test('an old 23-column file (no location column) imports as before', () async {
    final old = [
      for (final r in [
        _row('O1', wh: whName, open: 3),
        _row('O2', wh: whName),
      ])
        r.sublist(0, 23),
    ];
    final r = await service.importProductsFromBytes(
      buildXlsx([_header.sublist(0, 23), ...old]),
    );
    expect(r.imported, 2, reason: r.message);
    expect(r.errors, 0);
    expect(r.warnings, isEmpty);
    expect(r.message, isNot(contains('تنبيه')));
    expect(await db.customSelect('SELECT * FROM product_locations').get(),
        isEmpty);
  });

  test('a numeric location cell is read as its code (no ".0")', () async {
    await db.saveWarehouseLocation(warehouseId: wh, binCode: '101');
    final r = await import([_row('M1', wh: whName, loc: 101.0)]);
    expect(r.warnings, isEmpty, reason: r.warnings.map((w) => w.toLine()).join());
    expect((await assigned('M1')).single['bin_code'], '101');
  });

  test('without a linker the column is ignored (legacy wiring)', () async {
    final plain = ExcelService(
      DriftProductRepository(db),
      PartiesRepositoryImpl(db),
      BranchRepositoryImpl(db),
      _FakePurchases(),
    );
    final r = await plain.importProductsFromBytes(
      buildXlsx([_header, _row('L1', wh: whName, loc: 'A-01')]),
    );
    expect(r.imported, 1);
    expect(r.warnings, isEmpty);
    expect(await db.customSelect('SELECT * FROM product_locations').get(),
        isEmpty);
  });

  test('export appends column 24 «الموقع» with the primary location code',
      () async {
    await import([
      _row('T1', wh: whName, loc: 'A-01'),
      _row('T2', wh: whName),
    ]);
    final dir = await Directory.systemTemp.createTemp('loc_export');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}${Platform.pathSeparator}out.xlsx';
    FilePickerPlatform.instance = _SavePicker(path);

    expect(await service.exportProductsTemplate(), isNotNull);

    final book = xl.Excel.decodeBytes(File(path).readAsBytesSync());
    final sheet = book['قائمة المنتجات'];
    final header = sheet.row(0);
    expect(header, hasLength(24));
    expect(header[23]?.value.toString(), 'الموقع');
    final byCode = {
      for (var i = 1; i < sheet.maxRows; i++)
        sheet.row(i)[0]?.value.toString(): sheet.row(i),
    };
    expect(byCode['T1']![23]?.value.toString(), 'A-01');
    expect(byCode['T2']!.length > 23 ? byCode['T2']![23]?.value.toString() : '',
        anyOf('', isNull));
  });

  test('statements stay O(1) per row: one location lookup per warehouse',
      () async {
    final counting = <String>[];
    final db2 = AppDatabase.withExecutor(
      markTestExecutor(NativeDatabase.memory().interceptWith(_Recorder(counting))),
    );
    addTearDown(db2.close);
    final w = (await db2.getDefaultWarehouse())!;
    await db2.saveWarehouseLocation(warehouseId: w.id, binCode: 'A-01');
    final svc = ExcelService(
      DriftProductRepository(db2),
      PartiesRepositoryImpl(db2),
      BranchRepositoryImpl(db2),
      _FakePurchases(),
      locationLinker: DriftProductLocationLinker(db2),
    );
    counting.clear();
    final r = await svc.importProductsFromBytes(buildXlsx([
      _header,
      for (var i = 0; i < 50; i++) _row('B$i', wh: w.name, loc: 'A-01'),
    ]));
    expect(r.imported, 50, reason: r.message);
    expect(r.warnings, isEmpty);
    final lookups = counting
        .where((s) => s.contains('FROM warehouse_locations WHERE warehouse_id'))
        .length;
    expect(lookups, 1);
  });
}

class _Recorder extends QueryInterceptor {
  _Recorder(this.log);
  final List<String> log;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    log.add(statement);
    return super.runSelect(executor, statement, args);
  }
}
