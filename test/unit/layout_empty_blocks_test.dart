// Empty blocks (`hideWhenEmpty` + `group`): a frame, label or title that exists
// only for the values of its group disappears with them; an elastic frame
// shrinks by the rows hidden inside it. Without the flags nothing changes.

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/element_box_style.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';

const _w = 60.0;

TemplateElement _value(
  String key,
  double y, {
  String stack = 'party',
  String? group = 'party',
  double h = 5,
}) => TemplateElement(
  id: key,
  contentKey: key,
  xMm: 2,
  yMm: y,
  wMm: _w - 4,
  hMm: h,
  labelAr: key,
  boxStyle: ElementBoxStyle(stack: stack, group: group),
);

TemplateElement _frame({
  String? stack = 'party',
  String group = 'party',
  double h = 21,
}) => TemplateElement(
  id: 'frame',
  contentKey: '',
  xMm: 0,
  yMm: 0,
  wMm: _w,
  hMm: h,
  kind: ElementKind.rect,
  boxStyle: ElementBoxStyle(
    stack: stack,
    group: group,
    hideWhenEmpty: true,
    fillHex: '#FFFFFF',
    borderHex: '#000000',
    borderWidth: 0.4,
  ),
);

/// frame 0–21 holding name (1–6), phone (6–11), address (11–16), tax (16–21).
List<TemplateElement> _card({String? stack = 'party'}) => [
  _frame(stack: stack),
  _value('name', 1, stack: stack ?? 'party'),
  _value('phone', 6, stack: stack ?? 'party'),
  _value('address', 11, stack: stack ?? 'party'),
  _value('tax', 16, stack: stack ?? 'party'),
];

TemplateDocument _doc(
  List<TemplateElement> party, {
  bool thermal = true,
  double partyHeight = 24,
  List<TemplateElement> after = const [],
}) => TemplateDocument(
  paper: thermal
      ? PaperSpec.continuous(widthMm: 72, margins: const MarginsMm.all(2))
      : const PaperSpec(widthMm: 148, heightMm: 210, margins: MarginsMm.all(2)),
  bands: [
    TemplateBand(id: BandId.party, heightMm: partyHeight, elements: party),
    TemplateBand(
      id: BandId.totals,
      heightMm: 10,
      elements: [
        const TemplateElement(
          id: 'after',
          contentKey: '',
          xMm: 0,
          yMm: 0,
          wMm: 40,
          hMm: 5,
          labelAr: 'after',
        ),
        ...after,
      ],
    ),
  ],
);

const _full = {
  'name': 'A',
  'phone': '1',
  'address': 'B',
  'tax': '2',
  'after': 'x',
};

Map<String, PositionedElement> _placed(List<PositionedPage> pages) => {
  for (final e in pages.first.elements) e.id: e,
};

List<PositionedPage> _run(TemplateDocument doc, Map<String, String> values) =>
    LayoutEngine.paginate(document: doc, rows: const [], values: values);

void main() {
  group('a card with data prints as designed', () {
    test('every value present: no shift, the frame keeps its height', () {
      final p = _placed(_run(_doc(_card()), _full));
      expect(p['frame']!.hMm, 21);
      expect(p['tax']!.yMm - p['name']!.yMm, closeTo(15, .001));
      expect(p['after']!.yMm - p['frame']!.yMm, closeTo(24, .001));
    });
  });

  group('the whole card collapses when its values are empty', () {
    const empty = {'after': 'x'};

    test('frame and every line vanish', () {
      final p = _placed(_run(_doc(_card()), empty));
      expect(p.keys, ['after']);
    });

    test('thermal: the band gives back all of its height', () {
      final page = _run(_doc(_card()), empty).single;
      final full = _run(_doc(_card()), _full).single;
      expect(full.heightMm - page.heightMm, closeTo(24, .001));
      expect(_placed([page])['after']!.yMm, closeTo(2, .001));
    });

    test('paged paper also gives the band back (opt-in through the flag)', () {
      final doc = _doc(_card(), thermal: false);
      final empty0 = _placed(_run(doc, empty));
      final full0 = _placed(_run(doc, _full));
      expect(full0['after']!.yMm - empty0['after']!.yMm, closeTo(24, .001));
    });
  });

  group('partial data: no holes and a frame that fits', () {
    test('only the name: the frame shrinks to name + padding', () {
      final p = _placed(_run(_doc(_card()), {'name': 'A', 'after': 'x'}));
      expect(p['frame']!.hMm, closeTo(21 - 15, .001));
      expect(p.containsKey('phone'), isFalse);
      expect(p['after']!.yMm, closeTo(2 + 24 - 15, .001));
    });

    test('name missing, phone present: the phone moves into the name slot', () {
      final p = _placed(
        _run(_doc(_card()), {'phone': '1', 'tax': '2', 'after': 'x'}),
      );
      expect(p['phone']!.yMm, closeTo(2 + 1, .001));
      expect(p['tax']!.yMm - p['phone']!.yMm, closeTo(5, .001));
      expect(p['frame']!.hMm, closeTo(21 - 10, .001));
      final frame = p['frame']!;
      for (final id in ['phone', 'tax']) {
        expect(
          p[id]!.yMm + p[id]!.hMm,
          lessThanOrEqualTo(frame.yMm + frame.hMm + .001),
        );
      }
    });

    test('a hole in the middle closes', () {
      final p = _placed(
        _run(_doc(_card()), {'name': 'A', 'tax': '2', 'after': 'x'}),
      );
      expect(p['tax']!.yMm - p['name']!.yMm, closeTo(5, .001));
      expect(p['frame']!.hMm, closeTo(21 - 10, .001));
    });

    test('paged paper: the band shrinks with the frame', () {
      final doc = _doc(_card(), thermal: false);
      final p = _placed(_run(doc, {'name': 'A', 'after': 'x'}));
      final full = _placed(_run(doc, _full));
      expect(full['after']!.yMm - p['after']!.yMm, closeTo(15, .001));
    });
  });

  group('titles and labels tied to a group', () {
    List<TemplateElement> block() => [
      const TemplateElement(
        id: 'title',
        contentKey: '',
        xMm: 0,
        yMm: 0,
        wMm: _w,
        hMm: 5,
        labelAr: 'details',
        boxStyle: ElementBoxStyle(
          stack: 'pay',
          group: 'pay',
          hideWhenEmpty: true,
        ),
      ),
      _value('cash', 5, stack: 'pay', group: 'pay'),
      _value('bank', 10, stack: 'pay', group: 'pay'),
    ];

    test('no payment value: the title goes and the rows below move up', () {
      final p = _placed(_run(_doc(block(), partyHeight: 15), {'after': 'x'}));
      expect(p.keys, ['after']);
    });

    test('one payment value keeps the title and closes the hole', () {
      final p = _placed(
        _run(_doc(block(), partyHeight: 15), {'bank': '5', 'after': 'x'}),
      );
      expect(p['title']!.yMm, closeTo(2, .001));
      expect(p['bank']!.yMm, closeTo(7, .001), reason: 'cash slot closed');
      expect(p['after']!.yMm, closeTo(2 + 10, .001));
    });

    test('a title tied to a group that has no value elements is hidden', () {
      final p = _placed(
        _run(
          _doc([
            const TemplateElement(
              id: 'title',
              contentKey: '',
              xMm: 0,
              yMm: 0,
              wMm: _w,
              hMm: 5,
              labelAr: 'orphan',
              boxStyle: ElementBoxStyle(group: 'nobody', hideWhenEmpty: true),
            ),
          ]),
          {'after': 'x'},
        ),
      );
      expect(p.containsKey('title'), isFalse);
    });
  });

  group('a stack only moves its own members and the unstacked', () {
    test('an element of another stack stays where it was designed', () {
      final card = [
        _value('a', 0, stack: 'company', group: null),
        _value('b', 5, stack: 'company', group: null),
        _value('c', 10, stack: 'company', group: null),
        _value('rule', 16, stack: 'rule', group: null, h: 1),
        _value(
          'free',
          18,
          stack: 'x',
          group: null,
        ).copyWith(boxStyle: const ElementBoxStyle()),
      ];
      final p = _placed(
        _run(_doc(card, partyHeight: 24), {
          'a': '1',
          'c': '3',
          'rule': 'r',
          'free': 'f',
          'after': 'x',
        }),
      );
      expect(p['c']!.yMm - p['a']!.yMm, closeTo(5, .001), reason: 'b closed');
      expect(p['rule']!.yMm, closeTo(2 + 16, .001), reason: 'pinned');
      expect(p['free']!.yMm, closeTo(2 + 18 - 5, .001), reason: 'unstacked');
    });
  });

  group('without the flags nothing changes', () {
    test('a frame without hideWhenEmpty is always printed', () {
      final card = [
        const TemplateElement(
          id: 'frame',
          contentKey: '',
          xMm: 0,
          yMm: 0,
          wMm: _w,
          hMm: 21,
          kind: ElementKind.rect,
        ),
        _value('name', 1, group: null),
      ];
      final p = _placed(_run(_doc(card), {'after': 'x'}));
      expect(p['frame']!.hMm, 21);
    });
  });

  test('hideWhenEmpty and group survive the storage round trip', () {
    const style = ElementBoxStyle(
      stack: 'party',
      group: 'party',
      hideWhenEmpty: true,
    );
    expect(style.isDefault, isTrue, reason: 'layout flags are not decoration');
    expect(style.isPlain, isFalse);
    final back = ElementBoxStyle.fromStorage(
      extraStyles: '{"stack":"party","group":"party","hideWhenEmpty":true}',
    );
    expect(back.hideWhenEmpty, isTrue);
    expect(back.group, 'party');
    expect(back.stack, 'party');
    expect(back.toJson(), style.toJson());
    expect(
      ElementBoxStyle.fromStorage(extraStyles: '{"group":""}').group,
      isNull,
    );
  });
}
