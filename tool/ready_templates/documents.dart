import 'profiles.dart';
import 'specs.dart';

// The document types added after the sales invoice (catalog revision 3). Each
// one binds to the `(type, category)` pair its real print path asks for
// (`TemplateResolver.documentContexts`, set by `InvoiceGenerator`), whatever
// the paper: the engine sizes the page from the template's paper width, the
// type is only the lookup key.

const _keepColumns = ['index', 'name', 'unit', 'quantity', 'price', 'total'];
const _costLabel = {'price': ('التكلفة', 'Cost')};
const _returnNote = 'يُرجى الاحتفاظ بهذا الإيصال لإثبات الإرجاع.';

const _salesReturnProfile = DocProfile(
  meta: [
    Slot('invoice_number', 'رقم الإيصال'),
    Slot('date', 'التاريخ'),
    Slot('original_invoice_number', 'الفاتورة الأصلية'),
    Slot('time', 'الوقت'),
    Slot('cashier_name', 'الموظف'),
    Slot('payment_method', 'طريقة الاسترداد'),
  ],
  metaThermal: [
    Slot('invoice_number', 'رقم الإيصال'),
    Slot('date', 'التاريخ', text: '{date}  {time}'),
    Slot('original_invoice_number', 'الفاتورة الأصلية'),
    Slot('cashier_name', 'الموظف'),
    Slot('payment_method', 'طريقة الاسترداد'),
  ],
  metaNarrow: [
    Slot('invoice_number', 'الإيصال'),
    Slot('date', 'التاريخ', text: '{date}  {time}'),
    Slot('original_invoice_number', 'الأصلية'),
    Slot('payment_method', 'الطريقة'),
  ],
  companyRows: ['company_address', 'company_phone'],
  partyLabel: 'العميل',
  partyLines: [Slot('notes', 'سبب الإرجاع', height: 11)],
  partyHalves: [],
  partyRows: [Slot('notes', 'السبب', height: 10)],
  partyRowsNarrow: [Slot('notes', 'السبب', height: 8.4)],
  summaryTitle: 'ملخص المرتجع',
  paymentTitle: 'تفاصيل الاسترداد',
  summary: [
    SumRow(
      'total',
      'إجمالي المرتجع',
      thermal: 'الإجمالي',
      narrow: 'الإجمالي',
      prominent: true,
    ),
  ],
  payments: [
    SumRow('cash_paid', 'المسترد نقداً', thermal: 'نقداً', conditional: true),
    SumRow('bank_paid', 'المسترد بنكياً', thermal: 'بنكياً', conditional: true),
  ],
  footerText: _returnNote,
  qr: false,
  columns: _keepColumns,
);

DocProfile _purchaseProfile({
  required String numberLabel,
  required String totalLabel,
  required List<SumRow> payments,
  List<String> signatures = const [],
  String summaryTitle = 'ملخص الفاتورة',
  String paymentTitle = 'تفاصيل الدفع',
  String footerText = 'شكراً لتعاملكم معنا.',
}) => DocProfile(
  meta: [
    Slot('invoice_number', numberLabel),
    const Slot('date', 'التاريخ'),
    const Slot('items_count', 'عدد الأصناف'),
    const Slot('time', 'الوقت'),
    const Slot('total_quantity', 'إجمالي الكمية'),
  ],
  metaThermal: const [
    Slot('invoice_number', 'الرقم'),
    Slot('date', 'التاريخ', text: '{date}  {time}'),
    Slot('items_count', 'الأصناف'),
    Slot('total_quantity', 'الكمية'),
  ],
  metaNarrow: const [
    Slot('invoice_number', 'الرقم'),
    Slot('date', 'التاريخ', text: '{date}  {time}'),
    Slot('items_count', 'الأصناف'),
    Slot('total_quantity', 'الكمية'),
  ],
  companyRows: const [],
  partyLabel: 'المورد',
  partyLines: const [],
  partyHalves: const [Slot('customer_tax_number', 'الرقم الضريبي')],
  partyRows: const [Slot('customer_tax_number', 'ضريبي')],
  partyRowsNarrow: const [Slot('customer_tax_number', 'ضريبي', height: 4.9)],
  summaryTitle: summaryTitle,
  paymentTitle: paymentTitle,
  summary: [
    SumRow(
      'total',
      totalLabel,
      thermal: 'الإجمالي',
      narrow: 'الإجمالي',
      prominent: true,
    ),
  ],
  payments: payments,
  signatures: signatures,
  footerText: footerText,
  qr: false,
  columns: _keepColumns,
  columnLabels: _costLabel,
);

const _purchasePayments = [
  SumRow('paid_total', 'المدفوع', conditional: true),
  SumRow('remaining', 'المتبقي', conditional: true),
];

final _purchaseProfileValue = _purchaseProfile(
  numberLabel: 'رقم الفاتورة',
  totalLabel: 'إجمالي الفاتورة',
  payments: _purchasePayments,
);

final _purchaseReturnProfileValue = _purchaseProfile(
  numberLabel: 'رقم المرتجع',
  totalLabel: 'إجمالي المرتجع',
  payments: const [],
  signatures: const ['توقيع المورد', 'توقيع أمين المخزن'],
  summaryTitle: 'ملخص المرتجع',
  paymentTitle: 'الاعتماد',
  footerText: _returnNote,
);

final readyDocuments = <String, DocumentKit>{
  'sales_return': (
    id: 'sales_return',
    name: 'إيصال مرتجع مبيعات',
    category: 'sales_return',
    title: 'إيصال مرتجع مبيعات',
    titleEn: 'SALES RETURN',
    documentType: 'sales_return',
    type: 'thermal',
    kind: 'invoice',
    since: 3,
    profile: _salesReturnProfile,
  ),
  'purchase': (
    id: 'purchase',
    name: 'فاتورة مشتريات',
    category: 'purchase',
    title: 'فاتورة مشتريات',
    titleEn: 'PURCHASE INVOICE',
    documentType: 'purchase_invoice',
    type: 'a4',
    kind: 'invoice',
    since: 3,
    profile: _purchaseProfileValue,
  ),
  'purchase_return': (
    id: 'purchase_return',
    name: 'إيصال مرتجع مشتريات',
    category: 'purchase_return',
    title: 'إيصال مرتجع مشتريات',
    titleEn: 'PURCHASE RETURN',
    documentType: 'purchase_return',
    type: 'a4',
    kind: 'invoice',
    since: 3,
    profile: _purchaseReturnProfileValue,
  ),
  'statement_customer': (
    id: 'statement_customer',
    name: 'كشف حساب عميل',
    category: 'party_statement',
    title: 'كشف حساب',
    titleEn: 'ACCOUNT STATEMENT',
    documentType: 'party_statement',
    type: 'statement',
    kind: 'statement',
    since: 3,
    profile: salesProfile, // unused: statements have their own layout
  ),
  'statement_supplier': (
    id: 'statement_supplier',
    name: 'كشف حساب مورد',
    category: 'party_statement',
    title: 'كشف حساب',
    titleEn: 'ACCOUNT STATEMENT',
    documentType: 'party_statement',
    type: 'statement',
    kind: 'statement',
    since: 3,
    profile: salesProfile, // unused: statements have their own layout
  ),
};

/// `(document id, papers, styles)` of every design added in revision 3.
const _newDesigns = <(String, List<String>, List<String>)>[
  ('sales_return', ['a4', 'a5', '80mm', '58mm'], ['classic', 'modern']),
  ('purchase', ['a4', 'a5', '80mm', '58mm'], ['classic', 'modern']),
  ('purchase_return', ['a4', '80mm'], ['classic']),
  ('statement_customer', ['a4'], ['classic', 'modern']),
  ('statement_supplier', ['a4'], ['classic', 'modern']),
];

typedef Design = (PaperKit, StyleKit, DocumentKit);

/// The revision-1/2 sales-invoice designs, in catalog order.
List<Design> salesDesigns() => [
  for (final paper in papers)
    for (final style in styles)
      for (final document in documents) (paper, style, document),
];

/// The designs added in revision 3, after the sales ones.
List<Design> newDesigns() => [
  for (final (documentId, paperIds, styleIds) in _newDesigns)
    for (final paperId in paperIds)
      for (final styleId in styleIds)
        (
          papers.firstWhere((p) => p.id == paperId),
          styles.firstWhere((s) => s.id == styleId),
          readyDocuments[documentId]!,
        ),
];
