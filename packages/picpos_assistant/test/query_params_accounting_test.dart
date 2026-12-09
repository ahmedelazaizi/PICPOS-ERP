// استخراج الحساب والفترات المحاسبية (ج2/ج3): «كشف حساب البنك الأهلي»،
// «حركة حساب الصندوق»، «آخر/نهاية الشهر»، وتوجيه الحساب إلى دفتر الأستاذ
// بينما يبقى «كشف حساب العميل X» طرفاً. الساعة 2026-03-18.
import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

final DateTime _now = DateTime(2026, 3, 18);

String _d(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _p(AssistantPeriod? p) =>
    p == null ? '-' : '${p.kind.name}:${_d(p.from)}..${_d(p.to)}';

void main() {
  group('الحساب (account)', () {
    for (final c in <(String, String?, String?, String)>[
      ('كشف حساب البنك الأهلي من أول الشهر', 'البنك الأهلي',
          'monthToDate:2026-03-01..2026-03-18', 'كشف حساب'),
      ('حركة حساب الصندوق', 'الصندوق', '-', 'حركة حساب'),
      ('دفتر الأستاذ لحساب المبيعات', 'المبيعات', '-', 'دفتر الأستاذ لحساب'),
      ('كشف حساب الصندوق الشهر الماضي', 'الصندوق',
          'lastMonth:2026-02-01..2026-02-28', 'كشف حساب'),
      ('ورّيني حساب البنك الأهلي', 'البنك الأهلي', '-', 'ورّيني حساب'),
    ]) {
      test(c.$1, () {
        final e = extract(c.$1, _now);
        expect(e.account?.raw, c.$2);
        expect(e.party, isNull, reason: 'حسابٌ لا طرف');
        expect(_p(e.period), c.$3);
        expect(e.residualQuestion, c.$4);
      });
    }

    test('«كشف حساب العميل X» يبقى طرفاً لا حساباً (لم تتغيّر قاعدة الطرف)', () {
      final e = extract('كشف حساب العميل أحمد', _now);
      expect(e.party?.raw, 'أحمد');
      expect(e.partyKind, 'customer');
      expect(e.account, isNull);
    });

    test('«كشف حساب لأحمد» طرفٌ كذلك', () {
      final e = extract('كشف حساب لأحمد الشهر اللي فات', _now);
      expect(e.party?.raw, 'أحمد');
      expect(e.account, isNull);
    });

    test('التطبيع يحفظ النصَّ الخام كما كُتب (الشاشة تبحث به)', () {
      final e = extract('كشف حساب البنك الاهلي', _now);
      expect(e.account?.raw, 'البنك الاهلي');
      expect(e.account?.normalized, 'البنك الاهلي');
    });

    test('looksLikeAccountName: أسماءُ الدليل الشائعة لا أسماءُ الأشخاص', () {
      expect(looksLikeAccountName('البنك الاهلي'), isTrue);
      expect(looksLikeAccountName('الصندوق'), isTrue);
      expect(looksLikeAccountName('مبيعات'), isTrue);
      expect(looksLikeAccountName('احمد'), isFalse);
      expect(looksLikeAccountName(''), isFalse);
    });
  });

  group('آخر/نهاية الشهر ⇒ asOf (لا يُقصّ إلى اليوم)', () {
    for (final c in <(String, String)>[
      ('الميزانية العمومية في آخر الشهر', 'asOf:2026-03-01..2026-03-31'),
      ('الميزانية العمومية في نهاية الشهر', 'asOf:2026-03-01..2026-03-31'),
      ('الميزانية العمومية لحد آخر الشهر', 'asOf:2026-03-01..2026-03-31'),
      ('المركز المالي لعند نهاية الشهر الماضي', 'asOf:2026-02-01..2026-02-28'),
      ('الميزانية في آخر الشهر اللي فات', 'asOf:2026-02-01..2026-02-28'),
      ('الميزانية آخر هالشهر', 'asOf:2026-03-01..2026-03-31'),
    ]) {
      test(c.$1, () => expect(_p(extract(c.$1, _now).period), c.$2));
    }

    test('«نهاية الشهر الماضي» أطول من «نهاية الشهر»: يفوز الأطول', () {
      final e = extract('الميزانية في نهاية الشهر الماضي', _now);
      expect(e.period?.label, 'حتى 28/2/2026');
      expect(e.residualQuestion, 'الميزانية في');
    });

    test('في يناير: الشهر الماضي هو ديسمبر السنة السابقة', () {
      final e = extract('الميزانية في نهاية الشهر الماضي', DateTime(2026, 1, 10));
      expect(_p(e.period), 'asOf:2025-12-01..2025-12-31');
    });
  });

  group('«مال» العراقية تسقط مع الفترة المجاورة', () {
    test('ميزان المراجعة مال الشهر الماضي', () {
      final e = extract('ميزان المراجعة مال الشهر الماضي', _now);
      expect(_p(e.period), 'lastMonth:2026-02-01..2026-02-28');
      expect(e.residualQuestion, 'ميزان المراجعة');
    });
  });

  group('الإجراء من المحرك (kb.json) بساعة ثابتة', () {
    late LocalRetrievalEngine engine;
    late Set<String> admin;
    setUpAll(() {
      final index =
          KbIndex.parse(File('../../assets/assistant/kb.json').readAsStringSync());
      engine = LocalRetrievalEngine(index);
      admin = goldenPermissions('admin', index);
    });

    AssistantAnswer ask(String q, {Set<String>? perms, Set<String>? screens}) =>
        engine.answer(
            q,
            AssistantContext(
                userPermissions: perms ?? admin,
                now: _now,
                availableScreenRefs: screens));

    test('كشف حساب البنك الأهلي من أول الشهر ⇒ دفتر الأستاذ لا كشف عميل', () {
      final a = ask('كشف حساب البنك الأهلي من أول الشهر');
      expect(a.citations.first.cardId, 'report.account_ledger');
      expect(a.action?.screenRef, 'generalLedger');
      expect(a.action?.account?.raw, 'البنك الأهلي');
      expect(a.action?.party, isNull);
      expect(_p(a.action?.period), 'monthToDate:2026-03-01..2026-03-18');
      expect(a.action?.requiresPermission, 'settings_view');
    });

    test('كشف حساب العميل أحمد يبقى كشف عميل (reports/cust_statement)', () {
      final a = ask('كشف حساب العميل أحمد من أول الشهر');
      expect(a.action?.reportId, 'cust_statement');
      expect(a.action?.party?.raw, 'أحمد');
      expect(a.action?.account, isNull);
    });

    test('«كشف حساب أحمد» (اسمٌ غير معروف الصنف) يبقى طرفاً كما كان', () {
      final a = ask('كشف حساب أحمد من أول الشهر');
      expect(a.action?.reportId, 'cust_statement');
      expect(a.action?.party?.raw, 'أحمد');
    });

    test('ميزان المراجعة لشهر مارس ⇒ trialBalance بفترة 1/3–31/3 (لا قصّ)', () {
      final a = ask('ميزان المراجعة لشهر مارس');
      expect(a.action?.screenRef, 'trialBalance');
      expect(a.action?.tab, isNull);
      expect(_p(a.action?.period), 'month:2026-03-01..2026-03-31');
    });

    test('قائمة الدخل للربع الأول ⇒ financialStatements/incomeStatement', () {
      final a = ask('قائمة الدخل للربع الأول');
      expect(a.action?.screenRef, 'financialStatements');
      expect(a.action?.tab, 'incomeStatement');
      expect(_p(a.action?.period), 'quarter:2026-01-01..2026-03-31');
    });

    test('الميزانية في آخر الشهر ⇒ balanceSheet بتاريخٍ واحدٍ (asOf)', () {
      final a = ask('الميزانية العمومية في آخر الشهر');
      expect(a.action?.tab, 'balanceSheet');
      expect(a.action?.period?.kind, AssistantPeriodKind.asOf);
      expect(_d(a.action!.period!.to), '2026-03-31');
    });

    test('التدفقات النقدية ⇒ cashFlows', () {
      final a = ask('التدفقات النقدية للربع الأول');
      expect(a.action?.tab, 'cashFlows');
    });

    test('محاسبٌ بلا customers_view: السؤالُ بتاريخين يبقى دفترَ أستاذ لا حجبَ كشف العميل', () {
      final a = ask('كشف حساب البنك الأهلي من 1/1/2026 إلى 31/1/2026',
          perms: const {'reports_view', 'settings_view'});
      expect(a.missingPermission, isNull);
      expect(a.citations.first.cardId, 'report.account_ledger');
      expect(a.action?.screenRef, 'generalLedger');
      expect(a.action?.account?.raw, 'البنك الأهلي');
    });

    test('بطاقات المحاسبة risk=medium ولا واحدةٌ high ولا low', () {
      for (final id in const [
        'report.trial_balance_period',
        'report.income_statement',
        'report.balance_sheet',
        'report.cash_flows',
        'report.account_ledger',
      ]) {
        final c = engine.index.byId(id)!;
        expect(c.risk, KbRisk.medium, reason: id);
        expect(c.action, isNotNull, reason: id);
        expect(c.requiresPermission, c.action!.requiresPermission, reason: id);
      }
    });

    test('الصلاحية الناقصة: لا action ويُعاد حجبٌ باسم الصلاحية', () {
      final a = ask('ميزان المراجعة لشهر مارس',
          perms: const {'pos_access'});
      expect(a.action, isNull);
      expect(a.missingPermission, 'reports_view');
      final g = ask('كشف حساب البنك الأهلي من أول الشهر',
          perms: const {'reports_view'});
      expect(g.action, isNull);
      expect(g.missingPermission, 'settings_view');
    });

    test('شاشةٌ خارج المتاح ⇒ لا action (الباقة)', () {
      final a = ask('ميزان المراجعة لشهر مارس', screens: const {'reports'});
      expect(a.action, isNull);
    });
  });
}
