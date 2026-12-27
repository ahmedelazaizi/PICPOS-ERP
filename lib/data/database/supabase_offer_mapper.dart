import 'database.dart' if (dart.library.html) 'database_stub.dart';

/// صف `offers` السحابي ← [Offer]. نُقل من `supabase_database.dart` (سقف حجم
/// الملف)؛ العمود الغائب عن السحابة يأخذ افتراضي Drift.
Offer offerFromSupabase(Map<String, dynamic> data) {
  return Offer(
    id: data['id'] as int,
    name: data['name'] as String,
    offerPrice: (data['offer_price'] as num).toDouble(),
    isActive: data['is_active'] as bool? ?? true,
    startDate: data['start_date'] != null
        ? DateTime.parse(data['start_date'] as String)
        : null,
    endDate: data['end_date'] != null
        ? DateTime.parse(data['end_date'] as String)
        : null,
    createdAt: DateTime.parse(data['created_at'] as String),
    offerType: (data['offer_type'] as String?) ?? 'bundle',
    currentUses: (data['current_uses'] as int?) ?? 0,
    discountValue: (data['discount_value'] as num?)?.toDouble(),
    buyQuantity: data['buy_quantity'] as int?,
    getQuantity: data['get_quantity'] as int?,
    minQuantity: data['min_quantity'] as int?,
    maxUses: data['max_uses'] as int?,
    timeStart: data['time_start'] as String?,
    timeEnd: data['time_end'] as String?,
    categoryId: data['category_id'] as int?,
    isGlobal: data['is_global'] as bool? ?? true,
    branchIds: data['branch_ids'] as String?,
    barcode: data['barcode'] as String?,
    priority: (data['priority'] as int?) ?? 0, // v203
  );
}
