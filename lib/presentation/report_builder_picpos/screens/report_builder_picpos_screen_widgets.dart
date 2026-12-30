part of 'report_builder_picpos_screen.dart';

/// الكياناتُ السبعةُ — نفسُ الرموز التي يقبلها `sourceEntity` في المحرّك.
Map<String, ({String label, IconData icon, Color tint})> get _kEntities => {
  'products': (
    label: tr('الأصناف'),
    icon: PhosphorIconsBold.package,
    tint: AppColors.primary
  ),
  'sales_invoices': (
    label: tr('فواتير البيع'),
    icon: PhosphorIconsBold.receipt,
    tint: _ok
  ),
  'purchase_invoices': (
    label: tr('فواتير الشراء'),
    icon: PhosphorIconsBold.truck,
    tint: _purple
  ),
  'parties': (
    label: tr('العملاء والموردون'),
    icon: PhosphorIconsBold.usersThree,
    tint: _warn
  ),
  'inventory_balances': (
    label: tr('أرصدة المخازن'),
    icon: PhosphorIconsBold.warehouse,
    tint: AppColors.primary
  ),
  if (editionAllows(EditionFeature.journals)) 'journal_entries': (
    label: tr('القيود المحاسبية'),
    icon: PhosphorIconsBold.bookOpen,
    tint: _idle
  ),
  'employees': (
    label: tr('الموظفون'),
    icon: PhosphorIconsBold.identificationBadge,
    tint: _err
  ),
};
