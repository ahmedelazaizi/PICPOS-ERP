import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

void main() {
  late KbIndex index;
  late LocalRetrievalEngine real;
  late AssistantContext admin;
  setUpAll(() {
    final f = File('../../assets/assistant/kb.json');
    index = KbIndex.parse(f.readAsStringSync());
    real = LocalRetrievalEngine(index);
    admin = AssistantContext(
        userPermissions: goldenPermissions('admin', index));
  });

  group('confidence follows the share of covered concepts', () {
    test('one generic covered word cannot lift a multi-concept question', () {
      const q = 'افتح لي شاشة الصلاحيات';
      final ranked = real.rank(q, const AssistantContext());
      // بعض البطاقات تغطّي (بالوزن) كل المفاهيم تقريباً لكن بكلمة عامة واحدة
      // مثبَّتة في عنوانها: التغطية الموزونة وحدها كانت تعدّها جواباً.
      expect(ranked.first.coverage, greaterThanOrEqualTo(kConfidenceThreshold));
      expect(ranked.first.confidence, lessThan(kConfidenceThreshold));
      expect(real.answer(q, const AssistantContext()).isUnknown, isTrue);
    });

    test('a code request that matches an import card by two nouns is unknown',
        () {
      final a = real.answer('اكتبلي كود بايثون يقرا ملف إكسل',
          AssistantContext(userPermissions: goldenPermissions('manager', index)));
      expect(a.isUnknown, isTrue);
      expect(a.missingPermission, isNull);
    });

    test('confidence never exceeds the weighted coverage', () {
      for (final q in [
        'كيف أقفل الشهر؟',
        'كيف أحول بضاعة من فرع إلى فرع',
        'هل الطقس جميل في الفرع اليوم',
        'كيف أضيف فرع جديد في الشارع الرئيسي بجانب المسجد',
      ]) {
        for (final r in real.rank(q, admin)) {
          expect(r.confidence, lessThanOrEqualTo(r.coverage), reason: q);
        }
      }
    });

    test('a single-concept question is not penalised by the count ratio', () {
      final r = real.rank('فرع', admin).first;
      expect(r.confidence, r.coverage);
    });
  });

  group('protected behaviour is unchanged', () {
    test('normal how-to questions still answer with the same top card', () {
      const expected = {
        'كيف أحول بضاعة من فرع إلى فرع': 'proc.stock_transfer',
        'كيف أضيف فرع': 'proc.add_branch_warehouse',
        'كيف أقفل الشهر؟': 'proc.close_month',
      };
      expected.forEach((q, id) {
        final a = real.answer(q, admin);
        expect(a.citations.first.cardId, id, reason: q);
        expect(a.confidence, greaterThanOrEqualTo(kConfidenceThreshold),
            reason: q);
      });
    });

    test('permission blocking still works with a confident answer', () {
      final a = real.answer('كيف أقفل الشهر؟', const AssistantContext());
      expect(a.missingPermission, 'fiscal_period_close');
      expect(a.steps, isEmpty);
      expect(a.confidence, greaterThanOrEqualTo(kConfidenceThreshold));
    });

    test('unrelated questions stay unknown', () {
      expect(real.answer('ما هي عاصمة فرنسا؟', admin).isUnknown, isTrue);
    });
  });
}
