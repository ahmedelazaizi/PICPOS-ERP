// «سندات التحويل» الموحَّدة: التحويلاتُ الفوريّة القديمة (`inventory_bonds`
// type='transfer') تُعرَض بجانب مستندات دورة الموافقة (`wh_mobile_docs`) بنفس
// شكل JSON المكتبيّ — فلا يضيع سندٌ لأنّه أُنشئ بالمسار الآخر (بلاغ المختبِر:
// «سند التحويل لا يظهر ضمن سندات التحويل»).
//
// الحالةُ المُسندة `legacy_done` = «تحويلٌ فوريٌّ منفَّذ»: خرج المخزونُ ودخل
// في الحال، بلا خطوات، ولا أفعالَ متاحة عليه.
import 'package:drift/drift.dart';

import '../../data/database/database.dart';

const kLegacyTransferState = 'legacy_done';

Future<List<Map<String, Object?>>> loadLegacyTransferDocs(
  AppDatabase db, {
  int? warehouseId,
  DateTime? from,
  DateTime? to,
}) async {
  final q = db.select(db.inventoryBonds)
    ..where((b) => b.type.equals('transfer'));
  if (warehouseId != null) {
    q.where((b) =>
        b.warehouseId.equals(warehouseId) | b.toWarehouseId.equals(warehouseId));
  }
  if (from != null) q.where((b) => b.bondDate.isBiggerOrEqualValue(from));
  if (to != null) q.where((b) => b.bondDate.isSmallerThanValue(to));
  q.orderBy([(b) => OrderingTerm.desc(b.bondDate)]);
  final bonds = await q.get();
  final out = <Map<String, Object?>>[];
  for (final b in bonds) {
    final items = await (db.select(db.inventoryBondItems)
          ..where((i) => i.bondId.equals(b.id)))
        .get();
    final lines = <Map<String, Object?>>[];
    for (final i in items) {
      final p = await db.getProductById(i.productId);
      lines.add({
        'lineGlobalId': 'legacy-${b.id}-${i.id}',
        'productId': i.productId,
        'productName': p?.name ?? '#${i.productId}',
        'quantity': i.quantity,
        'received': i.quantity,
        'lots': const [],
      });
    }
    out.add({
      'globalId': 'bond-${b.id}',
      'legacy': true,
      'bondNumber': b.bondNumber,
      'state': kLegacyTransferState,
      'warehouseId': b.warehouseId,
      'toWarehouseId': b.toWarehouseId,
      'fromLocationId': b.fromLocationId,
      'toLocationId': b.toLocationId,
      'createdAt': b.bondDate.millisecondsSinceEpoch,
      'createdBy': b.createdBy,
      'note': b.notes,
      'lines': lines,
    });
  }
  return out;
}
