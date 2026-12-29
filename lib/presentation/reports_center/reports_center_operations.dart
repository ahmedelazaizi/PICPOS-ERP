import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/i18n/tr.dart';
import '../picpos_shell/picpos_header_actions.dart';
import '../reports_picpos/screens/delivery_report_picpos_screen.dart';
import '../screens/stock_audit_screen.dart';
import 'shell/reports_center_controller.dart';

/// عمليات كان مدخلها الوحيد كتالوج التقارير السابق، وليست تقارير تُعاد: جلسة
/// الجرد، وتسوية شركات التوصيل بسند صرف. تظهر في ترويسة المركز مع تقريرها، فمن
/// لا يفتحه لا يراها؛ والتسوية تبقى محروسة بصلاحيتها داخل شاشتها.
List<PicPosHeaderAction> reportOperationLinks(
  BuildContext context, {
  required ReportsCenterController controller,
}) {
  PicPosHeaderAction action(
          String key, IconData icon, String label, Widget screen) =>
      PicPosHeaderAction(
        buttonKey: Key(key),
        icon: icon,
        label: label,
        priority: 1,
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => screen)),
      );
  return switch (controller.current?.definition.id) {
    'inv_stocktake' => [
        action('report_open_stocktake', PhosphorIconsBold.barcode,
            tr('جلسة الجرد'), const StockAuditScreen()),
      ],
    'cb_delivery' => [
        action('report_open_delivery_settlement', PhosphorIconsBold.handshake,
            tr('تسوية شركات التوصيل'), const DeliveryReportPicposScreen()),
      ],
    _ => const [],
  };
}
