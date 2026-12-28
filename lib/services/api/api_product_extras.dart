// ═══════════════════════════════════════════════════════════════════════════
// API PRODUCT EXTRAS — `nameEn`, `brand`, `reorderPoint`
// ═══════════════════════════════════════════════════════════════════════════
//
// Payload contract of the product endpoints (POST/PUT/GET /api/products …):
//
//   nameEn        string | null   English name; blank string == null (clears)
//   brand         string | null   at most [kMaxProductBrandLength] chars
//   reorderPoint  number | null   >= 0 (finite); null/'' clears
//
// Backward compatible: an ABSENT key leaves the stored value untouched; a
// present key (including an explicit null) writes it. Validation failures are
// answered with HTTP 422 `{error, field}` and nothing is written.
//
// Kept out of `api_product_handler.dart` / `api_get_catalog.dart` (file-size
// ratchet): those only call the three helpers below.

import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';

/// Upper bound for `brand` (characters).
const int kMaxProductBrandLength = 100;

/// Keys managed by this module.
const List<String> kProductExtraKeys = ['nameEn', 'brand', 'reorderPoint'];

/// JSON keys for a product row (spread into list/get/lookup payloads).
Map<String, dynamic> productExtrasJson(Product p) => <String, dynamic>{
      'nameEn': p.nameEn,
      'brand': p.brand,
      'reorderPoint': p.reorderPoint,
      'deletedAt': p.deletedAt?.toIso8601String(),
    };

String? _cleanText(Object? v) {
  if (v == null) return null;
  final t = (v as String).trim();
  return t.isEmpty ? null : t;
}

/// Returns `(field, message)` for the first invalid extra key, else null.
({String field, String message})? _firstInvalid(Map<String, dynamic> data) {
  for (final key in const ['nameEn', 'brand']) {
    if (data.containsKey(key) && data[key] != null && data[key] is! String) {
      return (field: key, message: '$key must be a string');
    }
  }
  if (data.containsKey('brand') &&
      (_cleanText(data['brand'])?.length ?? 0) > kMaxProductBrandLength) {
    return (
      field: 'brand',
      message: 'brand must be at most $kMaxProductBrandLength characters',
    );
  }
  if (data.containsKey('reorderPoint')) {
    final raw = data['reorderPoint'];
    if (raw != null && !(raw is String && raw.trim().isEmpty)) {
      final n = raw is num ? raw.toDouble() : double.tryParse('$raw'.trim());
      if (n == null || n.isNaN || n.isInfinite || n < 0) {
        return (
          field: 'reorderPoint',
          message: 'reorderPoint must be a number >= 0',
        );
      }
    }
  }
  return null;
}

/// 422 response when the payload carries an invalid extra field, else null.
Response? rejectInvalidProductExtras(Map<String, dynamic> data) {
  final bad = _firstInvalid(data);
  if (bad == null) return null;
  return Response(
    422,
    body: json.encode({'error': bad.message, 'field': bad.field}),
    headers: {'Content-Type': 'application/json'},
  );
}

/// Writes the extra fields present in [data] to product [id]. No-op when none
/// of the keys is present (backward compatible with older clients).
Future<void> applyProductExtras(
  AppDatabase db,
  int id,
  Map<String, dynamic> data,
) async {
  if (!kProductExtraKeys.any(data.containsKey)) return;
  double? point;
  if (data.containsKey('reorderPoint')) {
    final raw = data['reorderPoint'];
    point = raw == null || (raw is String && raw.trim().isEmpty)
        ? null
        : (raw is num ? raw.toDouble() : double.parse('$raw'.trim()));
  }
  await (db.update(db.products)..where((t) => t.id.equals(id))).write(
    ProductsCompanion(
      nameEn: data.containsKey('nameEn')
          ? Value(_cleanText(data['nameEn']))
          : const Value.absent(),
      brand: data.containsKey('brand')
          ? Value(_cleanText(data['brand']))
          : const Value.absent(),
      reorderPoint: data.containsKey('reorderPoint')
          ? Value(point)
          : const Value.absent(),
      updatedAt: Value(DateTime.now()),
    ),
  );
  db.invalidateProductCache(id);
}
