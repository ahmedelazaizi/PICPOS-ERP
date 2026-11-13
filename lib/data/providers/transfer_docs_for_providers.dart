// سندات التحويل بكلّ حالاتها لمستودعٍ و/أو صنفٍ — لبطاقة المستودع وبطاقة الصنف.
//
// نفسُ مصدر «قائمة التحويلات»: مستندات دورة الموافقة (`wh_mobile_docs`) عبر
// بوّابة المكتب (تعمل في وضع العميل أيضاً) + التحويلات الفوريّة القديمة
// (`legacy_transfer_docs`). لا فلترةَ بالحالة: طلب/معتمد/قيد الطريق/مستلَم/
// استلام جزئي/مغلق/مرفوض/ملغى/فوري.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'desk_transfer_provider.dart';

/// مفتاحُ الاستعلام: مستودعٌ (أيُّ طرف) و/أو صنف.
typedef TransferDocsQuery = ({int? warehouseId, int? productId});

double _qtyOf(Object? v) =>
    v is num ? v.toDouble() : (double.tryParse('$v') ?? 0);

/// كميةُ [productId] في سطور المستند [doc] (0 إن لم يرد).
double transferDocQtyOf(Map<String, Object?> doc, int productId) {
  var sum = 0.0;
  for (final l in (doc['lines'] as List?) ?? const []) {
    if (l is Map && (l['productId'] as num?)?.toInt() == productId) {
      sum += _qtyOf(l['quantity']);
    }
  }
  return sum;
}

final transferDocsForProvider = FutureProvider.autoDispose
    .family<List<Map<String, Object?>>, TransferDocsQuery>((ref, q) async {
      final docs = await ref
          .watch(deskTransferGatewayProvider)
          .list(warehouseId: q.warehouseId);
      final legacy = await ref.watch(legacyTransferDocsProvider)(
        warehouseId: q.warehouseId,
      );
      final all = [...docs, ...legacy];
      final productId = q.productId;
      final out = productId == null
          ? all
          : [
              for (final d in all)
                if (transferDocQtyOf(d, productId) > 0) d,
            ];
      out.sort(
        (a, b) => ((b['createdAt'] as num?) ?? 0).compareTo(
          (a['createdAt'] as num?) ?? 0,
        ),
      );
      return out;
    });
