// The tax summary of the four `sales_tax` designs grows with the number of
// tax rates: one collapsing slot per rate (`tax_breakdown_1..4`), the next
// blocks are pushed down, nothing is clipped or overlapped, and a single-rate
// document keeps no empty slots (defect D1 of the print round 2026-11-12).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/ready_design_rows.dart';
import 'package:picpos_erp/domain/printing/print_values.dart';
import 'package:picpos_erp/domain/printing/tax_breakdown.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/paint_plan.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

const _papers = ['a4', 'a5', '80mm', '58mm'];
const _items = [
  {
    'name': 'قهوة عربية محمصة',
    'code': 'P-1',
    'unit': 'علبة',
    'quantity': 2.0,
    'price': 10.0,
    'discount': 0.0,
    'tax': 3.2,
    'total': 23.2,
  },
];

List<TaxBreakdownLine> _rates(int n) => [
  for (var i = 0; i < n; i++)
    TaxBreakdownLine(
      ratePercent: [16.0, 4.0, 8.0, 1.0, 5.0][i],
      taxable: 1111.111 * (i + 1),
      tax: 22.222 * (i + 1),
    ),
];

class _Run {
  _Run(this.document, this.values, this.page);
  final TemplateDocument document;
  final Map<String, String> values;
  final PositionedPage page;

  List<PositionedElement> get slots => [
    for (final e in page.elements)
      if (e.contentKey.startsWith('tax_breakdown_')) e,
  ]..sort((a, b) => a.contentKey.compareTo(b.contentKey));

  double get slotsBottom => slots.map((e) => e.yMm + e.hMm).reduce(_max);
  PositionedElement get footerTop => page.elements
      .where((e) => e.band == BandId.footer)
      .reduce((a, b) => a.yMm <= b.yMm ? a : b);
}

double _max(double a, double b) => a > b ? a : b;

_Run _layout(String paper, int rates) {
  final path = 'assets/invoice_templates/ready/$paper/ready_${paper}_sales_tax.json';
  final design = readyDesignRows(File(path).readAsStringSync());
  final document = TemplateRenderPipeline.buildDocument(
    template: design.template,
    orderedElements: TemplatedInvoiceService.orderElementsForPrint(
      design.elements,
    ),
    tableSettings: design.tableSettings,
  );
  final payload = PrintPayload(
    invoiceNumber: 'INV-1',
    date: DateTime(2026, 11, 8),
    companyName: 'متجر الأمل للتجارة',
    companyAddress: 'عمّان',
    companyPhone: '065123456',
    subtotal: 100,
    discount: 0,
    tax: 15.2,
    deliveryFee: 0,
    total: 115.2,
    paid: 115.2,
    remaining: 0,
    taxBreakdown: _rates(rates),
    hasLogo: false,
  );
  final rows = TemplateRenderPipeline.buildRows(
    _items,
    document.table,
    payload.decimals,
  );
  final values = TemplateRenderPipeline.buildValues(document, payload);
  final pages = LayoutEngine.paginate(
    document: document,
    rows: rows,
    values: values,
  );
  return _Run(document, values, pages.single);
}

bool _overlap(PositionedElement a, PositionedElement b) =>
    a.xMm < b.xMm + b.wMm - .01 &&
    b.xMm < a.xMm + a.wMm - .01 &&
    a.yMm < b.yMm + b.hMm - .01 &&
    b.yMm < a.yMm + a.hMm - .01;

void main() {
  test('slots format one rate each and the last one takes the rest', () {
    final lines = _rates(5);
    expect(formatTaxBreakdownSlot(lines, 1, 2), formatTaxBreakdown([lines[0]]));
    expect(formatTaxBreakdownSlot(lines, 3, 2), formatTaxBreakdown([lines[2]]));
    expect(
      formatTaxBreakdownSlot(lines, 4, 2),
      formatTaxBreakdown([lines[3], lines[4]]),
    );
    expect(formatTaxBreakdownSlot(const [], 2, 2), '');
    // The combined token is unchanged for existing custom templates.
    expect(formatTaxBreakdown(lines).split('\n'), hasLength(15));
  });

  for (final paper in _papers) {
    group('$paper sales_tax', () {
      for (final n in [1, 2, 3, 4]) {
        test('$n rate(s): every rate fully printed, nothing overlaps', () {
          final run = _layout(paper, n);
          final slots = run.slots;
          expect(slots, hasLength(n));
          final rates = _rates(n);
          for (var i = 0; i < n; i++) {
            final text = slots[i].text;
            expect(text, contains(rates[i].taxable.toStringAsFixed(2)));
            expect(text, contains(rates[i].tax.toStringAsFixed(2)));
            // three lines of the slot's font fit its box: no clipping
            final need = 3 * slots[i].fontSize * 0.3528 * 1.2;
            expect(slots[i].hMm, greaterThanOrEqualTo(need));
          }
          // inside the page and above the footer
          expect(run.slotsBottom, lessThanOrEqualTo(run.footerTop.yMm + .01));
          // slots never overlap each other nor any other printed text
          for (final s in slots) {
            for (final o in run.page.elements) {
              if (identical(s, o) || o.kind == ElementKind.rect) continue;
              if (o.text.isEmpty && o.kind != ElementKind.qrCode) continue;
              expect(
                _overlap(s, o),
                isFalse,
                reason: '${s.contentKey} overlaps ${o.contentKey} ($paper,$n)',
              );
            }
          }
          // a card around the slots (A4/A5) contains them all
          for (final f in run.page.elements) {
            if (f.kind != ElementKind.rect || f.band != BandId.totals) continue;
            final holds = slots.where((s) => _overlap(f, s)).toList();
            if (holds.isEmpty) continue;
            for (final s in holds) {
              expect(f.yMm, lessThanOrEqualTo(s.yMm + .01));
              expect(f.yMm + f.hMm, greaterThanOrEqualTo(s.yMm + s.hMm - .01));
            }
          }
        });
      }

      test('rates beyond the fourth are folded into the last slot', () {
        final run = _layout(paper, 5);
        expect(run.slots, hasLength(4));
        expect(run.slots.last.text.split('\n'), hasLength(6));
      });

      test('no rates: no title, no slot', () {
        final run = _layout(paper, 0);
        expect(run.slots, isEmpty);
        expect(
          run.page.elements.where((e) => e.text.contains('ملخص الضريبة')),
          isEmpty,
        );
      });

      test('a second rate pushes the blocks below it down by one slot', () {
        final one = _layout(paper, 1);
        final two = _layout(paper, 2);
        final four = _layout(paper, 4);
        // the first slot never moves
        expect(two.slots.first.yMm, closeTo(one.slots.first.yMm, .01));
        // slots are stacked without a hole
        for (var i = 1; i < four.slots.length; i++) {
          expect(
            four.slots[i].yMm,
            closeTo(four.slots[i - 1].yMm + four.slots[i - 1].hMm, .01),
          );
        }
        // continuous rolls grow with the rates (the following band moves);
        // sheets keep their footer where it was designed.
        final thermal = two.document.paper.isContinuous;
        final grow = four.footerTop.yMm - one.footerTop.yMm;
        if (thermal) {
          expect(grow, closeTo(3 * 13.0, .5));
        } else {
          expect(grow, greaterThanOrEqualTo(0));
        }
        // a single rate leaves no gap under it: the next printed block starts
        // within a few mm of its last line
        final below = one.page.elements
            .where((e) => e.text.isNotEmpty && e.kind != ElementKind.rect)
            .where((e) => e.yMm >= one.slotsBottom - .01)
            .map((e) => e.yMm)
            .fold<double?>(null, (m, y) => m == null || y < m ? y : m);
        if (thermal) {
          expect(below, isNotNull);
          expect(below! - one.slotsBottom, lessThan(12));
        }
      });
    });
  }
}
