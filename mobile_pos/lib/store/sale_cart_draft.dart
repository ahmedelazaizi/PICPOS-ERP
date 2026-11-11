import 'dart:convert';

import 'pos_holds_store.dart';

/// The cart of the sale screen, mirrored to the encrypted local store after
/// every change so an app kill, a sign-in prompt or a tab/route change never
/// loses it. One draft per device + cashier + branch.
class SaleCartDraft {
  SaleCartDraft(this._holds);
  final PosHoldsStore _holds;

  static String key({
    required String deviceId,
    required int ownerUserId,
    required int branchId,
  }) => 'pos.cart.draft:$deviceId:$ownerUserId:$branchId';

  Future<void> save(String key, List<Map<String, Object?>> lines) async {
    if (lines.isEmpty) return clear(key);
    await _holds.store.setKv(key, jsonEncode({'v': 1, 'lines': lines}));
  }

  Future<List<Map<String, Object?>>> load(String key) async {
    final raw = await _holds.store.getKv(key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['lines'] is! List) return const [];
      return [
        for (final line in decoded['lines'] as List)
          if (line is Map && line['productId'] is num)
            {...line.cast<String, Object?>(), 'productId': (line['productId'] as num).toInt()},
      ];
    } on FormatException {
      return const [];
    }
  }

  Future<void> clear(String key) => _holds.store.setKv(key, '');
}
