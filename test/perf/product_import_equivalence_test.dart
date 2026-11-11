import 'package:drift/drift.dart';
import 'package:file_picker/file_picker.dart';
// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/branch_repository_impl.dart';
import 'package:picpos_erp/data/repositories/drift_product_repository.dart';
import 'package:picpos_erp/data/repositories/inventory_repository_impl.dart';
import 'package:picpos_erp/data/repositories/parties_repository_impl.dart';
import 'package:picpos_erp/data/services/excel_service.dart';
import 'package:picpos_erp/data/services/xlsx_sanitizer.dart'
    show kMaxXlsxBytes;
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/csv_import_export_service.dart' as csv;

import '../unit/xlsx_defect_fixture.dart';
import 'reference_csv_import_service.dart' as legacy_csv;
import 'reference_excel_service.dart' as legacy_excel;

class _Purchases extends Fake implements PurchasesRepository {}

class _Picker extends FilePickerPlatform {
  _Picker(this.bytes);
  final Uint8List bytes;
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
    bool cancelUploadOnWindowBlur = true,
  }) async => FilePickerResult([
    PlatformFile(name: 'mixed.xlsx', size: bytes.length, bytes: bytes),
  ]);
}

/// Masks run-specific uuids / epoch-millis / ISO timestamps only.
String _mask(String value) => value
    .replaceAll(
      RegExp(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'),
      '<uuid>',
    )
    .replaceAll(RegExp(r'\d{4}-\d\d-\d\d[T ][\d:.]+Z?'), '<ts>')
    .replaceAll(RegExp(r'(?<=-)\d{12,}\b'), '<ms>');

Future<Map<String, Object?>> _snapshot(AppDatabase db) async {
  final snapshot = <String, Object?>{};
  for (final table in [
    'products',
    'product_barcodes',
    'product_units',
    'categories',
    'inventory_balances',
    'stock_movements',
    'journal_entries',
    'journal_entry_lines',
    // Sync stamps / audit rows: bulk writes must leave the same trail.
    'sync_outbox',
    'field_audit_logs',
    'activity_logs',
  ]) {
    final rows = await db
        .customSelect('SELECT * FROM $table ORDER BY id')
        .get();
    snapshot[table] = rows.map((row) {
      // Independent runs mint different UUIDs and timestamps. The JE hash
      // incorporates its precise entry date; compare the financial content.
      final content = Map.of(row.data)
        ..removeWhere(
          (key, _) => {
            'global_id',
            'created_at',
            'updated_at',
            'last_modified_at',
            'entry_date',
            'last_updated',
            'last_attempt_at',
            'timestamp',
          }.contains(key),
        );
      // Strings may embed run-specific uuids / epoch-millis / ISO timestamps
      // (outbox payloads, audit transaction ids): mask only those.
      for (final entry in content.entries.toList()) {
        final value = entry.value;
        if (value is String) {
          content[entry.key] = _mask(value);

        }
      }
      if (table == 'journal_entries' && content['description'] is String) {
        content['description'] = (content['description'] as String).replaceAll(
          RegExp(r'\s*\[HASH:[a-f0-9]{64}\]'),
          '',
        );
      }
      return content;
    }).toList();
  }
  return snapshot;
}

Future<void> _seed(AppDatabase db) async {
  await db.select(db.products).get();
  await pumpEventQueue();
  final repo = DriftProductRepository(db);
  await db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          name: 'Import category',
          isActive: const Value(false),
        ),
      );
  final id = await repo.insertProduct(
    ProductsCompanion.insert(
      code: 'EXIST',
      name: 'Existing',
      barcode: const Value('OLD'),
      salePrice: const Value(4),
      costPrice: const Value(2),
    ),
  );
  await repo.insertProductBarcode(id, 'ALTERNATE');
  await db.insertProductUnit(
    ProductUnitsCompanion.insert(
      productId: id,
      unitName: 'Existing box',
      quantityInBase: const Value(12),
    ),
  );
  await repo.insertProduct(
    ProductsCompanion.insert(
      code: 'INACTIVE',
      name: 'Inactive',
      barcode: const Value('INACTIVE'),
      isActive: const Value(false),
    ),
  );
}

List<Object?> _row(
  String code,
  String name,
  String? barcode,
  String? warehouse, {
  double tax = 16,
  double stock = 0,
  String category = 'Import category',
  Object? cost = 2.5,
  Object? sale = 5,
}) => [
  code,
  name,
  barcode,
  category,
  cost,
  sale,
  0,
  0,
  0,
  tax,
  stock,
  0,
  'لا',
  0,
  30,
  'عدد',
  0,
  0,
  'لا',
  '',
  warehouse,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final rows in <List<List<Object?>>>[[], [['code', 'name']]]) {
    test('an empty workbook (${rows.length} header rows) reports nonnegative progress', () async {
      final db = AppDatabase.forTesting();
      try {
        final progress = <ProductImportProgress>[];
        final result = await ExcelService(DriftProductRepository(db), PartiesRepositoryImpl(db),
            BranchRepositoryImpl(db), _Purchases()).importProductsFromBytes(
                buildXlsx(rows), onProgress: progress.add);
        expect(result.success, isFalse);
        expect(result.errors, 0);
        expect(progress, isNotEmpty);
        expect(progress.every((p) => p.total == 0 && p.processed == 0), isTrue);
      } finally {
        await db.close();
      }
    });
  }
  test(
    'oversized bytes are refused without falling back to the picker',
    () async {
      final previous = FilePickerPlatform.instance;
      final db = AppDatabase.forTesting();
      try {
        FilePickerPlatform.instance = _Picker(
          buildXlsx([
            ['code', 'name'],
            _row('PICKER', 'Must not import', null, null),
          ]),
        );
        final result = await ExcelService(
          DriftProductRepository(db),
          PartiesRepositoryImpl(db),
          BranchRepositoryImpl(db),
          _Purchases(),
        ).importProductsFromBytes(Uint8List(kMaxXlsxBytes + 1));
        expect(result.success, isFalse);
        expect(result.imported, 0);
      } finally {
        FilePickerPlatform.instance = previous;
        await db.close();
      }
    },
  );
  test(
    'a failed batch retries rows and preserves the other valid products',
    () async {
      final db = AppDatabase.forTesting();
      try {
        await _seed(db);
        await db.customStatement(
          "CREATE TRIGGER reject_import_fixture BEFORE INSERT ON products "
          "WHEN NEW.code = 'FAIL' BEGIN SELECT RAISE(ABORT, 'fixture row rejected'); END",
        );
        final result =
            await ExcelService(
              DriftProductRepository(db),
              PartiesRepositoryImpl(db),
              BranchRepositoryImpl(db),
              _Purchases(),
            ).importProductsFromBytes(
              buildXlsx([
                ['code', 'name'],
                _row('GOOD1', 'First valid', null, null),
                _row('FAIL', 'Rejected', null, null),
                _row('GOOD2', 'Last valid', null, null),
              ]),
            );
        expect(result.imported, 2);
        expect(result.errors, 1);
        expect(result.rowErrors.single.row, 3);
        final products = await db.select(db.products).get();
        expect(products.any((p) => p.code == 'FAIL'), isFalse);
        expect(products.where((p) => p.code.startsWith('GOOD')), hasLength(2));
      } finally {
        await db.close();
      }
    },
  );
  for (final format in ['xlsx', 'csv']) {
    test(
      '$format matches frozen HEAD across chunks, duplicates, units and row failures',
      () async {
        final previous = FilePickerPlatform.instance;
        final snapshots = <Map<String, Object?>>[];
        final summaries = <Object?>[];
        try {
          for (final original in [true, false]) {
            final db = AppDatabase.forTesting();
            try {
              await _seed(db);
              await db.customStatement(
                "CREATE TRIGGER reject_equiv_fixture BEFORE INSERT ON products "
                "WHEN NEW.code = 'FAIL' BEGIN SELECT RAISE(ABORT, 'fixture row rejected'); END",
              );
              final repo = DriftProductRepository(db);
              final parties = PartiesRepositoryImpl(db);
              if (format == 'xlsx') {
                final warehouse =
                    (await db.select(db.warehouses).get()).first.name;
                final bytes = buildXlsx([
                  ['code', 'name'],
                  _row('EXIST', 'Updated', 'NEW', warehouse, stock: 7),
                  _row('STOCK', 'Opening', 'STOCK', warehouse, stock: 3),
                  _row('CONFLICT', 'Conflict', 'ALTERNATE', warehouse),
                  _row('TAX', 'Invalid tax', null, warehouse, tax: 37.5),
                  _row('NOWH', 'Missing warehouse', null, null, stock: 2),
                  _row('EMPTY', '', null, null),
                  _row(
                    'PARTIAL',
                    'Saved before stock error',
                    'PARTIAL-BARCODE',
                    null,
                    stock: 2,
                  ),
                  _row(
                    'PARTIAL',
                    'Update partially saved product',
                    'PARTIAL-BARCODE',
                    warehouse,
                  ),
                  _row(
                    'PARTIAL-CONFLICT',
                    'Conflict after partial save',
                    'PARTIAL-BARCODE',
                    warehouse,
                  ),
                  for (var i = 0; i < 510; i++)
                    _row('P$i', 'Product $i', 'B$i', warehouse),
                  _row('P20', 'Updated same file', 'B20', warehouse),
                  _row('INACTIVE', 'Still inactive', 'INACTIVE', warehouse),
                  _row('REUSE', 'Released barcode', 'OLD', warehouse),
                  // Arabic text, Arabic-Indic digits in a text cell, new category.
                  _row('AR1', 'لبن كامل الدسم ١٢٣', '٦٢٩١٢٣', warehouse,
                      category: 'ألبان جديدة', stock: 4, sale: '١٢٫٥', cost: '٧'),
                  // Non-numeric price text, same new category reused.
                  _row('BADNUM', 'Bad number', null, warehouse,
                      category: 'ألبان جديدة', sale: 'abc', cost: 'x'),
                  // Duplicate barcode between two NEW products in one file.
                  _row('DUPA', 'First owner', 'DUP-BC', warehouse, category: 'Cat Z'),
                  _row('DUPB', 'Second owner', 'DUP-BC', warehouse, category: 'Cat Z'),
                  // Rejected by the DB (fixture trigger) — retried per row.
                  _row('FAIL', 'DB rejected', 'FAIL-BC', warehouse),
                  // Barcode of the rejected row must stay free.
                  _row('AFTERFAIL', 'After rejected', 'FAIL-BC', warehouse),
                  // Whitespace / case-only differences of code.
                  _row(' SP ', ' Spaced name ', ' SPB ', warehouse),
                  _row('sp', 'Lower code', null, warehouse),
                ]);
                Future<ImportResult> run() async {
                  if (original) {
                    FilePickerPlatform.instance = _Picker(bytes);
                    return legacy_excel.ReferenceExcelService(
                      repo,
                      parties,
                      BranchRepositoryImpl(db),
                      _Purchases(),
                      inventoryRepo: InventoryRepositoryImpl(db),
                    ).importProducts();
                  }
                  return ExcelService(
                    repo,
                    parties,
                    BranchRepositoryImpl(db),
                    _Purchases(),
                    inventoryRepo: InventoryRepositoryImpl(db),
                  ).importProductsFromBytes(bytes);
                }

                final first = await run();
                final second = await run();
                summaries.add([
                  for (final result in [first, second])
                    {
                      'imported': result.imported,
                      'updated': result.updated,
                      'errors': result.errors,
                      'rowErrors': result.rowErrors
                          .map((e) => _mask(e.toLine()))
                          .toList(),
                    },
                ]);
                expect(first.rowErrors.map((e) => e.row), [
                  4, 5, 6, 8, 10, 527, 528, //
                ]);
                expect(first.rowErrors.last.toLine(), contains('FAIL'));
              } else {
                final rows = [
                  for (var i = 0; i < 520; i++)
                    [
                      'C$i',
                      'CSV ${i ~/ 2}',
                      'CB$i',
                      '5',
                      '2.5',
                      '4',
                      'Box',
                      '12',
                    ],
                  ['BAD', '', '', '0', '0', '0', '', ''],
                  ['NEG', 'Negative', '', '-1', '0', '0', '', ''],
                  ['FAIL', 'DB rejected', 'FB', '1', '1', '0', 'Box', '2'],
                  ['C5', 'Duplicate code', '', '1', '1', '0', '', ''],
                  ['BN', 'Bad numbers', '', 'x', 'y', '', 'Pc', 'z'],
                  ['AR', 'اسم عربي', '٦٢٩', '٣', '٢', '0', 'علبة', '6'],
                  ['EXIST', 'Duplicates a seeded code', '', '1', '1', '0', '', ''],
                ];
                final mapping = {
                  'code': 0,
                  'name': 1,
                  'barcode': 2,
                  'salePrice': 3,
                  'costPrice': 4,
                  'currentStock': 5,
                  'unit1Name': 6,
                  'unit1Factor': 7,
                };
                if (original) {
                  final result =
                      await legacy_csv.ReferenceCsvImportExportService(
                        repo,
                        parties,
                        db,
                      ).importProducts(
                        legacy_csv.CsvParseResult(headers: [], rows: rows),
                        mapping,
                      );
                  summaries.add([result.success, result.failed, result.errors.map(_mask).toList()]);
                } else {
                  final result =
                      await csv.CsvImportExportService(
                        repo,
                        parties,
                        db,
                      ).importProducts(
                        csv.CsvParseResult(headers: [], rows: rows),
                        mapping,
                      );
                  summaries.add([result.success, result.failed, result.errors.map(_mask).toList()]);
                }
              }
              snapshots.add(await _snapshot(db));
            } finally {
              await db.close();
            }
          }
          expect(summaries[1], summaries[0]);
          // Non-vacuous: the compared snapshot really contains the effects.
          final reference = snapshots[0];
          expect((reference['products'] as List).length, greaterThan(500));
          expect((reference['product_units'] as List), format == 'csv' ? isNotEmpty : anything);
          if (format == 'xlsx') {
            expect((reference['stock_movements'] as List), isNotEmpty);
            expect((reference['inventory_balances'] as List), isNotEmpty);
            expect((reference['journal_entries'] as List), isNotEmpty);
            expect((reference['categories'] as List).length, greaterThan(2));
          }
          for (final table in reference.keys) {
            expect(
              (snapshots[1][table] as List).length,
              (reference[table] as List).length,
              reason: 'row count of $table',
            );
          }
          expect(snapshots[1], snapshots[0]);
        } finally {
          FilePickerPlatform.instance = previous;
        }
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
}

