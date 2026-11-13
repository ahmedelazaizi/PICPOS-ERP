// إعادةُ محاولة البيع بموافقة مسؤول حين ترفضه طبقةُ الخدمة بـ`permission_denied`.
//
// نماذجُ الفواتير (A4 …) لا تحرس الخصمَ/السعرَ في الواجهة قبل الحفظ؛ والخدمةُ
// صارت تفرض `pos_discount`/`pos_price_edit` (DEFECT-001/002). فبدل رفضٍ صامتٍ
// لمن يملك مسؤولاً يوافق، يُعرَض حوارُ موافقة المسؤول (نفسُ حوار الكاشير) ثم
// يُعاد الطلبُ — والموافقةُ تصل الخدمةَ عبر `ManagerApprovalLedger`.
import 'package:flutter/widgets.dart';

import '../../core/i18n/tr.dart';
import '../../data/repositories/sale_permission_gate.dart';
import '../../domain/repositories/sales_repository.dart';
import '../widgets/permission_guard.dart';

Future<SaleResult> retrySaleWithManagerApproval(
  BuildContext context,
  SaleResult first,
  Future<SaleResult> Function() resubmit,
) async {
  var result = first;
  // مرّتان كحدٍّ أقصى: خصمٌ ثم سعرٌ، فلا حلقةَ لا نهائية.
  for (var attempt = 0; attempt < 2; attempt++) {
    final code = permissionDeniedCodeOf(result.errorMessage);
    if (code == null || !context.mounted) return result;
    final approved = await requestManagerApproval(
      context,
      actionName: tr('موافقة مسؤول على البيع ({p0})', {'p0': code}),
      permission: code,
    );
    if (!approved) return result;
    result = await resubmit();
  }
  return result;
}
