// ج2-01 / م-ح-47 (أ) — الاستيراد الجماعي: فشلُ الرصيد الافتتاحي لصفٍّ (تكلفة
// صفرية تحت «منع» أو حساب غير مربوط) يُسجَّل على الصف برسالة واضحة دون إسقاط
// بقية الصفوف (نمط URG-1)، ولا يُحفظ رصيد مخزني بلا قيده.
import 'dart:typed_data';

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
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';

import 'xlsx_defect_fixture.dart';

class _FakePurchases extends Fake implements PurchasesRepository {}

class _FakePicker extends FilePickerPlatform {
  _FakePicker(this.bytes);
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
  }) async =>
      FilePickerResult([
        PlatformFile(name: 'products.xlsx', size: bytes.length, bytes: bytes),
      ]);
}

const _header = [
  'كود الصنف', 'اسم الصنف', 'الباركود', 'التصنيف', 'سعر التكلفة',
  'سعر البيع', 'سعر طلبات', 'سعر كريم', 'سعر أشياء', 'نسبة الضريبة %',
  'الرصيد الافتتاحي', 'الحد الأدنى', 'يتتبع الصلاحية', 'أيام الصلاحية',
  'تنبيه قبل', 'نوع الميزان', 'سعر الوحدة', 'رقم PLU', 'السماح بالبيع بالسالب',
];

List<Object?> _row(String code, String name, String wh,
        {required double cost, int open = 0}) =>
    [code, name, null, 'عام', cost, 5, 0, 0, 0, 0, open, 0, 'لا', 0, 30, 'عدد',
      0, 0, 'لا', '', wh];

void main() {
  late AppDatabase db;
  late ExcelService service;
  late FilePickerPlatform previous;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    previous = FilePickerPlatform.instance;
    service = ExcelService(
      DriftProductRepository(db),
      PartiesRepositoryImpl(db),
      BranchRepositoryImpl(db),
      _FakePurchases(),
      inventoryRepo: InventoryRepositoryImpl(db),
    );
  });

  tearDown(() async {
    FilePickerPlatform.instance = previous;
    await db.close();
  });

  Future<ImportResult> importRows(List<List<Object?>> rows) {
    FilePickerPlatform.instance = _FakePicker(buildXlsx(rows));
    return service.importProducts();
  }

  Future<int> count(String table) async =>
      (await db.customSelect('SELECT COUNT(*) AS c FROM $table').getSingle())
          .read<int>('c');

  test('صف بتكلفة صفرية ورصيد افتتاحي تحت «منع» يُسجَّل خطأً والبقية تمرّ بقيودها',
      () async {
    final wh = (await db.select(db.warehouses).get()).first.name;
    final r = await importRows([
      _header,
      _row('OK1', 'سليم 1', wh, cost: 2, open: 4),
      _row('ZERO1', 'صفري التكلفة', wh, cost: 0, open: 5),
      _row('OK2', 'سليم 2', wh, cost: 3, open: 6),
    ]);
    expect(r.errors, 1, reason: r.message);
    expect(r.rowErrors, hasLength(1));
    expect(r.rowErrors.single.reason, contains('تكلفته صفرية'));
    expect(r.rowErrors.single.row, 3);
    // السليمان لهما حركة وقيد؛ الصفري لا رصيد له ولا قيد.
    expect(await count('journal_entries'), 2);
    expect(await count('stock_movements'), 2);
    final zero = await (db.select(db.products)
          ..where((p) => p.code.equals('ZERO1')))
        .getSingle();
    expect(zero.currentStock, 0);
  });

  test('غياب «الأرصدة الافتتاحية» يسجَّل على كل صف ذي رصيد دون سقوط الصف بلا رصيد',
      () async {
    await db.customStatement(
        "DELETE FROM account_mappings WHERE purpose = 'opening_equity'");
    await db.customStatement("DELETE FROM accounts WHERE code = '318'");
    final wh = (await db.select(db.warehouses).get()).first.name;
    final r = await importRows([
      _header,
      _row('A1', 'برصيد 1', wh, cost: 2, open: 4),
      _row('A2', 'بلا رصيد', wh, cost: 2),
      _row('A3', 'برصيد 2', wh, cost: 2, open: 1),
    ]);
    expect(r.errors, 2, reason: r.message);
    for (final e in r.rowErrors) {
      expect(e.reason, contains('الأرصدة الافتتاحية'));
    }
    expect(await count('stock_movements'), 0);
    expect(await count('journal_entries'), 0);
  });
}