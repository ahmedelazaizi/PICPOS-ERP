import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/data/repositories/branch_repository_impl.dart';
import 'package:picpos_erp/data/repositories/drift_product_repository.dart';
import 'package:picpos_erp/data/repositories/parties_repository_impl.dart';
import 'package:picpos_erp/data/services/excel_service.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/csv_import_export_service.dart' as csv;

import '../unit/xlsx_defect_fixture.dart';
import 'reference_excel_service.dart' as legacy_excel;
import 'reference_csv_import_service.dart' as legacy_csv;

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
    PlatformFile(name: 'products.xlsx', size: bytes.length, bytes: bytes),
  ]);
}

class _Counter extends QueryInterceptor {
  int selects = 0, writes = 0, custom = 0, calls = 0, batches = 0;
  void reset() {
    selects = writes = custom = calls = batches = 0;
  }

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    custom++;
    calls++;
    return super.runCustom(executor, statement, args);
  }

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    writes++;
    calls++;
    return super.runDelete(executor, statement, args);
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    selects++;
    calls++;
    return super.runSelect(executor, statement, args);
  }

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    writes++;
    calls++;
    return super.runInsert(executor, statement, args);
  }

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    writes++;
    calls++;
    return super.runUpdate(executor, statement, args);
  }

  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) {
    writes += statements.arguments.length;
    calls++;
    batches++;
    return super.runBatched(executor, statements);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    '7000 product real import benchmark',
    () async {
      const count = 7000;
      const phase = String.fromEnvironment(
        'IMPORT_BENCH_PHASE',
        defaultValue: 'after',
      );
      final report = <String>[];
      final originalPicker = FilePickerPlatform.instance;
      const selectedFormat = String.fromEnvironment('IMPORT_BENCH_FORMAT');
      const output = String.fromEnvironment('IMPORT_BENCH_OUTPUT');
      for (final format
          in selectedFormat.isEmpty ? ['xlsx', 'csv'] : [selectedFormat]) {
        final counter = _Counter();
        final db = AppDatabase.withExecutor(
          markTestExecutor(
            NativeDatabase.memory(
              setup: (d) => d.execute('PRAGMA foreign_keys=ON'),
            ).interceptWith(counter),
          ),
        );
        try {
          final repo = DriftProductRepository(db);
          final parties = PartiesRepositoryImpl(db);
          await db.select(db.products).get();
          await pumpEventQueue();
          for (var i = 0; i < 20; i++) {
            await repo.insertProduct(
              ProductsCompanion.insert(
                code: 'P$i',
                name: 'Old $i',
                barcode: Value('OLD$i'),
              ),
            );
          }
          final rows = <List<Object?>>[
            [
              'code',
              'name',
              'barcode',
              'category',
              'cost',
              'price',
              'talabat',
              'careem',
              'ashyae',
              'tax',
              'stock',
            ],
            for (var i = 0; i < count; i++)
              [
                'P$i',
                'Product $i',
                '629${i.toString().padLeft(10, '0')}',
                'Category ${i % 8}',
                2.5,
                5.0,
                0,
                0,
                0,
                16,
                0,
              ],
          ];
          final bytes = buildXlsx(rows);
          final csvRows = [
            for (var i = 0; i < count; i++)
              [
                'P$i',
                'Product $i',
                '629${i.toString().padLeft(10, '0')}',
                '5',
                '2.5',
                '0',
                '0',
                if (i % 10 == 0) 'Box' else '',
                '12',
              ],
          ];
          final destination = Directory(
            output.isEmpty
                ? '${Directory.systemTemp.path}/picpos-import-benchmark'
                : output,
          );
          destination.createSync(recursive: true);
          File(
            '${destination.path}/products_7000.xlsx',
          ).writeAsBytesSync(bytes);
          File('${destination.path}/products_7000.csv').writeAsStringSync(
            [
              'code,name,barcode,price,cost,stock,minStock,unit,factor',
              ...csvRows.map((r) => r.join(',')),
            ].join('\n'),
          );
          counter.reset();
          final timer = Stopwatch()..start();
          final progressEvents = <ProductImportProgress>[];
          var completionInsideTransaction = false;
          void reportProgress(ProductImportProgress progress) {
            progressEvents.add(progress);
            if (progress.processed == progress.total) {
              completionInsideTransaction |= db.isInTransaction;
            }
          }

          if (format == 'xlsx') {
            FilePickerPlatform.instance = _Picker(bytes);
            final result = phase == 'before'
                ? await legacy_excel.ReferenceExcelService(
                    repo,
                    parties,
                    BranchRepositoryImpl(db),
                    _Purchases(),
                  ).importProducts()
                : await ExcelService(
                    repo,
                    parties,
                    BranchRepositoryImpl(db),
                    _Purchases(),
                  ).importProductsFromBytes(bytes, onProgress: reportProgress);
            expect(result.imported, count - 20, reason: result.message);
            expect(result.updated, 20, reason: result.message);
            expect(result.errors, 0, reason: result.message);
          } else {
            final mapping = {
              'code': 0,
              'name': 1,
              'barcode': 2,
              'salePrice': 3,
              'costPrice': 4,
              'currentStock': 5,
              'minStock': 6,
              'unit1Name': 7,
              'unit1Factor': 8,
            };
            final successes = phase == 'before'
                ? (await legacy_csv.ReferenceCsvImportExportService(
                        repo,
                        parties,
                        db,
                      ).importProducts(
                        legacy_csv.CsvParseResult(headers: [], rows: csvRows),
                        mapping,
                      ))
                      .success
                : (await csv.CsvImportExportService(
                        repo,
                        parties,
                        db,
                      ).importProducts(
                        csv.CsvParseResult(headers: [], rows: csvRows),
                        mapping,
                        onProgress: reportProgress,
                      ))
                      .success;
            expect(successes, count);
          }
          timer.stop();
          final line =
              '$format rows=$count wall_ms=${timer.elapsedMilliseconds} '
              'selects=${counter.selects} writes=${counter.writes} custom=${counter.custom} '
              'executor_calls=${counter.calls} batches=${counter.batches} '
              'statements_per_row=${(counter.selects + counter.writes + counter.custom) / count}';
          if (phase != 'before') {
            expect(
              counter.calls,
              lessThan(5 * count ~/ 100 + 100),
              reason: 'No per-row lookups or executor round trips',
            );
            expect(timer.elapsed, lessThan(const Duration(seconds: 30)));
            expect(progressEvents.length, lessThanOrEqualTo(count ~/ 100 + 2));
            expect(progressEvents.last.processed, count);
            expect(progressEvents.last.errors, 0);
            expect(completionInsideTransaction, isFalse);
          }
          report.add(line);
          // ignore: avoid_print
          print(line);
          final products = await (db.select(
            db.products,
          )..orderBy([(p) => OrderingTerm.asc(p.id)])).get();
          final snapshot = [
            for (final p in products)
              {
                'code': p.code,
                'name': p.name,
                'barcode': p.barcode,
                'categoryId': p.categoryId,
                'cost': p.costPrice,
                'price': p.salePrice,
                'stock': p.currentStock,
                'tax': p.taxRate,
                'searchName': p.searchName,
              },
          ];
          final golden = File('${destination.path}/golden_$format.json');
          if (phase == 'before') {
            golden.writeAsStringSync(jsonEncode(snapshot));
          } else if (golden.existsSync()) {
            expect(snapshot, jsonDecode(golden.readAsStringSync()));
          }
        } finally {
          await db.close();
          FilePickerPlatform.instance = originalPicker;
        }
      }
      File(
        '${output.isEmpty ? '${Directory.systemTemp.path}/picpos-import-benchmark' : output}/bench_$phase.txt',
      ).writeAsStringSync(report.join('\n'));
    },
    timeout: const Timeout(Duration(minutes: 45)),
  );
}
