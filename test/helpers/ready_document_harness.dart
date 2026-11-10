import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/printing/party_statement_snapshot.dart';
import 'package:picpos_erp/services/printing/template_resolver.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

/// Renders a generated design of a NON-sales document type the way the real
/// print path calls the service: the `(type, category)` pair comes from
/// `TemplateResolver.documentContexts` (what `InvoiceGenerator` passes), never
/// from the template, so a design bound to the wrong pair finds no template.
///
/// Arguments mirror `InvoiceGenerator.printSalesReturnReceipt`,
/// `printPurchaseInvoice` and `printPartyStatement`.

const kSampleCustomer = 'شركة النور للتجارة';
const kSampleReason = 'بضاعة تالفة عند الاستلام';

final _sampleDate = DateTime(2026, 11, 8, 14, 30);

List<Map<String, dynamic>> sampleReturnItems() => [
  for (final name in [
    'قهوة عربية محمصة فاخرة',
    'تمر فاخر معبأ بعناية',
    'شاي أخضر طبيعي',
    'علبة هدية بتغليف مميز',
    'بسكويت بالزبدة',
  ])
    {
      'name': name,
      'code': 'P-001',
      'unit': 'علبة',
      'quantity': 2.0,
      'price': 10.0,
      'discount': 0.0,
      'tax': 0.0,
      'total': 20.0,
      'note': '',
    },
];

PartyStatementSnapshot sampleStatement({
  required bool supplier,
  List<Map<String, dynamic>>? rows,
}) {
  var balance = 250.0;
  final lines = <PartyStatementLine>[];
  final source =
      rows ??
      [
        for (var i = 0; i < 6; i++)
          {
            'name': i.isEven ? 'فاتورة مبيعات رقم ${i + 1}' : 'دفعة نقدية',
            'price': i.isEven ? 120.5 + i : 0.0,
            'credit': i.isEven ? 0.0 : 80.0,
          },
      ];
  var debit = 0.0;
  var credit = 0.0;
  for (var i = 0; i < source.length; i++) {
    final d = (source[i]['price'] as num).toDouble();
    final c = (source[i]['credit'] as num?)?.toDouble() ?? 0.0;
    balance += d - c;
    debit += d;
    credit += c;
    lines.add(
      PartyStatementLine(
        date: DateTime(2026, 10, 1 + i % 28),
        documentNumber: 'DOC-${1000 + i}',
        description: source[i]['name'] as String,
        debit: d,
        credit: c,
        runningBalance: balance,
      ),
    );
  }
  return PartyStatementSnapshot(
    partyName: supplier ? 'مؤسسة الواحة للتوريدات' : kSampleCustomer,
    partyCode: supplier ? 'S-0007' : 'C-0042',
    isSupplier: supplier,
    periodFrom: DateTime(2026, 10, 1),
    periodTo: DateTime(2026, 10, 31),
    openingBalance: 250,
    closingBalance: balance,
    totalDebit: debit,
    totalCredit: credit,
    lines: lines,
  );
}

/// The document type a design's file belongs to, read from its category.
String documentTypeOf(Map<String, dynamic> design) =>
    switch (design['templateCategory']) {
      'sales_return' => 'sales_return',
      'purchase' => 'purchase_invoice',
      'purchase_return' => 'purchase_return',
      'party_statement' => 'party_statement',
      final other => throw StateError('not a new document type: $other'),
    };

/// Imports the design at [path], makes it the default, and builds the PDF.
/// [items] default to a five-row sample; [customer] overrides the party name.
Future<Uint8List> renderDocument(
  AppDatabase db,
  String path, {
  List<Map<String, dynamic>>? items,
  String? customer,

  /// Replaces the sample statement (empty extras) of a statement design.
  PartyStatementSnapshot? statementOverride,
}) async {
  await db.saveSettings({
    'company_name_en': 'AL AMAL TRADING',
    'company_cr_number': '123456',
  });
  final design = jsonDecode(await File(path).readAsString()) as Map;
  final documentType = documentTypeOf(design.cast<String, dynamic>());
  final id = await db.importTemplateFromJson(jsonEncode(design));
  await db.setDefaultTemplate(id);
  final context = TemplateResolver.documentContexts[documentType]!;
  final rows = items ?? sampleReturnItems();
  final subtotal = rows.fold(0.0, (s, m) => s + (m['total'] as num));
  final isSupplier = path.contains('statement_supplier');
  final statement = documentType == 'party_statement'
      ? statementOverride ??
            sampleStatement(
              supplier: isSupplier,
              rows: items == null ? null : _statementRows(items),
            )
      : null;

  Future<Uint8List> build({
    required String number,
    required String partyName,
    required double total,
    required double paid,
    List<Map<String, dynamic>>? lines,
    String? original,
    String? reason,
    String? cashier,
    String? taxNumber,
    double? cash,
    double? bank,
    String paymentMethod = 'نقدي',
    String companyAddress = '',
    String companyPhone = '',
  }) async => (await TemplatedInvoiceService.printWithTemplate(
    db: db,
    debugBuildOnly: true,
    type: context.type,
    category: context.category,
    documentType: documentType,
    invoiceNumber: number,
    orderNumber: original,
    originalInvoiceNumber: original,
    date: statement?.periodTo ?? _sampleDate,
    customerName: customer ?? partyName,
    customerPhone: null,
    customerAddress: null,
    customerTaxNumber: taxNumber,
    items: lines ?? rows,
    subtotal: statement?.totalDebit ?? total,
    discount: 0,
    tax: 0,
    deliveryFee: 0,
    total: total,
    paid: paid,
    companyName: 'متجر الأمل للتجارة',
    companyAddress: companyAddress,
    companyPhone: companyPhone,
    companyTaxId: null,
    paymentMethod: paymentMethod,
    cashierName: cashier,
    notes: reason,
    cashAmount: cash,
    bankAmount: bank,
    statement: statement,
  )).bytes;

  return switch (documentType) {
    'sales_return' => build(
      number: 'SRET-2026-0007',
      partyName: kSampleCustomer,
      total: subtotal,
      paid: subtotal,
      original: 'INV-2026-001',
      reason: kSampleReason,
      cashier: 'أحمد',
      cash: subtotal * 0.6,
      bank: subtotal * 0.4,
      paymentMethod: 'mixed',
      companyAddress: 'عمّان — شارع الجامعة',
      companyPhone: '065123456',
    ),
    'purchase_invoice' => build(
      number: 'PUR-2026-0042',
      partyName: 'مؤسسة الواحة للتوريدات',
      total: subtotal,
      paid: subtotal * 0.6,
      taxNumber: '310987654',
    ),
    'purchase_return' => build(
      number: 'PRET-PUR-2026-0042',
      partyName: 'مؤسسة الواحة للتوريدات',
      total: subtotal,
      paid: subtotal,
      taxNumber: '310987654',
    ),
    _ => build(
      number: '',
      partyName: statement!.partyName,
      total: statement.closingBalance,
      paid: statement.totalCredit,
      lines: statement.rowMaps,
      companyAddress: 'عمّان — شارع الجامعة',
      companyPhone: '065123456',
    ),
  };
}

/// Stress items as statement movements: every row a debit of its price.
List<Map<String, dynamic>> _statementRows(List<Map<String, dynamic>> items) => [
  for (final item in items)
    {'name': item['name'], 'price': item['price'], 'credit': 0.0},
];
