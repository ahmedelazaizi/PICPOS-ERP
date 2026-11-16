/// Version 1 phone drafts stored total base quantity instead of a unit factor.
/// Only drafts are migrated: queued/signed sales retain their original payload.
Map<String, Object?> saleDraftLine(Map line, Object? version) {
  final restored = {...line.cast<String, Object?>(),
    'productId': (line['productId'] as num).toInt()};
  if (version == 1) {
    final quantity = (line['quantity'] as num).toDouble();
    final baseQuantity = (line['quantityInBase'] as num?)?.toDouble() ?? quantity;
    restored['quantityInBase'] = quantity > 0 ? baseQuantity / quantity : 1.0;
  }
  return restored;
}
