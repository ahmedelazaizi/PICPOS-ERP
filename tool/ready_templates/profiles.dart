import 'kit.dart';

/// One labelled value of a block (info card or party card). [text] replaces
/// the token's own value with a composed one (`{date}  {time}`).
class Slot {
  const Slot(
    this.token,
    this.label, {
    this.text,
    this.height,
    this.skipCompact = false,
  });

  final String token;
  final String label;
  final String? text;

  /// Box height when the default row height is too small (a wrapped address,
  /// a free-text reason).
  final double? height;

  /// The compact style drops the row.
  final bool skipCompact;
}

/// One row of the totals panel or the payment panel.
class SumRow {
  const SumRow(
    this.token,
    this.label, {
    this.thermal,
    this.narrow,
    this.conditional = false,
    this.prominent = false,
    this.taxOnly = false,
  });

  final String token;
  final String label;

  /// Shorter label on the 80 mm and 58 mm rolls; a missing one falls back to
  /// the wider paper's label.
  final String? thermal;
  final String? narrow;

  /// Shown (and its label) only when the value is above zero.
  final bool conditional;
  final bool prominent;

  /// Only in the tax style, which adds the taxable-amount row.
  final bool taxOnly;

  String labelFor(InvoiceKit kit) {
    if (kit.narrow) return narrow ?? thermal ?? label;
    return kit.thermal ? thermal ?? label : label;
  }
}

/// Company lines under the name that the document's print path fills.
const _allCompanyRows = [
  'company_address',
  'company_phone',
  'company_tax_number',
];

/// What a document type puts into the shared sales-invoice blocks: which
/// tokens the real print path fills for it, with their labels. The geometry
/// stays in the layout files, so every document type keeps the same look.
class DocProfile {
  const DocProfile({
    required this.meta,
    required this.metaThermal,
    required this.metaNarrow,
    required this.partyLabel,
    required this.partyLines,
    required this.partyHalves,
    required this.partyRows,
    required this.partyRowsNarrow,
    required this.summary,
    required this.payments,
    this.partyCondition,
    this.companyRows = _allCompanyRows,
    this.summaryTitle = 'ملخص الفاتورة',
    this.paymentTitle = 'تفاصيل الدفع',
    this.signatures = const [],
    this.footerText,
    this.qr = true,
    this.columns,
    this.columnLabels = const {},
  });

  /// A4 / A5 info card: two columns, three rows.
  final List<Slot> meta;
  final List<Slot> metaThermal;
  final List<Slot> metaNarrow;

  /// Header lines shown under the company name (the English name is always).
  final List<String> companyRows;

  final String partyLabel;

  /// Hides the party block (cash customer); `null` keeps it always.
  final String? partyCondition;

  /// A4 / A5: full-width lines, then a row of up to two half-width ones.
  final List<Slot> partyLines;
  final List<Slot> partyHalves;

  /// 80 mm and 58 mm: single lines under the name.
  final List<Slot> partyRows;
  final List<Slot> partyRowsNarrow;

  final List<SumRow> summary;
  final List<SumRow> payments;
  final String summaryTitle;
  final String paymentTitle;

  /// Printed in place of an empty payment panel.
  final List<String> signatures;

  /// Replaces the sales footer note when set.
  final String? footerText;
  final bool qr;

  /// Item-table columns kept (in the paper's own order); `null` keeps all.
  final List<String>? columns;

  /// Column label overrides: key → (Arabic, English).
  final Map<String, (String, String)> columnLabels;
}

const salesProfile = DocProfile(
  meta: [
    Slot('invoice_number', 'رقم الفاتورة'),
    Slot('date', 'التاريخ'),
    Slot('cashier_name', 'الكاشير'),
    Slot('time', 'الوقت'),
    Slot('sale_type', 'نوع البيع'),
    Slot('payment_method', 'طريقة الدفع'),
  ],
  metaThermal: [
    Slot('invoice_number', 'رقم الفاتورة'),
    Slot('date', 'التاريخ', text: '{date}  {time}'),
    Slot('cashier_name', 'الكاشير'),
    Slot('sale_type', 'نوع البيع'),
    Slot('payment_method', 'طريقة الدفع'),
  ],
  metaNarrow: [
    Slot('invoice_number', 'الفاتورة'),
    Slot('date', 'التاريخ', text: '{date}  {time}'),
    Slot('cashier_name', 'الكاشير', skipCompact: true),
    Slot('payment_method', 'الدفع'),
  ],
  partyLabel: 'العميل',
  partyCondition: 'customer_name != عميل نقدي',
  partyLines: [Slot('customer_address', 'العنوان')],
  partyHalves: [
    Slot('customer_phone', 'هاتف'),
    Slot('customer_tax_number', 'الرقم الضريبي'),
  ],
  partyRows: [
    Slot('customer_phone', 'هاتف'),
    Slot('customer_address', 'العنوان'),
    Slot('customer_tax_number', 'ضريبي'),
  ],
  partyRowsNarrow: [
    Slot('customer_phone', 'هاتف', height: 4.9),
    Slot('customer_tax_number', 'ضريبي', height: 4.9, skipCompact: true),
    Slot('customer_address', 'العنوان', height: 8.4, skipCompact: true),
  ],
  summary: [
    SumRow('subtotal', 'المجموع الفرعي', narrow: 'الفرعي'),
    SumRow('discount', 'الخصم', conditional: true),
    SumRow('taxable_amount', 'الخاضع للضريبة', narrow: 'الخاضع', taxOnly: true),
    SumRow('tax_amount', 'ضريبة المبيعات', narrow: 'الضريبة'),
    SumRow('delivery_fee', 'التوصيل', conditional: true),
    SumRow(
      'total',
      'الإجمالي المستحق',
      thermal: 'الإجمالي',
      narrow: 'الإجمالي',
      prominent: true,
    ),
  ],
  payments: [
    SumRow('cash_paid', 'نقداً', conditional: true),
    SumRow('bank_paid', 'بنك / بطاقة', narrow: 'بنك', conditional: true),
    SumRow('paid_total', 'المدفوع', conditional: true),
    SumRow('remaining', 'المتبقي', conditional: true),
    SumRow('change', 'الباقي للعميل', narrow: 'الباقي', conditional: true),
  ],
);
