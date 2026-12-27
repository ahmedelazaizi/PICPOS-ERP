import 'package:flutter/material.dart';

import '../picpos_payment_panel.dart';

/// المجاميع + طرق الدفع + أزرار الأفعال — نسخة PicPos من لوحة UralCash،
/// بتحترم إعدادات إظهار الأزرار والمقاسات في «إعدادات البيع السريع».
///
/// شريط العمليات المنفصل اتشال: «فواتير» و«الدرج» و«خصم» و«العميل» كانوا
/// ظاهرين مرتين — مرة في اللوحة ومرة تحتها. التعليق والفواتير المعلقة انضموا
/// للوحة بدل ما يعيشوا في شريط لوحدهم.
class QsSidePanel extends StatelessWidget {
  final VoidCallback onCheckout;
  final VoidCallback onSave;
  final VoidCallback onLastInvoice;
  final VoidCallback onEditDiscount;
  final VoidCallback onPickCustomer;
  final VoidCallback onPreviousInvoices;
  final VoidCallback onOpenDrawer;
  final VoidCallback onExpense;
  final VoidCallback onHold;
  final VoidCallback onHeldOrders;
  final VoidCallback onQuickReturn;
  final VoidCallback onExchange;

  const QsSidePanel({
    super.key,
    required this.onCheckout,
    required this.onSave,
    required this.onLastInvoice,
    required this.onEditDiscount,
    required this.onPickCustomer,
    required this.onPreviousInvoices,
    required this.onOpenDrawer,
    required this.onExpense,
    required this.onHold,
    required this.onHeldOrders,
    required this.onQuickReturn,
    required this.onExchange,
  });

  @override
  Widget build(BuildContext context) {
    return PicPosPaymentPanel(
      onCheckout: onCheckout,
      onSave: onSave,
      onLastInvoice: onLastInvoice,
      onEditDiscount: onEditDiscount,
      onPickCustomer: onPickCustomer,
      onPreviousInvoices: onPreviousInvoices,
      onOpenDrawer: onOpenDrawer,
      onExpense: onExpense,
      onHold: onHold,
      onHeldOrders: onHeldOrders,
      onQuickReturn: onQuickReturn,
      onExchange: onExchange,
    );
  }
}
