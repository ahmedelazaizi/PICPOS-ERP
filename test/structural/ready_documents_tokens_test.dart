// Token resolution per document type: a revision-3 design may only use tokens
// the real print path fills for ITS document (or hides when empty), and only
// item columns that path's item maps carry. The payload mirrors the arguments
// `InvoiceGenerator` passes for each document.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/condition_evaluator.dart';
import 'package:picpos_erp/domain/printing/party_statement_snapshot.dart';
import 'package:picpos_erp/domain/printing/print_values.dart';
import 'package:picpos_erp/services/generators/base_generator.dart' as gen;
import 'package:picpos_erp/services/printing/printing_models.dart';
import 'package:picpos_erp/services/printing/template_item_map.dart';

import '../../tool/ready_templates/generate.dart';

/// Tokens the path never fills for a document: using one would print a blank.
const _neverFilled = <String, Set<String>>{
  'sales_return': {'customer_phone', 'customer_address', 'company_tax_number'},
  'purchase_invoice': {
    'customer_phone',
    'customer_address',
    'supplier_phone',
    'supplier_invoice_number',
    'cashier_name',
    'payment_method',
    'sale_type',
    'company_address',
    'company_phone',
    'company_tax_number',
    'original_invoice_number',
  },
  'purchase_return': {
    'customer_phone',
    'customer_address',
    'supplier_phone',
    'cashier_name',
    'payment_method',
    'sale_type',
    'company_address',
    'company_phone',
    'company_tax_number',
    'original_invoice_number',
  },
  'party_statement': {'party_phone', 'party_address', 'invoice_number'},
};

/// Statement tokens that are empty or zero with today's caller (it never fills
/// the ageing, overdue, credit-limit or outstanding-papers fields) and hide
/// themselves; they must still be tokens the resolver knows.
const _hiddenWhenEmpty = {
  'ageing_buckets',
  'overdue_amount',
  'credit_limit',
  'outstanding_papers',
  'party_tax_number',
};

PrintPayload _payload(String documentType) {
  // Sales return and statements pass the company address and phone; purchases
  // pass neither (InvoiceGenerator.printPurchaseInvoice).
  final hasContact = !documentType.startsWith('purchase');
  return PrintPayload(
    invoiceNumber: 'DOC-1',
    date: DateTime(2026, 11, 8, 14, 30),
    companyName: 'متجر الأمل',
    companyNameEn: 'AL AMAL',
    companyTaxId: documentType == 'party_statement' ? '987654321' : null,
    companyAddress: hasContact ? 'عمّان' : '',
    companyPhone: hasContact ? '065123456' : '',
    customerName: 'الطرف',
    customerTaxNumber: documentType.startsWith('purchase') ? '310987654' : null,
    originalInvoiceNumber: documentType == 'sales_return' ? 'INV-1' : null,
    cashierName: documentType == 'sales_return' ? 'أحمد' : null,
    paymentMethod: 'cash',
    notes: documentType == 'sales_return' ? 'تالف' : null,
    subtotal: 100,
    discount: 0,
    tax: 0,
    deliveryFee: 0,
    total: 100,
    paid: 60,
    remaining: 40,
    cashAmount: documentType == 'sales_return' ? 60 : null,
    bankAmount: documentType == 'sales_return' ? 40 : null,
    itemsCount: 5,
    totalQuantity: 10,
  );
}

PartyStatementSnapshot _snapshot(bool supplier) => PartyStatementSnapshot(
  partyName: 'الطرف',
  partyCode: 'C-1',
  isSupplier: supplier,
  periodFrom: DateTime(2026, 10, 1),
  periodTo: DateTime(2026, 10, 31),
  openingBalance: 10,
  closingBalance: 20,
  totalDebit: 30,
  totalCredit: 20,
);

/// The item-map keys each document's caller supplies.
Set<String> _itemKeys(String documentType) {
  if (documentType == 'party_statement') return ledgerColumnKeys.toSet();
  final map = documentType == 'sales_return'
      ? generatorTemplateItemMap(
          gen.InvoiceItem(name: 'x', quantity: 1, price: 1, total: 1),
        )
      : templateItemMapWithBarcode(
          InvoiceItem(name: 'x', quantity: 1, price: 1, total: 1),
        );
  return {'index', ...map.keys};
}

void main() {
  for (final entry in generatedNewTemplates().entries) {
    final template = jsonDecode(entry.value) as Map<String, dynamic>;
    final id = template['id'] as String;
    final documentType = switch (template['templateCategory']) {
      'purchase' => 'purchase_invoice',
      final category => category as String,
    };
    final elements = (template['elements'] as List)
        .cast<Map<String, dynamic>>();
    final variables = {
      for (final e in elements)
        if (e['type'] == 'variable') e['content'] as String,
    };
    final conditions = {
      for (final e in elements)
        if (conditionField(e['condition'] as String?) case final String field)
          field,
    };

    test('$id: tokens resolve for $documentType and nothing is blank', () {
      final statement = documentType == 'party_statement'
          ? _snapshot(id.contains('supplier'))
          : null;
      final payload = _payload(documentType);
      String? resolve(String token) =>
          (statement == null
              ? null
              : resolvePartyStatementValue(token, statement, decimals: 3)) ??
          resolveKnownContentValue(token, payload);

      expect(variables, isNotEmpty);
      for (final token in {...variables, ...conditions}) {
        expect(resolve(token), isNotNull, reason: 'unknown token «$token»');
      }
      for (final token in variables) {
        if (token == 'logo' || _hiddenWhenEmpty.contains(token)) continue;
        expect(
          resolve(token),
          isNotEmpty,
          reason: '«$token» is blank on a $documentType the path fills',
        );
      }
      expect(
        variables.intersection(_neverFilled[documentType]!),
        isEmpty,
        reason: 'tokens the $documentType path never fills',
      );
    });

    test('$id: table columns are keys the path supplies', () {
      final settings = template['tableSettings'] as Map<String, dynamic>;
      final keys = [
        for (final c in (settings['columns'] as List).cast<Map>())
          c['key'] as String,
      ];
      expect(
        _itemKeys(documentType).containsAll(keys),
        isTrue,
        reason: '$keys',
      );
      expect(
        settings['tableKind'],
        documentType == 'party_statement' ? 'ledger' : isNull,
      );
      if (documentType == 'party_statement') {
        expect(keys, ledgerColumnKeys, reason: 'all six ledger columns');
      }
    });
  }
}
