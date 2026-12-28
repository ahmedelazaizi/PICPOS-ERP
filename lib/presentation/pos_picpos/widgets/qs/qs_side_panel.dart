import 'package:flutter/material.dart';

import '../picpos_payment_panel.dart';

/// العمودُ الأيسر للبيع السريع — انظر [PicPosPaymentPanel].
///
/// يملأ ارتفاعاً محدوداً: الملخصُ والدفعُ مثبَّتان في أسفله.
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
  final ValueChanged<String> onPayWith;
  final VoidCallback onNewCustomer;
  final VoidCallback onCustomerVoucher;
  final VoidCallback onDialogClosed;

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
    required this.onPayWith,
    required this.onNewCustomer,
    required this.onCustomerVoucher,
    required this.onDialogClosed,
  });

  @override
  Widget build(BuildContext context) => PicPosPaymentPanel(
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
    onPayWith: onPayWith,
    onNewCustomer: onNewCustomer,
    onCustomerVoucher: onCustomerVoucher,
    onDialogClosed: onDialogClosed,
  );
}
