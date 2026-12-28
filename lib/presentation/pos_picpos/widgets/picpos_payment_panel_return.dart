part of 'picpos_payment_panel.dart';

/// رقمٌ ماليٌّ بمنازل العملة وبلا رمزها (الرمزُ يُكتب بجواره أصغر).
String _money(double value) => NumberFormat.decimalPatternDigits(
  locale: 'en',
  decimalDigits: AppConstants.decimalPlaces,
).format(value);

// الصافي بإشارته (بيع − مرتجع بلا فاتورة): السالبُ = نقدٌ يُردّ.
String _paymentPanelTotal(CartState cart, PosReturnMode? returnMode) =>
    returnMode == null
    ? _money(cart.signedTotal)
    : returnMode.refundTotal.toStringAsFixed(3);

String _paymentCheckoutLabel(PosReturnMode? returnMode) => returnMode == null
    ? tr('متابعة الدفع')
    : tr('استرداد {p0}', {'p0': returnMode.refundTotal.toStringAsFixed(3)});
