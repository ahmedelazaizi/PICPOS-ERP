// G5 — collapsible stacks: hidden rows free their slot, the rest moves up.
// No `stack` flag => nothing moves (historic behaviour).

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/element_box_style.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_collapse.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';

TemplateElement _row(
  String key,
  double y, {
  String? stack = 'totals',
  String? condition,
  bool hideWhenZero = false,
  double h = 6,
}) => TemplateElement(
  id: key,
  contentKey: key,
  xMm: 0,
  yMm: y,
  wMm: 60,
  hMm: h,
  labelAr: key,
  condition: condition,
  boxStyle: ElementBoxStyle(stack: stack, hideWhenZero: hideWhenZero),
);

/// subtotal 0 · discount 6.5 · tax 13 · delivery 19.5 · total 26 (pitch 6.5).
List<TemplateElement> _block({String? stack = 'totals'}) => [
  _row('subtotal', 0, stack: stack),
  _row('discount', 6.5, stack: stack, hideWhenZero: true),
  _row('tax', 13, stack: stack),
  _row('delivery', 19.5, stack: stack, condition: 'delivery > 0'),
  _row('total', 26, stack: stack),
];

TemplateDocument _doc(List<TemplateElement> els, {bool thermal = true}) =>
    TemplateDocument(
      paper: thermal
          ? PaperSpec.continuous(widthMm: 72, margins: const MarginsMm.all(2))
          : const PaperSpec(
              widthMm: 148,
              heightMm: 210,
              margins: MarginsMm.all(2),
            ),
      bands: [
        TemplateBand(id: BandId.totals, heightMm: 32.5, elements: els),
        const TemplateBand(
          id: BandId.footer,
          heightMm: 5,
          elements: [
            TemplateElement(
              id: 'thanks',
              contentKey: '',
              xMm: 0,
              yMm: 0,
              wMm: 60,
              hMm: 5,
              labelAr: 'thanks',
            ),
          ],
        ),
      ],
    );

Map<String, PositionedElement> _placed(List<PositionedPage> pages) => {
  for (final e in pages.first.elements) e.id: e,
};

const _full = {
  'subtotal': '100',
  'discount': '5',
  'tax': '14',
  'delivery': '20',
  'total': '129',
};

void main() {
  group('hidden rows leave no hole', () {
    test('everything shown: designed positions', () {
      final p = _placed(
        LayoutEngine.paginate(document: _doc(_block()), rows: [], values: _full),
      );
      expect(p['tax']!.yMm - p['discount']!.yMm, closeTo(6.5, .001));
      expect(p['total']!.yMm - p['subtotal']!.yMm, closeTo(26, .001));
    });

    test('discount 0: the rows below move up by one slot, no gap', () {
      final p = _placed(
        LayoutEngine.paginate(
          document: _doc(_block()),
          rows: [],
          values: {..._full, 'discount': '0.00'},
        ),
      );
      expect(p.containsKey('discount'), isFalse);
      // consecutive shown rows are exactly one pitch (6.5) apart
      expect(p['tax']!.yMm - p['subtotal']!.yMm, closeTo(6.5, .001));
      expect(p['delivery']!.yMm - p['tax']!.yMm, closeTo(6.5, .001));
      expect(p['total']!.yMm - p['delivery']!.yMm, closeTo(6.5, .001));
    });

    test('two hidden rows (discount 0, delivery condition false) both close up', () {
      final p = _placed(
        LayoutEngine.paginate(
          document: _doc(_block()),
          rows: [],
          values: {..._full, 'discount': '', 'delivery': '0'},
        ),
      );
      expect(p.keys, containsAll(['subtotal', 'tax', 'total']));
      expect(p['tax']!.yMm - p['subtotal']!.yMm, closeTo(6.5, .001));
      expect(p['total']!.yMm - p['tax']!.yMm, closeTo(6.5, .001));
    });

    test('a hidden last row pulls up what follows the block', () {
      double footer(Map<String, String> v) => LayoutEngine.paginate(
        document: _doc(_block()),
        rows: [],
        values: v,
      ).first.elements.firstWhere((e) => e.id == 'thanks').yMm;
      final full = footer(_full);
      final lastHidden = footer({..._full, 'total': ''});
      // the last row owns its own height (6 mm), not a pitch
      expect(full - lastHidden, closeTo(6, .001));
    });
    test('Arabic-Indic zero is zero', () {
      expect(isEmptyOrZeroValue('٠٫٠٠'), isTrue);
      expect(isEmptyOrZeroValue('0.00'), isTrue);
      expect(isEmptyOrZeroValue('  '), isTrue);
      expect(isEmptyOrZeroValue('5.00'), isFalse);
      expect(isEmptyOrZeroValue('N/A'), isFalse);
    });
  });

  group('band height', () {
    double footerTop(List<PositionedPage> pages) =>
        pages.first.elements.firstWhere((e) => e.id == 'thanks').yMm;

    test('thermal: the band shrinks, the footer follows', () {
      final full = footerTop(
        LayoutEngine.paginate(document: _doc(_block()), rows: [], values: _full),
      );
      final collapsed = footerTop(
        LayoutEngine.paginate(
          document: _doc(_block()),
          rows: [],
          values: {..._full, 'discount': '0', 'delivery': '0'},
        ),
      );
      expect(full - collapsed, closeTo(13, .001), reason: 'two 6.5 mm slots');
    });

    test('thermal page gets shorter by the freed slots', () {
      final full = LayoutEngine.paginate(
        document: _doc(_block()),
        rows: [],
        values: _full,
      ).single.heightMm;
      final collapsed = LayoutEngine.paginate(
        document: _doc(_block()),
        rows: [],
        values: {..._full, 'discount': '0', 'delivery': '0'},
      ).single.heightMm;
      expect(full - collapsed, closeTo(13, .001));
    });

    test('paged paper keeps the designed band height (stable A4/A5)', () {
      final full = footerTop(
        LayoutEngine.paginate(
          document: _doc(_block(), thermal: false),
          rows: [],
          values: _full,
        ),
      );
      final collapsed = footerTop(
        LayoutEngine.paginate(
          document: _doc(_block(), thermal: false),
          rows: [],
          values: {..._full, 'discount': '0'},
        ),
      );
      expect(collapsed, full);
    });
  });

  test('without a stack nothing moves even when a row is hidden', () {
    final p = _placed(
      LayoutEngine.paginate(
        document: _doc(_block(stack: null)),
        rows: [],
        values: {..._full, 'discount': ''},
      ),
    );
    expect(p['tax']!.yMm - p['subtotal']!.yMm, closeTo(13, .001));
    expect(p['total']!.yMm - p['subtotal']!.yMm, closeTo(26, .001));
  });

  test('stack and hideWhenZero survive ElementBoxStyle storage round trip', () {
    const style = ElementBoxStyle(stack: 'totals', hideWhenZero: true);
    expect(style.isDefault, isTrue, reason: 'layout flags are not decoration');
    expect(style.isPlain, isFalse);
    final back = ElementBoxStyle.fromStorage(
      extraStyles: '{"stack":"totals","hideWhenZero":true}',
    );
    expect(back.stack, 'totals');
    expect(back.hideWhenZero, isTrue);
    expect(back.toJson(), style.toJson());
    expect(ElementBoxStyle.fromStorage(extraStyles: '{broken').isPlain, isTrue);
  });
}
