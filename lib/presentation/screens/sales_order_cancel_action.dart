// إلغاء طلب البيع من الشاشة القديمة: حوار سبب إلزامي (قائم) ثم تمرير السبب (P3-ج2).
import 'package:flutter/widgets.dart';

import '../../core/i18n/tr.dart';
import '../../domain/repositories/i_sales_orders_repository.dart';
import '../sales_orders_picpos/picpos_doc_dialogs.dart';

/// يعرض حوار السبب؛ التراجعُ = لا إلغاء. يعيد `true` إن أُلغي.
Future<bool> cancelSalesOrderWithReason(
    BuildContext context, ISalesOrdersRepository repo, int orderId) async {
  final reason =
      await showPicPosCancelDialog(context, title: tr('إلغاء طلب البيع'));
  if (reason == null) return false;
  await repo.updateSalesOrderStatus(orderId, 'cancelled', reason: reason);
  return true;
}
