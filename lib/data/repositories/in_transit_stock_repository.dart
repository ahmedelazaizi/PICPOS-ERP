// «قيد الطريق» لكلّ صنف: كمّياتُ تحويلاتٍ خرجت من المستودع المصدر ولم تُستلَم.
//
// المصدر: مستندات `wh_mobile_docs` (kind='transfer') — التحويلُ المرحليُّ
// (`WhTransferService`): عند **الإرسال** تُخصم الكميةُ من المصدر ويُقيَّد
// `goods_in_transit`، وتبقى قيدَ الطريق حتى **الاستلام**.
//   • `in_transit`     ⇒ كلُّ كمية السطر (`qty_base`) قيدَ الطريق.
//   • `received_short` ⇒ الناقصُ فقط (`extra_json.short`) يبقى قيدَ الطريق
//                         حتى التسوية (`resolve` ⇒ closed).
//   • غيرُ ذلك (طلب/معتمد/مستلَم/مغلق/مرفوض/ملغى) ⇒ لا شيء.
//
// استعلامٌ واحدٌ مجمَّعٌ (لا N+1)؛ والجمعُ في Dart لأنّ `json_extract` غيرُ
// متاحٍ في PostgreSQL. قراءةٌ فقط.
import 'dart:convert';

import 'package:drift/drift.dart';

import '../database/database.dart';
import '../database/wh_mobile_docs_schema.dart';

/// `productId → الكمية قيدَ الطريق` من [warehouseId] (المصدر). `null` = كلُّ
/// المستودعات المصدر.
Future<Map<int, double>> loadInTransitByProduct(
  AppDatabase db, {
  int? warehouseId,
}) async {
  await db.ensureWhMobileDocsSchema();
  final rows = await db
      .customSelect(
        'SELECT l.product_id AS product_id, l.qty_base AS qty_base, '
        'l.extra_json AS extra_json, d.state AS state '
        'FROM wh_mobile_doc_lines l '
        'JOIN wh_mobile_docs d ON d.id = l.doc_id '
        "WHERE d.kind = 'transfer' "
        "AND d.state IN ('in_transit', 'received_short')"
        '${warehouseId == null ? '' : ' AND d.warehouse_id = ?'}',
        variables: [if (warehouseId != null) Variable<int>(warehouseId)],
      )
      .get();
  final out = <int, double>{};
  for (final r in rows) {
    final productId = (r.data['product_id'] as num).toInt();
    final state = r.data['state'] as String;
    double qty;
    if (state == 'in_transit') {
      qty = (r.data['qty_base'] as num).toDouble();
    } else {
      qty = 0;
      final raw = r.data['extra_json'] as String?;
      if (raw != null && raw.isNotEmpty) {
        final extra = jsonDecode(raw);
        if (extra is Map && extra['short'] is num) {
          qty = (extra['short'] as num).toDouble();
        }
      }
    }
    if (qty > 1e-9) out[productId] = (out[productId] ?? 0) + qty;
  }
  return out;
}
