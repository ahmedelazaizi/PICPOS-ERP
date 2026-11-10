// Every ready design (42) through the real layout pipeline with empty data:
// the blocks whose data is empty print nothing and leave no gap, while the
// items and the totals still appear and nothing overlaps.
//
//   full         every optional value present (the reference)
//   cash         no customer / supplier data (and no return reason)
//   noCompany    no company address, phone or tax number
//   unpaid       no payment: only «remaining» is left of the payment card
//   noPayments   an all-zero document: the payment card has nothing at all
//   noLogo       no logo configured
//   noMeta       no cashier, sale type, item count, quantity, original invoice
//   allEmpty     all of the above together (and no tax breakdown / footer note)
//   cashOnly     paid in cash: no bank row
//   partial      cash + bank, part still owed: four payment rows
//   noDiscount   no discount: the totals panel closes a row, payments do not
//   extras       statements: ageing / credit limit / overdue / papers present
//   extrasLimit  customer statement: only the credit limit among the extras
//   partyEmpty   statements: no party name, code or tax number

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/ready_design_rows.dart';
import 'package:picpos_erp/domain/printing/party_statement_snapshot.dart';
import 'package:picpos_erp/domain/printing/print_values.dart';
import 'package:picpos_erp/domain/printing/tax_breakdown.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/paint_plan.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

import '../../tool/ready_templates/generate.dart';
import '../helpers/ready_document_harness.dart' show sampleStatement;

enum _Case {
  full,
  cash,
  noCompany,
  noCompanyPhone,
  noCustomerPhone,
  unpaid,
  noPayments,
  noLogo,
  noMeta,
  allEmpty,
  cashOnly,
  partial,
  noDiscount,
  extras,
  extrasLimit,
  partyEmpty,
}

const List<Map<String, dynamic>> _items = [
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
  {
    'name': 'تمر فاخر',
    'code': 'P-2',
    'unit': 'علبة',
    'quantity': 1.0,
    'price': 30.0,
    'discount': 0.0,
    'tax': 4.8,
    'total': 34.8,
  },
  {
    'name': 'شاي أخضر',
    'code': 'P-3',
    'unit': 'علبة',
    'quantity': 3.0,
    'price': 15.0,
    'discount': 0.0,
    'tax': 7.2,
    'total': 52.2,
  },
];

class _Run {
  _Run(this.path, this.document, this.values, this.pages, this.documentType);
  final String path;
  final TemplateDocument document;
  final Map<String, String> values;
  final List<PositionedPage> pages;
  final String documentType;

  PositionedPage get page => pages.single;
  bool get thermal => document.paper.isContinuous;
  List<PositionedElement> get elements => page.elements;
  Set<String> get ids => {for (final e in elements) e.id};
  Set<String> get keys => {for (final e in elements) e.contentKey};
  double get tableTop => page.tables.single.yMm;

  double bandHeight(BandId id) => document.bands
      .where((b) => b.id == id)
      .fold(0.0, (sum, b) => sum + b.heightMm);

  List<PositionedElement> inBand(BandId id) => [
    for (final e in elements)
      if (e.band == id) e,
  ];

  /// Ids of the elements the design ties to [group] with `hideWhenEmpty`.
  Set<String> tiedTo(String group) => {
    for (final band in document.bands)
      for (final e in band.elements)
        if (e.boxStyle.hideWhenEmpty && e.boxStyle.group == group) e.id,
  };
}

bool _paged(String path) => path.contains('/a4/') || path.contains('/a5/');

String _documentType(Map<String, Object?> design) =>
    switch (design['templateCategory']) {
      'invoice' => 'sales_invoice',
      'sales_return' => 'sales_return',
      'purchase' => 'purchase_invoice',
      'purchase_return' => 'purchase_return',
      _ => 'party_statement',
    };

PrintPayload _payload(String documentType, _Case c) {
  final cash = c == _Case.cash || c == _Case.allEmpty;
  final noCompany = c == _Case.noCompany || c == _Case.allEmpty;
  final noPhone = c == _Case.noCompanyPhone;
  final noMeta = c == _Case.noMeta || c == _Case.allEmpty;
  final zero = c == _Case.noPayments || c == _Case.allEmpty;
  final unpaid = c == _Case.unpaid;
  final salesReturn = documentType == 'sales_return';
  final purchase =
      documentType == 'purchase_invoice' || documentType == 'purchase_return';
  final total = zero ? 0.0 : 110.2;
  final partial = c == _Case.partial;
  final paid = zero || unpaid
      ? 0.0
      : (partial ? total - 10 : (purchase ? 60.0 : total));
  final hasBreakdown = !zero && c != _Case.allEmpty;
  return PrintPayload(
    invoiceNumber: 'INV-2026-001',
    date: DateTime(2026, 11, 8, 14, 30),
    companyName: 'متجر الأمل للتجارة',
    companyNameEn: 'AL AMAL TRADING',
    companyAddress: noCompany ? '' : 'عمّان — شارع الجامعة',
    companyPhone: noCompany || noPhone ? '' : '065123456',
    companyTaxId: noCompany ? null : '987654321',
    companyCrNumber: noCompany ? null : '123456',
    customerName: cash ? null : 'شركة النور للتجارة',
    customerPhone: cash || c == _Case.noCustomerPhone ? null : '0791234567',
    customerAddress: cash ? null : 'عمّان — شارع المدينة',
    customerTaxNumber: cash ? null : '310123456',
    cashierName: noMeta ? null : 'أحمد',
    saleType: noMeta ? null : 'default',
    notes: salesReturn && !cash ? 'بضاعة تالفة عند الاستلام' : null,
    originalInvoiceNumber: salesReturn && !noMeta ? 'INV-2026-000' : null,
    itemsCount: noMeta ? null : _items.length,
    totalQuantity: noMeta ? null : 6,
    paymentMethod: 'mixed',
    salesInvoiceFooterNote: c == _Case.allEmpty
        ? null
        : 'شكراً لزيارتكم. للاستفسار يرجى التواصل معنا.',
    subtotal: zero ? 0 : 100,
    discount: zero || c == _Case.noDiscount ? 0 : 5,
    tax: zero ? 0 : 15.2,
    deliveryFee: 0,
    total: total,
    paid: paid,
    remaining: total - paid,
    cashAmount: zero || unpaid
        ? null
        : (purchase
              ? null
              : (c == _Case.cashOnly
                    ? total
                    : (partial ? paid - 40 : total - 40))),
    bankAmount: zero || unpaid || c == _Case.cashOnly
        ? null
        : (purchase ? null : 40),
    taxBreakdown: hasBreakdown
        ? const [TaxBreakdownLine(ratePercent: 16, taxable: 95, tax: 15.2)]
        : const [],
    hasLogo: c != _Case.noLogo && c != _Case.allEmpty,
  );
}

/// The sample statement (no extras, a full party row) with the case's changes.
PartyStatementSnapshot _statementFor(bool supplier, _Case c) {
  final base = sampleStatement(supplier: supplier);
  final extras = c == _Case.extras || c == _Case.extrasLimit;
  final limitOnly = c == _Case.extrasLimit;
  final empty = c == _Case.partyEmpty;
  return PartyStatementSnapshot(
    partyName: empty ? '' : base.partyName,
    partyCode: empty ? '' : base.partyCode,
    partyTaxNumber: empty ? null : base.partyTaxNumber,
    isSupplier: supplier,
    periodFrom: base.periodFrom,
    periodTo: base.periodTo,
    openingBalance: base.openingBalance,
    closingBalance: base.closingBalance,
    totalDebit: base.totalDebit,
    totalCredit: base.totalCredit,
    creditLimit: extras ? 5000 : 0,
    overdueAmount: extras && !limitOnly ? 120 : 0,
    outstandingPapers: extras && !limitOnly ? 300 : 0,
    ageingBuckets: extras && !limitOnly
        ? const {'0-30': 100, '31-60': 20}
        : const {},
    lines: base.lines,
  );
}

_Run _layout(String path, _Case c) {
  final design = readyDesignRows(File(path).readAsStringSync());
  final documentType = _documentType({
    'templateCategory': design.template.templateCategory,
  });
  final document = TemplateRenderPipeline.buildDocument(
    template: design.template,
    orderedElements: TemplatedInvoiceService.orderElementsForPrint(
      design.elements,
    ),
    tableSettings: design.tableSettings,
  );
  final statement = documentType == 'party_statement'
      ? _statementFor(path.contains('statement_supplier'), c)
      : null;
  final payload = _payload(documentType, c);
  final rows = TemplateRenderPipeline.buildRows(
    statement?.rowMaps ?? _items,
    document.table,
    payload.decimals,
  );
  final values = TemplateRenderPipeline.buildValues(
    document,
    payload,
    statement: statement,
  );
  return _Run(
    path,
    document,
    values,
    LayoutEngine.paginate(document: document, rows: rows, values: values),
    documentType,
  );
}

bool _overlap(PositionedElement a, PositionedElement b) =>
    a.xMm < b.xMm + b.wMm - .01 &&
    b.xMm < a.xMm + a.wMm - .01 &&
    a.yMm < b.yMm + b.hMm - .01 &&
    b.yMm < a.yMm + a.hMm - .01;

bool _inside(PositionedElement frame, PositionedElement e) =>
    frame.xMm <= e.xMm + .001 &&
    frame.yMm <= e.yMm + .001 &&
    frame.xMm + frame.wMm >= e.xMm + e.wMm - .001 &&
    frame.yMm + frame.hMm >= e.yMm + e.hMm - .001;

const _decoration = {ElementKind.rect, ElementKind.line, ElementKind.spacer};

/// What every variant must satisfy, whatever it hides: the rows and the totals
/// are there, nothing overlaps, every card still holds its content and nothing
/// leaves the page.
void _expectSound(_Run run, _Run full, String label) {
  final expectedRows = run.documentType == 'party_statement'
      ? 6
      : _items.length;
  expect(run.pages, hasLength(1), reason: label);
  expect(run.page.tables.single.rows, hasLength(expectedRows), reason: label);
  expect(
    run.keys,
    contains(
      run.documentType == 'party_statement' ? 'closing_balance' : 'total',
    ),
    reason: '$label: the total stays',
  );

  final shown = [
    for (final e in run.elements)
      if (!_decoration.contains(e.kind)) e,
  ];
  for (var i = 0; i < shown.length; i++) {
    for (var j = i + 1; j < shown.length; j++) {
      if (shown[i].band != shown[j].band) continue;
      expect(
        _overlap(shown[i], shown[j]),
        isFalse,
        reason: '$label: ${shown[i].id} overlaps ${shown[j].id}',
      );
    }
  }

  // A card that held an element in the full render still holds it.
  final byId = {for (final e in run.elements) e.id: e};
  for (final frame in full.elements.where((e) => e.kind == ElementKind.rect)) {
    for (final e in full.elements) {
      if (e.band != frame.band || e.kind == ElementKind.rect) continue;
      if (e.id == frame.id || !_inside(frame, e)) continue;
      final f = byId[frame.id];
      final m = byId[e.id];
      if (f == null || m == null) continue;
      expect(_inside(f, m), isTrue, reason: '$label: ${e.id} left ${frame.id}');
    }
  }

  // Bands above the table end before it; the totals start after it.
  final table = run.page.tables.single;
  for (final e in run.elements) {
    if (e.band == BandId.header ||
        e.band == BandId.info ||
        e.band == BandId.party) {
      expect(
        e.yMm + e.hMm,
        lessThanOrEqualTo(table.yMm + .01),
        reason: '$label: ${e.id} runs into the table',
      );
    }
    if (e.band == BandId.totals) {
      expect(
        e.yMm,
        greaterThanOrEqualTo(table.yMm + table.totalHeightMm - .01),
        reason: '$label: ${e.id} starts inside the table',
      );
    }
    expect(e.yMm, greaterThanOrEqualTo(-.001), reason: '$label: ${e.id}');
    expect(
      e.yMm + e.hMm,
      lessThanOrEqualTo(run.page.heightMm + .01),
      reason: '$label: ${e.id} leaves the page',
    );
  }
}

const _companyTokens = {
  'company_name_en',
  'company_address',
  'company_phone',
  'company_tax_number',
};

const _payTokens = {
  'cash_paid',
  'bank_paid',
  'paid_total',
  'remaining',
  'change',
};

/// The payment rows that carry a value in [c]: what the document owes or has
/// received, read from the payload itself.
Set<String> _expectedPayRows(String documentType, _Case c) {
  final p = _payload(documentType, c);
  bool has(double? v) => (v ?? 0) > 0.005;
  return {
    if (has(p.cashAmount)) 'cash_paid',
    if (has(p.bankAmount)) 'bank_paid',
    if (has(p.paid)) 'paid_total',
    if (has(p.remaining)) 'remaining',
  };
}

Iterable<TemplateElement> _designElements(_Run r) =>
    r.document.bands.expand((b) => b.elements);

/// Distinct tops (mm, ascending) of the payment value rows.
List<double> _payRowTops(Iterable<PositionedElement> elements) {
  final tops = <double>{
    for (final e in elements)
      if (e.band == BandId.totals && _payTokens.contains(e.contentKey)) e.yMm,
  }.toList()..sort();
  return tops;
}

void main() {
  final paths = generatedAllTemplates().keys.toList()..sort();

  test('all 42 ready designs are covered', () => expect(paths, hasLength(42)));

  for (final path in paths) {
    final id = path.split('/').last.replaceFirst('.json', '');
    final isStatement = path.contains('statement');
    group(id, () {
      late _Run full;
      setUpAll(() => full = _layout(path, _Case.full));

      test('full data: the reference prints every optional block', () {
        _expectSound(full, full, 'full');
        expect(
          full.elements.where((e) => e.kind == ElementKind.image),
          hasLength(1),
        );
        expect(full.keys, contains('company_name'));
        if (full.documentType != 'party_statement') {
          expect(full.inBand(BandId.party), isNotEmpty);
          expect(full.keys, contains('customer_name'));
        }
      });

      if (!isStatement) {
        test('cash customer: the party card is gone and leaves no gap', () {
          final run = _layout(path, _Case.cash);
          _expectSound(run, full, 'cash');
          expect(run.inBand(BandId.party), isEmpty);
          expect(
            run.keys.intersection({
              'customer_name',
              'customer_phone',
              'customer_address',
              'customer_tax_number',
              'notes',
            }),
            isEmpty,
          );
          final band = full.bandHeight(BandId.party);
          expect(band, greaterThan(10), reason: 'the card was a real block');
          expect(full.tableTop - run.tableTop, closeTo(band, .02));
          final infoBottom = run
              .inBand(BandId.info)
              .map((e) => e.yMm + e.hMm)
              .reduce((a, b) => a > b ? a : b);
          expect(
            run.tableTop - infoBottom,
            lessThan(6),
            reason: 'the table starts within a few mm of the meta block',
          );
          expect(
            planPage(run.page).length,
            lessThan(planPage(full.page).length),
          );
          if (run.thermal) {
            expect(full.page.heightMm - run.page.heightMm, closeTo(band, .02));
          }
        });

        test('only the phone is missing: no hole in the card', () {
          final run = _layout(path, _Case.noCustomerPhone);
          _expectSound(run, full, 'noCustomerPhone');
          expect(run.keys, isNot(contains('customer_phone')));
          expect(run.keys, contains('customer_name'));
          final frame = run
              .inBand(BandId.party)
              .firstWhere((e) => e.kind == ElementKind.rect);
          final lines = [
            for (final e in run.inBand(BandId.party))
              if (e.kind != ElementKind.rect) e,
          ]..sort((a, b) => a.yMm.compareTo(b.yMm));
          // Rows of the card follow each other: the next starts where the
          // previous one ends (halves of one row share their top).
          for (var i = 0; i + 1 < lines.length; i++) {
            final gap = lines[i + 1].yMm - lines[i].yMm;
            if (gap < .01) continue;
            // The designed spacing is up to 0.2 mm; a hole is a whole row.
            expect(gap - lines[i].hMm, lessThan(.5), reason: lines[i].id);
          }
          final bottom = lines
              .map((e) => e.yMm + e.hMm)
              .reduce((a, b) => a > b ? a : b);
          expect(frame.yMm + frame.hMm, greaterThanOrEqualTo(bottom - .001));
          expect(
            frame.yMm + frame.hMm - bottom,
            lessThan(6),
            reason: 'the frame wraps its lines, no empty slot inside',
          );
          final fullFrame = full
              .inBand(BandId.party)
              .firstWhere((e) => e.kind == ElementKind.rect);
          expect(frame.hMm, lessThanOrEqualTo(fullFrame.hMm + .001));
          if (run.thermal && full.keys.contains('customer_phone')) {
            expect(
              fullFrame.hMm - frame.hMm,
              greaterThan(3),
              reason: 'the phone row gives its height back to the frame',
            );
          }
        });
      }

      test('no company address / phone / tax number: no line, no hole', () {
        for (final c in [_Case.noCompany, _Case.noCompanyPhone]) {
          final run = _layout(path, c);
          _expectSound(run, full, c.name);
          final fullRows = full.elements
              .where((e) => _companyTokens.contains(e.contentKey))
              .length;
          final rows = [
            for (final e in run.elements)
              if (_companyTokens.contains(e.contentKey)) e,
          ]..sort((a, b) => a.yMm.compareTo(b.yMm));
          if (c == _Case.noCompanyPhone) {
            if (full.keys.contains('company_phone')) {
              expect(run.keys, isNot(contains('company_phone')));
              expect(run.keys, contains('company_address'));
            }
          } else {
            expect(
              run.keys.intersection({
                'company_address',
                'company_phone',
                'company_tax_number',
              }),
              isEmpty,
            );
            if (run.thermal && fullRows > 1) {
              expect(
                full.page.heightMm - run.page.heightMm,
                greaterThan(4),
                reason: 'the header gives its lines back',
              );
            }
          }
          for (var i = 0; i + 1 < rows.length; i++) {
            expect(
              rows[i + 1].yMm - rows[i].yMm,
              closeTo(rows[i].hMm, .02),
              reason:
                  '${c.name}: hole between ${rows[i].id} and ${rows[i + 1].id}',
            );
          }
          if (!run.thermal) {
            // The rule under the paged header never moves.
            final rule = full
                .inBand(BandId.header)
                .where((e) => e.kind == ElementKind.line);
            for (final line in rule) {
              expect(
                run.elements.firstWhere((e) => e.id == line.id).yMm,
                line.yMm,
              );
            }
          }
        }
      });

      test('no logo: no placeholder and no image', () {
        final run = _layout(path, _Case.noLogo);
        _expectSound(run, full, 'noLogo');
        expect(run.elements.where((e) => e.kind == ElementKind.image), isEmpty);
        expect(run.elements.where((e) => e.text.contains('الشعار')), isEmpty);
        expect(
          run.elements.length,
          full.elements.length - 1,
          reason: 'only the logo itself disappears',
        );
      });

      if (!isStatement) {
        test('invoice-meta rows with empty values print nothing', () {
          final run = _layout(path, _Case.noMeta);
          _expectSound(run, full, 'noMeta');
          const optional = {
            'cashier_name',
            'sale_type',
            'items_count',
            'total_quantity',
            'original_invoice_number',
          };
          expect(run.keys.intersection(optional), isEmpty);
          final removed = {
            for (final b in full.document.bands)
              for (final e in b.elements)
                if (b.id == BandId.info && optional.contains(e.contentKey))
                  e.contentKey,
          };
          // Every label still printed has its value next to it.
          final rowsByY = <int, int>{};
          for (final e in run.inBand(BandId.info)) {
            if (e.kind == ElementKind.rect) continue;
            rowsByY.update(
              (e.yMm * 20).round(),
              (n) => n + 1,
              ifAbsent: () => 1,
            );
          }
          for (final n in rowsByY.values) {
            expect(
              n.isEven,
              isTrue,
              reason: 'an orphan label in the meta card',
            );
          }
          if (run.thermal && removed.isNotEmpty) {
            expect(
              full.page.heightMm - run.page.heightMm,
              greaterThan(4),
              reason: 'the empty rows give their height back',
            );
          }
        });

        test('payments: unpaid keeps the card with one row; zero drops it', () {
          final tied = full.tiedTo('payments');
          if (tied.isEmpty) {
            // The document has no payment rows (purchase return): its card is
            // the signature block and must stay.
            expect(_layout(path, _Case.noPayments).keys, contains('total'));
            return;
          }
          final unpaid = _layout(path, _Case.unpaid);
          _expectSound(unpaid, full, 'unpaid');
          expect(unpaid.keys.intersection({'cash_paid', 'bank_paid'}), isEmpty);
          // An unpaid invoice still owes: «remaining» keeps the card. A return
          // refunds nothing in cash or bank and has no such row.
          final owes = full.document.bands.any(
            (b) => b.elements.any((e) => e.contentKey == 'remaining'),
          );
          expect(unpaid.keys.contains('remaining'), owes);
          expect(unpaid.ids.containsAll(tied), owes, reason: 'card stays');

          final zero = _layout(path, _Case.noPayments);
          _expectSound(zero, full, 'noPayments');
          expect(zero.ids.intersection(tied), isEmpty, reason: 'card gone');
          expect(
            zero.keys.intersection({
              'cash_paid',
              'bank_paid',
              'paid_total',
              'remaining',
              'change',
            }),
            isEmpty,
          );
          expect(zero.keys, contains('total'));
          if (zero.thermal) {
            expect(
              full.page.heightMm - zero.page.heightMm,
              greaterThan(10),
              reason: 'title and rows give their height back',
            );
            if (!owes) return;
            // The row left in «unpaid» sits right under the title.
            final title = unpaid.elements.firstWhere(
              (e) => tied.contains(e.id) && e.contentKey.isEmpty,
            );
            final remaining = unpaid.elements.firstWhere(
              (e) => e.contentKey == 'remaining',
            );
            expect(remaining.yMm - title.yMm, closeTo(title.hMm, .02));
          }
        });
      }

      if (!isStatement && _paged(path) && !path.contains('purchase_return')) {
        group('payment card on paged paper closes up on its own rows', () {
          final cases = [
            _Case.unpaid,
            _Case.cashOnly,
            _Case.full,
            _Case.partial,
          ];
          for (final c in cases) {
            test('${c.name}: card shrinks to the visible rows, no hole', () {
              final run = _layout(path, c);
              _expectSound(run, full, c.name);
              final expected = _expectedPayRows(run.documentType, c)
                  .intersection({
                    for (final e in _designElements(run))
                      if (_payTokens.contains(e.contentKey)) e.contentKey,
                  });
              final tied = run.tiedTo('payments');
              expect(tied, isNotEmpty);
              if (expected.isEmpty) {
                expect(run.ids.intersection(tied), isEmpty, reason: 'no card');
                return;
              }
              expect({
                for (final e in run.elements)
                  if (_payTokens.contains(e.contentKey)) e.contentKey,
              }, expected);

              final designTops = {
                for (final e in _designElements(run))
                  if (_payTokens.contains(e.contentKey))
                    (e.yMm * 100).round() / 100,
              }.toList()..sort();
              final pitch = designTops[1] - designTops[0];
              final designFrame = _designElements(run).firstWhere(
                (e) => e.kind == ElementKind.rect && tied.contains(e.id),
              );
              final frame = run.elements.firstWhere(
                (e) => e.kind == ElementKind.rect && tied.contains(e.id),
              );
              final title = run.elements.firstWhere(
                (e) =>
                    e.kind != ElementKind.rect &&
                    tied.contains(e.id) &&
                    e.contentKey.isEmpty,
              );
              final tops = _payRowTops(run.elements);
              expect(tops, hasLength(expected.length));

              // No hole: title → first row → … each one pitch apart at most.
              expect(tops.first - title.yMm, lessThanOrEqualTo(pitch + .05));
              for (var i = 0; i + 1 < tops.length; i++) {
                expect(
                  tops[i + 1] - tops[i],
                  closeTo(pitch, .05),
                  reason:
                      '${c.name}: hole between payment rows $i and ${i + 1}',
                );
              }
              // The card is exactly as tall as its designed height minus the
              // rows that are not printed, and still holds what is printed.
              final hidden = designTops.length - tops.length;
              expect(
                frame.hMm,
                closeTo(designFrame.hMm - hidden * pitch, .05),
                reason: '${c.name}: card height',
              );
              for (final e in run.elements) {
                if (e.band == BandId.totals &&
                    (_payTokens.contains(e.contentKey) || e.id == title.id)) {
                  expect(_inside(frame, e), isTrue, reason: e.id);
                }
              }

              // The totals panel and everything outside the payment stack keep
              // the reference positions (the payload's totals are the same).
              final payStack = {
                for (final e in _designElements(run))
                  if (e.boxStyle.stack == 'payments') e.id,
              };
              final byId = {for (final e in run.elements) e.id: e};
              var compared = 0;
              for (final e in full.elements) {
                if (e.band != BandId.totals || payStack.contains(e.id))
                  continue;
                if (tied.contains(e.id)) continue;
                final m = byId[e.id];
                if (m == null) continue;
                compared++;
                expect(
                  m.yMm,
                  closeTo(e.yMm, .01),
                  reason: '${c.name}: ${e.id}',
                );
                expect(
                  m.hMm,
                  closeTo(e.hMm, .01),
                  reason: '${c.name}: ${e.id}',
                );
              }
              expect(
                compared,
                greaterThan(3),
                reason: 'the panel was compared',
              );

              // What sits under the card (the tax summary) follows it up and
              // never overlaps it.
              final fullTops = _payRowTops(full.elements);
              final shift = (fullTops.length - tops.length) * pitch;
              final frameBottom = frame.yMm + frame.hMm;
              final below = [
                for (final d in _designElements(run))
                  if (d.boxStyle.stack == 'payments' &&
                      d.yMm >= designFrame.yMm + designFrame.hMm - .01 &&
                      byId.containsKey(d.id))
                    d,
              ];
              if (run.document.bands.any(
                (b) => b.elements.any((e) => e.contentKey == 'tax_breakdown'),
              )) {
                expect(below, isNotEmpty, reason: 'the tax summary follows');
              }
              for (final d in below) {
                final e = byId[d.id]!;
                final ref = full.elements.firstWhere((x) => x.id == d.id);
                expect(e.yMm, closeTo(ref.yMm - shift, .05), reason: e.id);
                expect(e.yMm, greaterThanOrEqualTo(frameBottom - .01));
              }
            });
          }

          test('a closed totals row does not move the payment card', () {
            final run = _layout(path, _Case.noDiscount);
            _expectSound(run, full, 'noDiscount');
            expect(run.keys, isNot(contains('discount')));
            final byId = {for (final e in run.elements) e.id: e};
            var compared = 0;
            for (final e in _designElements(run)) {
              if (e.boxStyle.stack != 'payments') continue;
              final ref = full.elements.where((x) => x.id == e.id);
              if (ref.isEmpty) continue;
              final m = byId[e.id]!;
              compared++;
              expect(m.yMm, closeTo(ref.first.yMm, .01), reason: e.id);
              expect(m.hMm, closeTo(ref.first.hMm, .01), reason: e.id);
            }
            expect(compared, greaterThan(3));
            // The panel itself closed the row: the total moved up.
            final total = byId.values.firstWhere(
              (e) => e.contentKey == 'total',
            );
            final before = full.elements.firstWhere((e) => e.id == total.id);
            expect(
              full.elements.any((e) => e.contentKey == 'discount'),
              run.documentType == 'sales_invoice',
            );
            if (run.documentType == 'sales_invoice') {
              expect(total.yMm, lessThan(before.yMm - 4));
            } else {
              expect(total.yMm, closeTo(before.yMm, .01));
            }
          });
        });
      }

      if (path.contains('/80mm/') || path.contains('/58mm/')) {
        test('roll: payment rows stay in the shared stack (unchanged)', () {
          final stacks = {
            for (final e in _designElements(full)) e.boxStyle.stack ?? '',
          };
          expect(stacks, isNot(contains('payments')));
          expect(stacks, isNot(contains('extras')));
          expect(
            _designElements(full)
                .where((e) => _payTokens.contains(e.contentKey))
                .every((e) => e.boxStyle.stack == 'financial'),
            isTrue,
            reason: 'payment rows share the totals stack on a roll',
          );
        });
      }

      if (isStatement) {
        group('statement: party row and extras collapse', () {
          final supplier = path.contains('supplier');
          final extraKeys = supplier
              ? {'outstanding_papers'}
              : {'ageing_buckets', 'credit_limit', 'overdue_amount'};

          test('empty extras: no frame, no line, the cards stay', () {
            final run = full;
            expect(run.keys.intersection(extraKeys), isEmpty);
            expect(run.ids.intersection(run.tiedTo('extras')), isEmpty);
            final cards = {'total_debit', 'total_credit', 'closing_balance'};
            expect(run.keys.containsAll(cards), isTrue);
            final totals = run.inBand(BandId.totals);
            final valueBottom = totals
                .where((e) => cards.contains(e.contentKey))
                .map((e) => e.yMm + e.hMm)
                .reduce((a, b) => a > b ? a : b);
            for (final e in totals) {
              expect(
                e.yMm + e.hMm,
                lessThanOrEqualTo(valueBottom + 2.5),
                reason: '${e.id} hangs below the balance cards',
              );
            }
          });

          test('full extras: every line inside one frame, cards unmoved', () {
            final run = _layout(path, _Case.extras);
            _expectSound(run, full, 'extras');
            expect(run.keys.containsAll(extraKeys), isTrue);
            final tied = run.tiedTo('extras');
            final frame = run
                .inBand(BandId.totals)
                .firstWhere(
                  (e) => e.kind == ElementKind.rect && tied.contains(e.id),
                );
            for (final e in run.inBand(BandId.totals)) {
              if (extraKeys.contains(e.contentKey)) {
                expect(_inside(frame, e), isTrue, reason: e.id);
              }
            }
            final lines = <double>{
              for (final e in run.inBand(BandId.totals))
                if (extraKeys.contains(e.contentKey)) e.yMm,
            }.toList()..sort();
            for (var i = 0; i + 1 < lines.length; i++) {
              expect(lines[i + 1] - lines[i], closeTo(5.5, .05));
            }
            final fullById = {for (final e in full.elements) e.id: e};
            for (final e in run.inBand(BandId.totals)) {
              final ref = fullById[e.id];
              if (ref == null) continue;
              expect(e.yMm, closeTo(ref.yMm, .01), reason: e.id);
            }
          });

          if (!supplier) {
            test('only the credit limit: the frame closes on one line', () {
              final run = _layout(path, _Case.extrasLimit);
              final all = _layout(path, _Case.extras);
              _expectSound(run, full, 'extrasLimit');
              expect(run.keys, contains('credit_limit'));
              expect(
                run.keys.intersection({'ageing_buckets', 'overdue_amount'}),
                isEmpty,
              );
              final tied = run.tiedTo('extras');
              PositionedElement frameOf(_Run r) => r
                  .inBand(BandId.totals)
                  .firstWhere(
                    (e) => e.kind == ElementKind.rect && tied.contains(e.id),
                  );
              final limit = run.elements.firstWhere(
                (e) => e.contentKey == 'credit_limit',
              );
              final ageing = all.elements.firstWhere(
                (e) => e.contentKey == 'ageing_buckets',
              );
              expect(limit.yMm, closeTo(ageing.yMm, .01), reason: 'no hole');
              expect(frameOf(all).hMm - frameOf(run).hMm, closeTo(5.5, .05));
              expect(_inside(frameOf(run), limit), isTrue);
            });
          }

          test('empty name / code / tax number: only those fields go', () {
            final run = _layout(path, _Case.partyEmpty);
            _expectSound(run, full, 'partyEmpty');
            expect(
              run.keys.intersection({'party_name', 'party_code'}),
              isEmpty,
            );
            expect(run.keys, contains('party_role'));
            // The statement header (title, period card, ledger, totals,
            // signatures) is still there and has not moved.
            expect(run.keys, contains('period_from'));
            expect(run.keys, contains('opening_balance'));
            expect(run.keys, contains('closing_balance'));
            final fullById = {for (final e in full.elements) e.id: e};
            for (final e in run.elements) {
              if (e.band != BandId.header && e.band != BandId.info) continue;
              expect(e.yMm, closeTo(fullById[e.id]!.yMm, .01), reason: e.id);
            }
            // The name row (7 mm) closed: the card, the role line and the
            // ledger table all moved up by it.
            final tied = run.tiedTo('party');
            PositionedElement frameOf(_Run r) => r
                .inBand(BandId.party)
                .firstWhere(
                  (e) => e.kind == ElementKind.rect && tied.contains(e.id),
                );
            expect(frameOf(full).hMm - frameOf(run).hMm, closeTo(7, .05));
            expect(full.tableTop - run.tableTop, closeTo(7, .05));
            final role = run.elements.firstWhere(
              (e) => e.contentKey == 'party_role',
            );
            expect(_inside(frameOf(run), role), isTrue);
            expect(
              role.yMm - frameOf(run).yMm,
              lessThan(2),
              reason: 'the role line sits at the top of the card',
            );
          });
        });
      }
      test('everything empty at once', () {
        final run = _layout(path, _Case.allEmpty);
        _expectSound(run, full, 'allEmpty');
        expect(run.elements.where((e) => e.kind == ElementKind.image), isEmpty);
        if (run.thermal) {
          expect(run.page.heightMm, lessThan(full.page.heightMm - 20));
        }
        if (!isStatement) expect(run.inBand(BandId.party), isEmpty);
      });
    });
  }
}
