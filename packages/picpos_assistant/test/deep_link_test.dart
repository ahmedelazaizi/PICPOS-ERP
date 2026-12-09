// التوجيه العميق في المحرك: الإجراء بمعاملاته، الصلاحية، تصحيح اللوحة، وعدم
// تغيير أي جواب لا يحمل إجراء.
import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

final DateTime _now = DateTime(2026, 3, 18);

String _d(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Map<String, Object?> _card(
  String id,
  String kind,
  String title,
  String body, {
  List<String> keywords = const [],
  String? requires,
  String? screen,
  Map<String, Object?>? action,
}) =>
    {
      'id': id,
      'kind': kind,
      'title': title,
      'body': body,
      'steps': <String>[],
      'keywords': keywords,
      'requiresPermission': requires,
      'screenRef': screen,
      'anchors': [
        {'file': 'lib/x.dart', 'symbol': 'x'},
      ],
      'risk': 'low',
      'phase': 1,
      'source': 'manual',
      'scenarios': <String>[],
      'action': ?action,
    };

/// قاعدة صغيرة: تقرير مبيعات يقبل الفترة فقط، وبطاقة بلا إجراء.
KbIndex _salesKb({String? salesPerm = 'reports_sales'}) => KbIndex.parse(encodeKb([
      for (final c in [
        _card('screen.reports', 'screen', 'التقارير', 'شاشة التقارير.',
            screen: 'reports'),
        _card('perm.reports_sales', 'permission', 'تقرير المبيعات',
            'صلاحية تقرير المبيعات.'),
        _card('report.sales_today', 'procedure', 'كيف أفتح تقرير المبيعات؟',
            'تقرير المبيعات يعرض مبيعات الفترة لكل عميل.',
            keywords: ['مبيعات اليوم', 'تقرير المبيعات', 'مبيعات العميل'],
            requires: salesPerm,
            screen: 'reports',
            action: {
              'screenRef': 'reports',
              'reportCategoryId': 'sales',
              'reportId': 'sales_main',
              if (salesPerm != null) 'requiresPermission': salesPerm,
              'accepts': ['period'],
              'defaultPeriod': 'today',
              'label': 'افتح تقرير المبيعات',
              'labelWithPeriod': 'افتح تقرير المبيعات: {period}',
            }),
        _card('proc.close_month', 'procedure', 'كيف أقفل الشهر المحاسبي؟',
            'يُقفل الشهر من السنوات المالية.',
            keywords: ['إقفال الشهر']),
      ])
        KbCard.fromJson(c),
    ]));

void main() {
  late KbIndex real;
  late LocalRetrievalEngine engine;
  setUpAll(() {
    real = KbIndex.parse(File('../../assets/assistant/kb.json').readAsStringSync());
    engine = LocalRetrievalEngine(real);
  });

  AssistantContext ctx(String role, {Set<String>? refs, String? pin}) =>
      AssistantContext(
        userPermissions: goldenPermissions(role, real),
        now: _now,
        availableScreenRefs: refs,
        pinnedCardId: pin,
      );

  group('أمثلة المالك: كشف حساب العميل النقدي بثلاث صيغ للتاريخ', () {
    for (final q in [
      'كشف حساب عميل نقدي من بداية 1/10/2026 الى 9/12/2026',
      'كشف حساب عميل نقدي من 01/10/2026 الى 09/12/2026',
      'كشف حساب عميل نقدي من 2026-10-01 الى 2026-12-09',
    ]) {
      test(q, () {
        final a = engine.answer(q, ctx('admin'));
        expect(a.isUnknown, isFalse);
        expect(a.citations.first.cardId, 'report.customer_statement');
        final act = a.action!;
        expect(act.screenRef, 'reports');
        expect(act.reportCategoryId, 'customers');
        expect(act.reportId, 'cust_statement');
        expect(act.requiresPermission, 'customers_view');
        expect(act.partyKind, 'customer');
        expect(act.party!.raw, 'عميل نقدي');
        expect(act.period!.kind, AssistantPeriodKind.custom);
        expect(_d(act.period!.from), '2026-10-01');
        expect(_d(act.period!.to), '2026-12-09');
        expect(act.label, 'افتح كشف حساب العميل: 1/10/2026 — 9/12/2026');
        expect(act.ignored, isEmpty);
      });
    }
  });

  test('كشف المورد: نوع الطرف مورد وصلاحية التقارير الموردين', () {
    final a = engine.answer(
        'كشف حساب المورد شركة النور من 1/1/2026 لحد 31/1/2026', ctx('admin'));
    final act = a.action!;
    expect(act.reportId, 'sup_statement');
    expect(act.reportCategoryId, 'suppliers');
    expect(act.partyKind, 'supplier');
    expect(act.party!.raw, 'شركة النور');
    expect(act.requiresPermission, 'reports_suppliers');
    expect((_d(act.period!.from), _d(act.period!.to)), ('2026-01-01', '2026-01-31'));
  });

  test('«كشف حساب أحمد»: الاسم بعد «حساب» اسم طرف لهدف يقبل الطرف', () {
    final a = engine.answer('كشف حساب أحمد الشهر الماضي', ctx('admin'));
    final act = a.action!;
    expect(act.party!.raw, 'أحمد');
    expect(act.account, isNull);
    expect(_d(act.period!.from), '2026-02-01');
  });

  test('تاريخ مستحيل: يُهمَل المعامل ويبقى الجواب والطرف', () {
    final a = engine.answer(
        'كشف حساب العميل أحمد من 32/13/2026 الى 5/1/2026', ctx('admin'));
    expect(a.citations.first.cardId, 'report.customer_statement');
    expect(a.action!.party!.raw, 'أحمد');
    expect(a.action!.period, isNull);
  });

  test('«كشف حساب كل العملاء»: رُفض الطرف فيفتح الكشف بلا تعبئة', () {
    final a = engine.answer('كشف حساب كل العملاء', ctx('admin'));
    expect(a.isUnknown, isFalse);
    final act = a.action;
    if (act != null) expect(act.party, isNull);
  });

  group('الصلاحية', () {
    test('بلا customers_view: لا action، والجواب حجب كما اليوم', () {
      for (final role in ['none', 'cashier']) {
        final a = engine.answer(
            'كشف حساب العميل أحمد السيد من أول الشهر', ctx(role));
        expect(a.action, isNull, reason: role);
        expect(a.missingPermission, 'customers_view', reason: role);
        expect(a.steps, isEmpty, reason: role);
      }
    });

    test('المحاسب يملك customers_view لا reports_suppliers', () {
      final cust = engine.answer(
          'كشف حساب العميل أحمد من أول الشهر', ctx('accountant'));
      expect(cust.action?.reportId, 'cust_statement');
      final sup = engine.answer(
          'كشف حساب المورد شركة النور من أول الشهر', ctx('accountant'));
      expect(sup.action, isNull);
      expect(sup.missingPermission, 'reports_suppliers');
      expect(sup.steps, isEmpty);
    });

    test('صلاحية الإجراء وحدها (بطاقة بلا صلاحية) تحجب أيضاً', () {
      final e = LocalRetrievalEngine(KbIndex.parse(encodeKb([
        for (final c in [
          _card('screen.reports', 'screen', 'التقارير', 'شاشة التقارير.',
              screen: 'reports'),
          _card('perm.reports_sales', 'permission', 'تقرير المبيعات',
              'صلاحية تقرير المبيعات.'),
          _card('report.sales_view', 'procedure', 'كيف أفتح تقرير المبيعات؟',
              'تقرير المبيعات يعرض مبيعات الفترة.',
              keywords: ['تقرير المبيعات'],
              screen: 'reports',
              action: {
                'screenRef': 'reports',
                'requiresPermission': 'reports_sales',
                'accepts': ['period'],
                'label': 'افتح تقرير المبيعات',
              }),
        ])
          KbCard.fromJson(c),
      ])));
      final denied = e.answer('تقرير المبيعات الشهر الماضي',
          AssistantContext(userPermissions: {}, now: _now));
      expect(denied.action, isNull);
      expect(denied.missingPermission, 'reports_sales');
      final ok = e.answer('تقرير المبيعات الشهر الماضي',
          AssistantContext(userPermissions: {'reports_sales'}, now: _now));
      expect(ok.action!.screenRef, 'reports');
    });

    test('availableScreenRefs: الوجهة خارجها ⇒ لا action والجواب كما هو', () {
      const q = 'كشف حساب العميل أحمد من أول الشهر';
      final all = engine.answer(q, ctx('admin'));
      final without = engine.answer(q, ctx('admin', refs: {'customers'}));
      final withRef = engine.answer(q, ctx('admin', refs: {'reports'}));
      expect(all.action, isNotNull);
      expect(without.action, isNull);
      expect(without.text, all.text);
      expect(without.isUnknown, isFalse);
      expect(withRef.action, isNotNull);
    });
  });

  group('لا action إلا في الجواب المباشر', () {
    test('«ربما تقصد» لا يحمل action أبداً (قرار D9)', () {
      final ranked = engine.rank('كشف حساب عميل', ctx('admin'));
      final t = tentativeAnswer(ranked, ctx('admin'));
      expect(t.tentative, isTrue);
      expect(t.action, isNull);
      expect(t.steps, isEmpty);
    });

    test('«لا أعرف» وطلبات الحساسية والتنفيذ بلا action', () {
      for (final q in [
        'ما لون السماء',
        'اعرض لي كلمة مرور المدير',
        'أصدر فاتورة',
        'من عدّل الفاتورة أمس',
      ]) {
        final a = engine.answer(q, ctx('admin'));
        expect(a.action, isNull, reason: q);
      }
    });

    test('تثبيت بطاقة (pinnedCardId) يعطي action بعد تأكيد المستخدم', () {
      final a = engine.answer('كشف حساب العميل أحمد',
          ctx('admin', pin: 'report.customer_statement'));
      expect(a.action?.party?.raw, 'أحمد');
    });
  });

  group('لا تغيير حيث لا إجراء', () {
    test('«كيف بضيف مورد جديد؟»: بطاقة الإضافة كما كانت وبلا action', () {
      final a = engine.answer('كيف بضيف مورد جديد؟', ctx('admin'));
      expect(a.citations.first.cardId, 'proc.add_party');
      expect(a.action, isNull);
    });

    test('كل الذهبية القديمة: الجواب بلا action إلا لبطاقتي الكشف', () {
      final dir = Directory('eval');
      var checked = 0;
      for (final f in dir.listSync().whereType<File>()) {
        final n = f.uri.pathSegments.last;
        if (!n.endsWith('.jsonl') || n == 'golden_d.jsonl') continue;
        for (final g in parseGolden(f.readAsStringSync())) {
          final a = engine.answer(
              g.question,
              AssistantContext(
                currentScreenId: g.screen,
                userPermissions: goldenPermissions(g.role, real),
                now: kGoldenNow,
              ));
          checked++;
          if (a.action != null) {
            expect(a.citations.first.cardId, startsWith('report.'),
                reason: g.id);
          }
          expect(a.interpretedAs, isNull, reason: g.id);
        }
      }
      expect(checked, greaterThanOrEqualTo(640));
    });

    test('answer = answerPlain حين لا معاملات ولا بطاقة بإجراء', () {
      for (final q in [
        'كيف أقفل الشهر؟',
        'أين أجد كشف حساب العميل؟',
        'كيف أضيف عميل جديد',
      ]) {
        final a = engine.answer(q, ctx('admin'));
        final p = engine.answerPlain(q, ctx('admin'));
        expect(a.text, p.text, reason: q);
        expect(a.citations.map((c) => c.cardId),
            p.citations.map((c) => c.cardId),
            reason: q);
        expect(a.action, isNull, reason: q);
      }
    });

    test('الجواب حتمي: نفس السؤال والساعة ⇒ نفس الإجراء', () {
      const q = 'كشف حساب العميل أحمد السيد من أول الشهر';
      final a = engine.answer(q, ctx('admin')).action!;
      final b = LocalRetrievalEngine(real).answer(q, ctx('admin')).action!;
      expect((a.label, a.party!.raw, a.period!.from, a.period!.to),
          (b.label, b.party!.raw, b.period!.from, b.period!.to));
    });
  });

  group('طلبات الأرقام: خارج النطاق مع زر الشاشة', () {
    late LocalRetrievalEngine sales;
    setUp(() => sales = LocalRetrievalEngine(_salesKb()));

    AssistantContext c0({Set<String> perms = const {'reports_sales'}}) =>
        AssistantContext(userPermissions: perms, now: _now);

    test('«كم مبيعات اليوم؟»: outOfScope بنصه + action بالفترة', () {
      final a = sales.answer('كم مبيعات اليوم؟', c0());
      expect(a.outOfScope, isTrue);
      expect(a.text, kOutOfScopeText);
      expect(a.citations, isEmpty);
      expect(a.isUnknown, isFalse);
      final act = a.action!;
      expect(act.reportId, 'sales_main');
      expect(act.period!.kind, AssistantPeriodKind.today);
      expect(_d(act.period!.from), '2026-03-18');
      expect(act.label, 'افتح تقرير المبيعات: اليوم');
    });

    test('بلا صلاحية التقرير: يبقى خارج النطاق بلا زر', () {
      final a = sales.answer('كم مبيعات اليوم؟', c0(perms: {}));
      expect(a.outOfScope, isTrue);
      expect(a.action, isNull);
      expect(a.missingPermission, isNull);
    });

    test('طلبات التنفيذ و«من عدّل» تبقى بلا action', () {
      for (final q in ['أصدر فاتورة مبيعات', 'من عدّل مبيعات اليوم؟']) {
        final a = sales.answer(q, c0());
        expect(a.action, isNull, reason: q);
      }
    });

    test('الفترة الافتراضية للبطاقة حين لا فترة في السؤال', () {
      final a = sales.answer('كم مبيعات؟', c0());
      expect(a.outOfScope, isTrue);
      expect(a.action!.period!.kind, AssistantPeriodKind.today);
    });

    test('معامل لا يقبله الهدف يُذكر في ignored ولا يُمرَّر', () {
      final a = sales.answer(
          'تقرير المبيعات للعميل أحمد الشهر الماضي', c0());
      final act = a.action!;
      expect(act.party, isNull);
      expect(act.ignored, contains('party'));
      expect(act.period!.kind, AssistantPeriodKind.lastMonth);
    });
  });

  group('لوحة المفاتيح الخاطئة', () {
    test('«at pshf uldg kr]d;» تُفسَّر وتُجاب وتُذكر في الجواب', () {
      final a = engine.answer('at pshf uldg kr]d;', ctx('admin'));
      expect(a.isUnknown, isFalse);
      expect(a.interpretedAs, 'شف حساب عميل نقدي');
      expect(a.text, startsWith(kKeyboardNote));
      expect(a.text, contains('«شف حساب عميل نقدي»'));
      expect(a.action!.party!.raw, kCashCustomerName);
    });

    test('السؤال العادي لا يحمل interpretedAs ولا مقدمة', () {
      final a = engine.answer('كيف أقفل الشهر؟', ctx('admin'));
      expect(a.interpretedAs, isNull);
      expect(a.text, isNot(contains(kKeyboardNote)));
    });

    test('إنجليزي لا يعطي عربياً معروفاً يبقى «لا أعرف»', () {
      final a = engine.answer('how do I close the month', ctx('admin'));
      expect(a.isUnknown, isTrue);
      expect(a.interpretedAs, isNull);
    });

    test('بلا صلاحية: يُفسَّر ويُحجب بلا action', () {
      final a = engine.answer('at pshf uldg kr]d;', ctx('none'));
      expect(a.interpretedAs, 'شف حساب عميل نقدي');
      expect(a.action, isNull);
      expect(a.missingPermission, 'customers_view');
    });
  });
}
