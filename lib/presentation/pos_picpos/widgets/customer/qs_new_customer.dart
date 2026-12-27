import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../pos/widgets/pos_customer_selection_dialog.dart';
import '../picpos_cart_permissions.dart';

/// «عميل جديد» من البيع السريع.
///
/// مؤقّتاً تفتح منتقي العميل الحالي (وفيه زرُّ الإضافة)، بنفس حارس الصلاحية
/// الذي يمرّ به المنتقي. إعادةُ التركيز للماسح على المنادي بعد `await`.
Future<void> showQsNewCustomer(BuildContext context, WidgetRef ref) async {
  if (!await ensureSelectCustomerPermission(ref, context)) return;
  if (!context.mounted) return;
  await PosCustomerSelectionDialog.show(context);
}
