// المقارنةُ وحدَها، بلا قاعدة: آلافُ الفواتير العشوائيّة تُخزَّن كما يخزّنها المحرّك،
// وتُفتَح كما تفتحها الشاشة، فلا يُحسَب التقريبُ تغييراً — ولا يُخفى تغييرٌ حقيقيّ.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/domain/models/purchase_line_discount.dart';

typedef _Stored = ({
  List<PurchaseEditLine> lines,
  double discount,
  double total,
});

/// ما يكتبه `createPurchaseInvoice`/`updatePurchaseInvoice`.
_Stored _store(List<PicPosInvoiceLine> lines, double header) {
  final totals = PicPosInvoiceTotals.from(lines,
      headerDiscount: header, kind: PicPosInvoiceKind.purchase);
  final nets = resolvePurchaseLineNets(
    grossPerLine: [for (final l in lines) l.quantity * l.unitPrice],
    explicitDiscountPerLine: [for (final l in lines) l.appliedDiscount],
    documentDiscount: totals.discountTotal,
  );
  final taxes = resolvePurchaseLineTaxes(
    lineNets: nets,
    taxRates: [for (final l in lines) l.taxRate],
    suppliedTaxAmounts: [for (final l in lines) l.taxAmount],
  );
  return (
    discount: totals.discountTotal,
    total: totals.net,
    lines: [
      for (final (i, l) in lines.indexed)
        PurchaseEditLine(
          productId: l.productId,
          quantity: l.quantity,
          unitCost: FinancialUtils.round(nets[i] / l.quantity),
          total: FinancialUtils.round(nets[i] + taxes[i]),
          discount: l.appliedDiscount,
          taxRate: l.taxRate,
          taxAmount: taxes[i],
        ),
    ],
  );
}

/// ما تعرضه الشاشةُ لها.
({List<PicPosInvoiceLine> lines, double header}) _reopen(_Stored s) {
  final gross = resolvePurchaseLineGross(
    netPerLine: [for (final l in s.lines) l.quantity * l.unitCost],
    explicitDiscountPerLine: [for (final l in s.lines) l.discount],
    documentDiscount: s.discount,
  );
  final header =
      s.discount - s.lines.fold<double>(0, (a, l) => a + l.discount);
  return (
    header: header > 0 ? double.parse(header.toStringAsFixed(3)) : 0,
    lines: [
      for (final (i, l) in s.lines.indexed)
        PicPosInvoiceLine(
          productId: l.productId,
          productName: '',
          quantity: l.quantity,
          unitPrice: gross[i] / l.quantity,
          discount: l.discount,
          taxRate: l.taxRate,
          taxEnabled: (l.taxAmount ?? 0) > 0,
        ),
    ],
  );
}

bool _unchanged(_Stored s, List<PicPosInvoiceLine> lines, double header,
    {required double storedPaid, required double paid}) {
  final totals = PicPosInvoiceTotals.from(lines,
      headerDiscount: header, kind: PicPosInvoiceKind.purchase);
  return isPurchaseEditUnchanged(
    stored: s.lines,
    requested: [
      for (final l in lines)
        PurchaseEditLine(
          productId: l.productId,
          quantity: l.quantity,
          unitCost: l.unitPrice,
          discount: l.appliedDiscount,
          taxRate: l.taxRate,
          taxAmount: l.taxAmount,
          unitName: l.unitName,
          batchNumber: l.batchNumber,
          expiryDate: l.expiryDate,
        ),
    ],
    storedDiscount: s.discount,
    requestedDiscount: totals.discountTotal,
    storedTotal: s.total,
    storedPaid: storedPaid,
    requestedPaid: totals.clampPaid(paid),
  );
}

void main() {
  final random = Random(20261224);
  double amount(double max) =>
      double.parse((random.nextDouble() * max + 0.001).toStringAsFixed(3));

  List<PicPosInvoiceLine> randomLines() => [
        for (var i = 0; i < 1 + random.nextInt(5); i++)
          () {
            final qty = random.nextBool()
                ? 1.0 + random.nextInt(500)
                : amount(40);
            final cost = amount(random.nextBool() ? 3 : 250);
            final taxed = random.nextBool();
            return PicPosInvoiceLine(
              productId: i,
              productName: '',
              quantity: qty,
              unitPrice: cost,
              discount: random.nextInt(3) == 0
                  ? double.parse(
                      (qty * cost * random.nextDouble() * 0.5).toStringAsFixed(3))
                  : 0,
              taxRate: taxed ? const [4.0, 8.0, 16.0][random.nextInt(3)] : 0,
              taxEnabled: taxed,
            );
          }(),
      ];

  test('فاتورةٌ لم يلمسها أحدٌ لا تُحسَب متغيّرة (5000 فاتورة)', () {
    var dust = 0;
    for (var n = 0; n < 5000; n++) {
      final lines = randomLines();
      final subtotal = lines.fold<double>(0, (a, l) => a + l.lineNet);
      final header = random.nextBool()
          ? double.parse(
              (subtotal * random.nextDouble() * 0.3).toStringAsFixed(3))
          : 0.0;
      final stored = _store(lines, header);
      final form = _reopen(stored);
      final shown = PicPosInvoiceTotals.from(form.lines,
          headerDiscount: form.header, kind: PicPosInvoiceKind.purchase);
      if (shown.net != stored.total) dust++;
      for (final paid in [0.0, stored.total]) {
        expect(
          _unchanged(stored, form.lines, form.header,
              storedPaid: paid, paid: paid),
          isTrue,
          reason: 'فاتورة $n، المدفوع $paid: '
              '${[for (final l in lines) (l.quantity, l.unitPrice, l.discount, l.taxRate)]} '
              'خصم $header',
        );
      }
    }
    // وإلّا لم تختبر العيّنةُ التقريبَ أصلاً.
    expect(dust, greaterThan(100));
  });

  test('كلُّ تغييرٍ حقيقيٍّ في السطر أو الخصم أو المدفوع يُرى', () {
    const line = PicPosInvoiceLine(
        productId: 1,
        productName: '',
        quantity: 10,
        unitPrice: 5,
        taxRate: 16,
        taxEnabled: true);
    final stored = _store(const [line], 2);
    bool same(PicPosInvoiceLine l, {double header = 2, double paid = 20}) =>
        _unchanged(stored, [l], header, storedPaid: 20, paid: paid);

    final form = _reopen(stored).lines.single;
    expect(same(form), isTrue);
    expect(same(form.copyWith(quantity: 10.001)), isFalse);
    expect(same(form.copyWith(unitPrice: 5.001)), isFalse);
    expect(same(form.copyWith(discount: 0.001)), isFalse);
    expect(same(form.copyWith(taxRate: 8)), isFalse);
    expect(same(form.copyWith(taxEnabled: false)), isFalse);
    expect(same(form.copyWith(batchNumber: 'B')), isFalse);
    expect(same(form.copyWith(expiryDate: DateTime(2027))), isFalse);
    expect(same(form, header: 2.001), isFalse);
    expect(same(form, paid: 20.001), isFalse);
    expect(same(form, paid: 0), isFalse);
  });

  test('سعرٌ أدقُّ من ثلاث منازل يصل من الخادم يُقاس بقيمة السطر', () {
    const stored = PurchaseEditLine(
        productId: 1, quantity: 10000, unitCost: 0.012, total: 124);
    bool same(double cost) => isPurchaseEditUnchanged(
          stored: const [stored],
          requested: [
            PurchaseEditLine(productId: 1, quantity: 10000, unitCost: cost),
          ],
          storedDiscount: 0,
          requestedDiscount: 0,
          storedTotal: 124,
          storedPaid: 0,
          requestedPaid: 0,
        );
    expect(same(0.0124), isTrue);
    expect(same(0.012), isTrue); // ما تعرضه الشاشةُ لها
    expect(same(0.0123), isFalse);
  });

  test('المدفوعُ الزائدُ المخزَّن: ردُّه إلى الإجماليّ تصحيحٌ لا تقريب', () {
    const line = PicPosInvoiceLine(
        productId: 1, productName: '', quantity: 1, unitPrice: 10);
    final stored = _store(const [line], 0);
    expect(_unchanged(stored, const [line], 0, storedPaid: 12, paid: 10),
        isFalse);
  });
}
