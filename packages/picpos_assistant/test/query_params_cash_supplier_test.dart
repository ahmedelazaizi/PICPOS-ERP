// «مورد نقدي»/«المورد النقدي»: مورِّد نظامي اسمه كذلك، مماثل لـ«عميل نقدي»؛
// وكلمة «نقدي» وحدها تبقى عامة مرفوضة. ساعة ثابتة 2026-03-18.
import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

final DateTime _now = DateTime(2026, 3, 18);

String _party(String q) {
  final e = extract(q, _now);
  return '${e.party?.raw ?? '-'}/${e.partyKind ?? '-'}';
}

void main() {
  group('مورد نقدي ⇒ الطرف', () {
    for (final q in [
      'كشف حساب المورد نقدي',
      'كشف حساب المورد النقدي',
      'كشف حساب مورد نقدي',
      'كشف حساب مورد النقدي',
      'كشف حساب مورد نقدي من أول الشهر',
      'كشف المورد النقدي هذا الشهر',
    ]) {
      test(q, () => expect(_party(q), 'مورد نقدي/supplier'));
    }

    test('الفترة تُستخرج مع الطرف', () {
      final a = extract('كشف حساب مورد نقدي من أول الشهر', _now);
      expect(a.period?.kind, AssistantPeriodKind.monthToDate);
      expect(a.period?.from, DateTime(2026, 3, 1));
      expect(a.period?.to, DateTime(2026, 3, 18, 23, 59, 59));
      final b = extract('كشف المورد النقدي هذا الشهر', _now);
      expect(b.period?.kind, AssistantPeriodKind.thisMonth);
      expect(b.residualQuestion, 'كشف المورد');
    });
  });

  group('لا تغيّر في الحالات الأخرى', () {
    test('نقدي وحدها ما زالت مرفوضة', () {
      for (final q in ['نقدي', 'كشف حساب نقدي', 'كشف نقدي هذا الشهر']) {
        expect(extract(q, _now).party, isNull, reason: q);
      }
    });
    test('مورد وحدها بلا اسم', () {
      expect(extract('كشف حساب مورد', _now).party, isNull);
      expect(extract('المورد', _now).party, isNull);
    });
    test('عميل نقدي كما هي', () {
      expect(_party('كشف حساب عميل نقدي'), 'عميل نقدي/customer');
      expect(_party('كشف حساب العميل النقدي'), 'عميل نقدي/customer');
    });
    test('مورد باسم حقيقي كما هو', () {
      expect(_party('كشف حساب المورد شركة النور'), 'شركة النور/supplier');
    });
    test('الكلمات العامة الأخرى مرفوضة للمورد', () {
      for (final q in ['كشف حساب المورد جديد', 'كشف حساب المورد كل']) {
        expect(extract(q, _now).party, isNull, reason: q);
      }
    });
  });

  group('الجواب يصل إلى كشف حساب المورد', () {
    late LocalRetrievalEngine engine;
    setUpAll(() {
      final kb = File('../../assets/assistant/kb.json').readAsStringSync();
      engine = LocalRetrievalEngine(KbIndex.parse(kb));
    });
    for (final q in [
      'كشف حساب المورد نقدي',
      'كشف حساب المورد النقدي',
      'كشف حساب مورد نقدي من أول الشهر',
      'كشف المورد النقدي هذا الشهر',
    ]) {
      test(q, () {
        final a = engine.answer(
            q,
            AssistantContext(
                userPermissions: goldenPermissions('admin', engine.index),
                now: kGoldenNow));
        expect(a.citations.first.cardId, 'report.supplier_statement');
        expect(a.action?.reportId, 'sup_statement');
        expect(a.action?.party?.raw, 'مورد نقدي');
        expect(a.action?.partyKind, 'supplier');
      });
    }
  });
}