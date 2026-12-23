part of 'analytics_picpos_screen.dart';

List<_MetricDef> get _kMetrics => [
  (
    id: 'sales',
    label: tr('صافي المبيعات'),
    icon: PhosphorIconsBold.currencyCircleDollar,
    tint: AppColors.primary,
    unit: _Unit.money,
    inverse: false
  ),
  (
    id: 'margin',
    label: tr('هامش الربح الإجمالي'),
    icon: PhosphorIconsBold.percent,
    tint: _ok,
    unit: _Unit.percent,
    inverse: false
  ),
  (
    id: 'basket',
    label: tr('متوسط قيمة الفاتورة'),
    icon: PhosphorIconsBold.shoppingCart,
    tint: _purple,
    unit: _Unit.money,
    inverse: false
  ),
  (
    id: 'invoices',
    label: tr('عدد الفواتير'),
    icon: PhosphorIconsBold.receipt,
    tint: _warn,
    unit: _Unit.count,
    inverse: false
  ),
  (
    id: 'expenses',
    label: tr('المصروفات التشغيلية'),
    icon: PhosphorIconsBold.receiptX,
    tint: _err,
    unit: _Unit.money,
    inverse: true
  ),
];
