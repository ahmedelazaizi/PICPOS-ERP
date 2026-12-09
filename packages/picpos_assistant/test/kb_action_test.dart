// عقد `action` في البطاقة (kb schema 2): تحقق صارم، ترتيب مفاتيح ثابت، توافق.
import 'dart:convert';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

Map<String, Object?> _action([Map<String, Object?> patch = const {}]) => {
      'screenRef': 'reports',
      'reportCategoryId': 'customers',
      'reportId': 'cust_statement',
      'requiresPermission': 'customers_view',
      'accepts': ['period', 'party'],
      'partyKind': 'customer',
      'defaultPeriod': 'thisMonth',
      'label': 'افتح كشف حساب العميل',
      'labelWithPeriod': 'افتح كشف حساب العميل: {period}',
      ...patch,
    };

Map<String, Object?> _card({Object? action}) => {
      'id': 'report.demo',
      'kind': 'procedure',
      'title': 'عنوان',
      'body': 'نص',
      'steps': <String>[],
      'keywords': <String>['كلمة'],
      'requiresPermission': null,
      'screenRef': null,
      'anchors': <Object?>[
        {'file': 'lib/a.dart', 'symbol': 'Foo'},
      ],
      'risk': 'low',
      'phase': 1,
      'source': 'manual',
      'scenarios': <String>[],
      'action': ?action,
    };

KbCard _cardWith(Object? action) => KbCard.fromJson(_card(action: action));

void main() {
  test('schema version 2 and a v1 document is refused', () {
    expect(kbSchemaVersion, 2);
    final d = jsonDecode(encodeKb([KbCard.fromJson(_card())]))
        as Map<String, Object?>;
    d['kbSchemaVersion'] = 1;
    expect(() => KbIndex.fromJson(d), throwsA(isA<KbFormatException>()));
  });

  test('a card without action serializes exactly as before (no new key)', () {
    final c = KbCard.fromJson(_card());
    expect(c.action, isNull);
    expect(c.toJson().containsKey('action'), isFalse);
  });

  test('action round trips with a fixed key order', () {
    final c = _cardWith(_action());
    final j = c.toJson();
    expect(j.keys.last, 'action');
    expect((j['action'] as Map).keys.toList(), [
      'screenRef', 'reportCategoryId', 'reportId', 'requiresPermission',
      'accepts', 'partyKind', 'defaultPeriod', 'label', 'labelWithPeriod',
    ]);
    expect(KbCard.fromJson(j).toJson(), j);
  });

  test('action feeds the content hash', () {
    final a = kbContentHash([_cardWith(_action())]);
    final b = kbContentHash([_cardWith(_action({'reportId': 'sup_statement'}))]);
    final none = kbContentHash([KbCard.fromJson(_card())]);
    expect({a, b, none}.length, 3);
  });

  group('strict validation', () {
    final bad = <String, Map<String, Object?>>{
      'unknown key': _action({'extra': 1}),
      'accepts outside the closed set': _action({'accepts': ['period', 'color']}),
      'duplicate accepts': _action({'accepts': ['party', 'party']}),
      'bad partyKind': _action({'partyKind': 'employee'}),
      'reportId without category': _action({'reportCategoryId': null}),
      'bad screenRef shape': _action({'screenRef': 'Not A Screen'}),
      'bad defaultPeriod': _action({'defaultPeriod': 'custom'}),
      'labelWithPeriod without placeholder':
          _action({'labelWithPeriod': 'افتح الكشف'}),
      'missing label': _action({'label': null}),
    };
    bad.forEach((name, a) {
      test(name, () {
        expect(() => _cardWith(a), throwsA(isA<KbFormatException>()));
      });
    });
    test('action must be an object', () {
      expect(() => _cardWith('reports'), throwsA(isA<KbFormatException>()));
    });

    test('the closed accepts set is exactly the documented one', () {
      expect(kActionAccepts,
          {'period', 'asOf', 'party', 'account', 'product', 'warehouse', 'tab'});
      expect(kActionPartyKinds, {'customer', 'supplier'});
    });
  });

  group('loader cross-checks', () {
    KbCard c(String id, KbKind kind,
            {String? screen, String? perm, KbAction? action}) =>
        KbCard(
          id: id,
          kind: kind,
          title: 't $id',
          body: 'b $id',
          keywords: const [],
          requiresPermission: perm,
          screenRef: screen,
          anchors: const [KbAnchor(file: 'lib/a.dart', symbol: 'X')],
          risk: KbRisk.low,
          phase: 1,
          source: KbSource.manual,
          scenarios: const [],
          action: action,
        );

    KbAction act({String screen = 'reports', String? perm}) => KbAction(
          screenRef: screen,
          label: 'افتح',
          requiresPermission: perm,
        );

    test('a known screen and permission load', () {
      final idx = KbIndex.parse(encodeKb([
        c('screen.reports', KbKind.screen, screen: 'reports'),
        c('perm.customers_view', KbKind.permission),
        c('report.x', KbKind.procedure,
            action: act(perm: 'customers_view')),
      ]));
      expect(idx.byId('report.x')!.action!.screenRef, 'reports');
    });

    test('an action to an unknown screen is rejected', () {
      expect(
          () => KbIndex.parse(encodeKb([
                c('screen.reports', KbKind.screen, screen: 'reports'),
                c('report.x', KbKind.procedure, action: act(screen: 'nowhere')),
              ])),
          throwsA(isA<KbFormatException>()));
    });

    test('an action permission without a permission card is rejected', () {
      expect(
          () => KbIndex.parse(encodeKb([
                c('screen.reports', KbKind.screen, screen: 'reports'),
                c('report.x', KbKind.procedure, action: act(perm: 'ghost')),
              ])),
          throwsA(isA<KbFormatException>()));
    });
  });

  test('the answer contract is optional everywhere (compat)', () {
    const a = AssistantAnswer(text: 'x');
    expect(a.action, isNull);
    expect(a.interpretedAs, isNull);
    const u = AssistantAnswer.unknown();
    expect(u.action, isNull);
    expect(u.interpretedAs, isNull);
    const c = AssistantContext();
    expect(c.now, isNull);
    expect(c.availableScreenRefs, isNull);
    final copy = a.copyWith(interpretedAs: 'y');
    expect(copy.text, 'x');
    expect(copy.interpretedAs, 'y');
    expect(copy.action, isNull);
  });

  test('FakeAssistantEngine still answers with no action', () async {
    final e = FakeAssistantEngine(answers: {'إقفال': FakeAssistantEngine.sample()});
    final a = await e.ask('إقفال الشهر', const AssistantContext());
    expect(a.action, isNull);
    expect(a.interpretedAs, isNull);
    expect(a.suggestedScreenRef, 'fiscalYear');
  });
}
