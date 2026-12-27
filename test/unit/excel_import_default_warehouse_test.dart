// WHDEF — الاستيرادُ لصنفٍ جديدٍ بلا «المخزن» يأخذ مخزنَ الإعدادات بدلَ رفض
// الرصيد الافتتاحي؛ والمخزنُ المكتوبُ في الملف يبقى هو الحاكم.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'xlsx_defect_fixture.dart';

const _header = [
  'كود الصنف', 'اسم الصنف', 'الباركود', 'التصنيف', 'سعر التكلفة',
  'سعر البيع', 'سعر طلبات', 'سعر كريم', 'سعر أشياء', 'نسبة الضريبة %',
  'الرصيد الافتتاحي', 'الحد الأدنى', 'يتتبع الصلاحية', 'أيام الصلاحية',
  'تنبيه قبل', 'نوع الميزان', 'سعر الوحدة', 'رقم PLU', 'السماح بالسالب',
  'نوع الصنف', 'المخزن', 'الخيارات', 'الإضافات', 'الموقع',
];

List<Object?> _row(String code, {String wh = ''}) => [
  code, 'صنف $code', null, 'عام', 1.0, 2.0, 0, 0, 0, 16, 5, 0, 'لا', 0, 30,
  'عدد', 0, 0, 'لا', '', wh, '', '', null,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an empty warehouse cell uses the configured warehouse', () async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting();
    final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    final shop = await db
        .insertWarehouse(WarehousesCompanion.insert(name: 'مخزن المحل'));
    final named = await db
        .insertWarehouse(WarehousesCompanion.insert(name: 'مخزن الملف'));
    await container
        .read(settingsRepositoryProvider)
        .saveSetting('pos_default_warehouse_id', '$shop');
    final service = container.read(nativeExcelServiceProvider);

    final r = await service.importProductsFromBytes(buildXlsx(
        [_header, _row('W1'), _row('W2', wh: 'مخزن الملف')]));

    expect(r.errors, 0, reason: r.message);
    for (final (code, warehouse) in [('W1', shop), ('W2', named)]) {
      final product = await (db.select(db.products)
            ..where((p) => p.code.equals(code)))
          .getSingle();
      expect(product.warehouseId, warehouse, reason: code);
      final moves = await (db.select(db.stockMovements)
            ..where((m) => m.productId.equals(product.id)))
          .get();
      expect(moves.map((m) => m.warehouseId), [warehouse], reason: code);
    }
  });
}
