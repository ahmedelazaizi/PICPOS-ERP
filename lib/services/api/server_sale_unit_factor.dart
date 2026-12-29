import '../../data/database/database.dart';

/// DEFECT-076: the unit factor of a sale line comes from the catalogue, never
/// from the client. A named unit uses its `product_units` row. Without a
/// matching name the client value is honoured only when it is a factor the
/// product really has; the old-APK shape (`quantityInBase == quantity` for a
/// base unit) and any unknown value collapse to the base factor 1, and so does
/// every value for a product that has no units at all.
Future<double> serverSaleUnitFactor(
  AppDatabase db,
  int productId,
  Map<String, dynamic> line,
) async {
  final supplied = double.tryParse('${line['quantityInBase']}') ?? 1.0;
  final quantity = double.tryParse('${line['quantity']}');
  final rows = await (db.select(db.productUnits)
        ..where((u) => u.productId.equals(productId)))
      .get();
  final units = rows.where((u) => u.deletedAt == null).toList();
  final name = line['unitName'];
  final selected = units.where((u) => name != null && u.unitName == name);
  if (selected.length == 1) return selected.single.quantityInBase;
  final hasBase = units.isEmpty || units.any((u) => u.quantityInBase == 1);
  if (hasBase && supplied == quantity) return 1.0;
  if (supplied == 1.0 || units.any((u) => u.quantityInBase == supplied)) {
    return supplied;
  }
  // Sold offline by a unit removed since: still this host's own figure.
  final retired = rows.any((u) =>
      u.deletedAt != null &&
      u.unitName == name &&
      u.quantityInBase == supplied);
  return retired ? supplied : 1.0;
}
