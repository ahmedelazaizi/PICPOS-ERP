import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/models/sales_order_display_status.dart';
import '../picpos_shell/picpos_surface.dart';

const _kKnownSalesOrderStatuses = {
  'draft',
  'sent',
  'confirmed',
  'delivered',
  'cancelled',
};

/// شارةُ حالة طلب البيع في القائمة القديمة: (النص، اللون، الأيقونة).
///
/// P3-ج3: التسمية من الدالة النقيّة الواحدة [salesOrderDisplayStatus]؛ الملغى
/// الذي فُوتر بعضُه «مفوتر جزئياً» والمعتمدُ المفوترُ جزئياً «محوَّل جزئياً»،
/// وكلاهما بلونِ/أيقونة «محوَّل جزئياً» (= أخضر/علامة صح، كالمؤكد). (بلا switch:
/// `tr` ممنوعة تحته.)
(String, Color, IconData) salesOrderStatusInfo(
    BuildContext context, String status, bool hasInvoicedQty) {
  if (!_kKnownSalesOrderStatuses.contains(status)) {
    return ('غير معروف', context.picposMuted, PhosphorIconsBold.question);
  }
  final k = salesOrderDisplayStatus(status, hasInvoicedQty);
  const partial = SalesOrderDisplayStatus.partiallyConverted;
  if (k == partial) {
    return (tr('محوَّل جزئياً'), AppColors.success, PhosphorIconsBold.checkCircle);
  }
  if (k == SalesOrderDisplayStatus.cancelledPartiallyInvoiced) {
    return (tr('مفوتر جزئياً'), AppColors.success, PhosphorIconsBold.checkCircle);
  }
  if (k == SalesOrderDisplayStatus.confirmed) {
    return (tr('مؤكد'), AppColors.success, PhosphorIconsBold.checkCircle);
  }
  if (k == SalesOrderDisplayStatus.invoiced) {
    return (tr('مفوتر'), AppColors.primary, PhosphorIconsBold.package);
  }
  if (k == SalesOrderDisplayStatus.cancelled) {
    return (tr('ملغي'), AppColors.error, PhosphorIconsBold.xCircle);
  }
  // draft + sent القديمة (تُعرَض كمسودة).
  return (tr('مسودة'), context.picposMuted, PhosphorIconsBold.pencilSimple);
}
