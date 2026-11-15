// QA demo data written through the REAL DB API (same calls the app screens use).
// Nothing here touches the owner's data: it runs against the temp database only.
import 'package:drift/drift.dart' show Value;
import 'package:picpos_erp/data/database/database.dart';

import 'visual_harness.dart';

class QaSeed {
  QaSeed({
    required this.adminId,
    required this.warehouseId,
    required this.coffee,
    required this.tea,
    required this.water,
    required this.customerId,
    required this.supplierId,
  });
  final int adminId;
  final int warehouseId;
  final int coffee; // QA-001  price 3.500 cost 2.000
  final int tea; // QA-002  price 2.250 cost 1.200
  final int water; // QA-003  price 0.500 cost 0.300 (English name)
  final int customerId;
  final int supplierId;

  static const coffeeName = 'قهوة عربية 250غ';
  static const teaName = 'شاي أخضر';
  static const waterName = 'Water 1.5L';
  static const customerName = 'عميل الاختبار المرئي';
  static const supplierName = 'مورد الاختبار المرئي';
}

Future<QaSeed> seedQaData(VisualEnv env) async {
  final db = env.db;
  final adminRow = await db
      .customSelect("SELECT id FROM users WHERE username = 'admin'")
      .getSingle();
  final adminId = adminRow.read<int>('id');
  final wh = (await db.getDefaultWarehouse())!.id;

  Future<int> product(String code, String name, double price, double cost,
      {String? barcode, String? nameEn}) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: code,
      name: name,
      barcode: Value(barcode),
      nameEn: Value(nameEn),
      salePrice: Value(price),
      costPrice: Value(cost),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
      productId: id,
      warehouseId: wh,
      quantity: 100,
      type: 'in',
      unitCost: cost,
      notes: 'رصيد افتتاحي (QA visual)',
    );
    return id;
  }

  final coffee = await product('QA-001', QaSeed.coffeeName, 3.5, 2.0,
      barcode: '6290000000011', nameEn: 'Arabic Coffee 250g');
  final tea = await product('QA-002', QaSeed.teaName, 2.25, 1.2,
      barcode: '6290000000028', nameEn: 'Green Tea');
  final water = await product('QA-003', QaSeed.waterName, 0.5, 0.3,
      barcode: '6290000000035');

  final customerId = await db.insertParty(PartiesCompanion.insert(
      name: QaSeed.customerName, isCustomer: const Value(true)));
  final supplierId = await db.insertParty(PartiesCompanion.insert(
      name: QaSeed.supplierName,
      isCustomer: const Value(false),
      isSupplier: const Value(true)));

  env.log('seeded: admin=$adminId wh=$wh products=$coffee,$tea,$water '
      'customer=$customerId supplier=$supplierId');
  return QaSeed(
    adminId: adminId,
    warehouseId: wh,
    coffee: coffee,
    tea: tea,
    water: water,
    customerId: customerId,
    supplierId: supplierId,
  );
}
