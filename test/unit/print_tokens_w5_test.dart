// W5 / G8 — الرموزُ الجديدة: من `PrintPayload` إلى النصّ الحرّ على الورقة.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/inline_print_tokens.dart';
import 'package:picpos_erp/domain/printing/print_values.dart';
import 'package:picpos_erp/domain/printing/tax_breakdown.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/paint_plan.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';

PrintPayload payload({
  double subtotal = 100,
  double discount = 0,
  double tax = 16,
  double deliveryFee = 0,
  double total = 116,
  int decimals = 2,
  String? customerTaxNumber,
  String? originalInvoiceNumber,
  List<TaxBreakdownLine> taxBreakdown = const [],
  int? itemsCount,
  double? totalQuantity,
  bool hasLogo = false,
  String currencyCode = 'JOD',
  String? currencyNameAr,
  String? branchName,
}) => PrintPayload(
  invoiceNumber: 'INV-1',
  date: DateTime(2026, 11, 8),
  companyName: 'Shop',
  companyAddress: '',
  companyPhone: '',
  subtotal: subtotal,
  discount: discount,
  tax: tax,
  deliveryFee: deliveryFee,
  total: total,
  paid: total,
  remaining: 0,
  decimals: decimals,
  customerTaxNumber: customerTaxNumber,
  originalInvoiceNumber: originalInvoiceNumber,
  taxBreakdown: taxBreakdown,
  itemsCount: itemsCount,
  totalQuantity: totalQuantity,
  hasLogo: hasLogo,
  currencyCode: currencyCode,
  currencyNameAr: currencyNameAr,
  branchName: branchName,
);

void main() {
  group('customer_tax_number / original_invoice_number', () {
    test('resolve LTR-isolated so digits do not flip in Arabic text', () {
      expect(
        resolveContentValue(
          'customer_tax_number',
          payload(customerTaxNumber: ' 310-123 '),
        ),
        ltrIsolate('310-123'),
      );
      expect(
        resolveContentValue(
          'original_invoice_number',
          payload(originalInvoiceNumber: 'INV-77'),
        ),
        ltrIsolate('INV-77'),
      );
    });

    test('missing or blank value resolves to empty (documented: no data)', () {
      expect(resolveContentValue('customer_tax_number', payload()), '');
      expect(
        resolveContentValue(
          'customer_tax_number',
          payload(customerTaxNumber: '   '),
        ),
        '',
      );
      expect(resolveContentValue('original_invoice_number', payload()), '');
    });
  });

  group('partyTaxNumber', () {
    test('prefers taxId, falls back to tin, trims, null when both blank', () {
      expect(partyTaxNumber(' 111 ', '222'), '111');
      expect(partyTaxNumber('', '222'), '222');
      expect(partyTaxNumber(null, ' 222 '), '222');
      expect(partyTaxNumber('  ', null), isNull);
    });
  });

  group('taxable_amount', () {
    test('is total minus tax, at document decimals', () {
      expect(resolveContentValue('taxable_amount', payload()), '100.00');
      expect(
        resolveContentValue('taxable_amount', payload(decimals: 3)),
        '100.000',
      );
    });

    test('excludes the delivery fee that total includes', () {
      expect(
        resolveContentValue(
          'taxable_amount',
          payload(deliveryFee: 5, total: 121),
        ),
        '100.00',
      );
    });

    test('never goes negative', () {
      expect(
        resolveContentValue('taxable_amount', payload(total: 10, tax: 16)),
        '0.00',
      );
    });

    test('is laid out as a totals row', () {
      expect(isTotalField('taxable_amount'), isTrue);
    });
  });

  group('buildTaxBreakdown / tax_breakdown', () {
    test('groups lines by rate, ascending, deriving taxable from the tax', () {
      final lines = buildTaxBreakdown([
        (ratePercent: 16, taxAmount: 16, lineTotal: 116),
        (ratePercent: 0, taxAmount: 0, lineTotal: 50),
        (ratePercent: 16, taxAmount: 8, lineTotal: 58),
        (ratePercent: 4, taxAmount: 2, lineTotal: 52),
      ]);
      expect(lines.map((l) => l.ratePercent), [0, 4, 16]);
      expect(lines[0].taxable, 50);
      expect(lines[0].tax, 0);
      expect(lines[1].taxable, closeTo(50, 1e-9));
      expect(lines[2].taxable, closeTo(150, 1e-9));
      expect(lines[2].tax, 24);
    });

    test('no lines gives an empty list and an empty value', () {
      expect(buildTaxBreakdown(const []), isEmpty);
      expect(resolveContentValue('tax_breakdown', payload()), '');
    });

    test('separates rate, taxable and tax so RTL numerals cannot merge', () {
      final p = payload(
        decimals: 2,
        taxBreakdown: const [
          TaxBreakdownLine(ratePercent: 16, taxable: 527.38, tax: 84.38),
          TaxBreakdownLine(ratePercent: 4.5, taxable: 10, tax: 0.45),
        ],
      );
      expect(
        resolveContentValue('tax_breakdown', p),
        'النسبة: ${ltrIsolate('16%')}\n'
        'الخاضع للضريبة: ${ltrIsolate('527.38')}\n'
        'الضريبة: ${ltrIsolate('84.38')}\n'
        'النسبة: ${ltrIsolate('4.5%')}\n'
        'الخاضع للضريبة: ${ltrIsolate('10.00')}\n'
        'الضريبة: ${ltrIsolate('0.45')}',
      );
    });
  });

  group('items_count / total_quantity', () {
    test('resolve as plain numbers, fractional quantities trimmed', () {
      final p = payload(itemsCount: 3, totalQuantity: 7);
      expect(resolveContentValue('items_count', p), '3');
      expect(resolveContentValue('total_quantity', p), '7');
      expect(
        resolveContentValue('total_quantity', payload(totalQuantity: 2.5)),
        '2.5',
      );
      expect(
        resolveContentValue('total_quantity', payload(totalQuantity: 1.125)),
        '1.125',
      );
    });

    test('zero is a value, unknown is empty', () {
      expect(resolveContentValue('items_count', payload(itemsCount: 0)), '0');
      expect(resolveContentValue('items_count', payload()), '');
      expect(resolveContentValue('total_quantity', payload()), '');
    });
  });

  group('has_logo', () {
    test('is 1 or 0 — never empty — so show-if conditions can read it', () {
      expect(resolveContentValue('has_logo', payload(hasLogo: true)), '1');
      expect(resolveContentValue('has_logo', payload()), '0');
    });
  });

  group('amount_in_words', () {
    test('JOD total with fils, framed by فقط … لا غير', () {
      expect(
        resolveContentValue('amount_in_words', payload(total: 125.5)),
        'فقط مئة وخمسة وعشرون ديناراً وخمسمئة فلس لا غير',
      );
    });

    test('follows the document currency', () {
      expect(
        resolveContentValue(
          'amount_in_words',
          payload(total: 15.5, currencyCode: 'EGP'),
        ),
        'فقط خمسة عشر جنيهاً وخمسون قرشاً لا غير',
      );
    });

    test('negative total resolves to empty so the element is dropped', () {
      expect(resolveContentValue('amount_in_words', payload(total: -5)), '');
    });

    test('total_in_words is the same value', () {
      expect(
        resolveContentValue('total_in_words', payload(total: 3)),
        resolveContentValue('amount_in_words', payload(total: 3)),
      );
    });
  });

  group('branch_name', () {
    test('resolves from the payload and is empty without one', () {
      expect(
        resolveContentValue('branch_name', payload(branchName: 'فرع عمّان')),
        'فرع عمّان',
      );
      expect(resolveContentValue('branch_name', payload()), '');
    });
  });

  group('inline substitution', () {
    final values = {
      'customer_tax_number': '',
      'original_invoice_number': 'INV-9',
      'customer_name': '',
    };

    test('a known optional token with no value is erased, not left raw', () {
      expect(
        substitutePrintTokens('الرقم الضريبي: {customer_tax_number}', values),
        'الرقم الضريبي: ',
      );
    });

    test('a resolved token is replaced', () {
      expect(
        substitutePrintTokens('الأصل {original_invoice_number}', values),
        'الأصل INV-9',
      );
    });

    test('unknown tokens and legacy empty tokens stay readable', () {
      expect(
        substitutePrintTokens('{nope} {customer_name}', values),
        '{nope} {customer_name}',
      );
    });

    test('every new token is accepted by the token pattern', () {
      for (final key in const [
        'amount_in_words',
        'customer_tax_number',
        'original_invoice_number',
        'taxable_amount',
        'tax_breakdown',
        'items_count',
        'total_quantity',
        'has_logo',
      ]) {
        expect(
          inlinePrintTokenPattern.firstMatch('{$key}')?[1],
          key,
          reason: key,
        );
      }
    });
  });

  test('free text on the paper carries every new token inline', () {
    const note = TemplateElement(
      id: 'note',
      contentKey: '',
      xMm: 0,
      yMm: 0,
      wMm: 100,
      hMm: 10,
      labelAr:
          '{amount_in_words} | ض: {customer_tax_number} | أصل: '
          '{original_invoice_number} | خاضع: {taxable_amount} | '
          'أصناف: {items_count} | كمية: {total_quantity} | شعار: {has_logo}',
    );
    const doc = TemplateDocument(
      paper: PaperSpec(widthMm: 200, heightMm: 90, margins: MarginsMm.all(2)),
      bands: [
        TemplateBand(id: BandId.info, heightMm: 10, elements: [note]),
      ],
    );
    final p = payload(
      total: 125.5,
      tax: 0,
      customerTaxNumber: '5',
      originalInvoiceNumber: 'INV-7',
      itemsCount: 2,
      totalQuantity: 3,
      hasLogo: true,
    );
    final values = TemplateRenderPipeline.buildValues(doc, p);
    final text = planPage(
      LayoutEngine.paginate(document: doc, rows: [], values: values).single,
    ).single.text;

    expect(
      text,
      'فقط مئة وخمسة وعشرون ديناراً وخمسمئة فلس لا غير | '
      'ض: ${ltrIsolate('5')} | أصل: ${ltrIsolate('INV-7')} | '
      'خاضع: 125.50 | أصناف: 2 | كمية: 3 | شعار: 1',
    );
  });

  test('empty optional tokens vanish from free text on the paper', () {
    const note = TemplateElement(
      id: 'note',
      contentKey: '',
      xMm: 0,
      yMm: 0,
      wMm: 100,
      hMm: 10,
      labelAr: 'ض:{customer_tax_number}.{unknown_token}',
    );
    const doc = TemplateDocument(
      paper: PaperSpec(widthMm: 120, heightMm: 90, margins: MarginsMm.all(2)),
      bands: [
        TemplateBand(id: BandId.info, heightMm: 10, elements: [note]),
      ],
    );
    final values = TemplateRenderPipeline.buildValues(doc, payload());
    final text = planPage(
      LayoutEngine.paginate(document: doc, rows: [], values: values).single,
    ).single.text;
    expect(text, 'ض:.{unknown_token}');
  });
}
