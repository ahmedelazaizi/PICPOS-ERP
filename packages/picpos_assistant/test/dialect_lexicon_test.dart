import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

void main() {
  late LocalRetrievalEngine engine;
  setUpAll(() {
    engine = LocalRetrievalEngine(
        KbIndex.parse(File('../../assets/assistant/kb.json').readAsStringSync()));
  });

  List<String> concepts(String q) =>
      [for (final c in engine.analyze(q).concepts) c.token];

  List<String> altsOf(String q, String token) => engine
      .analyze(q)
      .concepts
      .firstWhere((c) => c.token == token)
      .alternatives;

  String stem(String w) => stemToken(normalizeArabic(w));

  group('honesty about native review', () {
    test('every group is marked as not reviewed by a native speaker', () {
      expect(kUnreviewedMarker, '[لم يراجعها متحدث أصلي]');
      expect(kSynonymGroups, isNotEmpty);
      for (final g in kSynonymGroups) {
        expect(g.nativeReviewed, isFalse, reason: g.terms.join('/'));
        expect(g.note, startsWith(kUnreviewedMarker), reason: g.terms.join('/'));
        expect(g.terms.length, greaterThanOrEqualTo(2));
      }
    });

    test('the source file declares each group through the marked constructor',
        () {
      final src = File('lib/src/dialect_lexicon.dart').readAsStringSync();
      final declared =
          RegExp(r'^  DialectGroup\.unreviewed\(', multiLine: true)
              .allMatches(src)
              .length;
      expect(declared, kSynonymGroups.length);
      expect(src, contains('[لم يراجعها متحدث أصلي]'));
    });
  });

  group('question words per dialect', () {
    test('how / where / why are recognised in every dialect', () {
      QuestionForm? form(String q) {
        final f = engine.analyze(q).forms;
        return f.length == 1 ? f.first : null;
      }

      for (final w in ['كيف', 'إزاي', 'شلون']) {
        expect(form('$w أقفل الشهر'), QuestionForm.how, reason: w);
      }
      for (final w in ['أين', 'فين', 'وين']) {
        expect(form('$w ميزان المراجعة'), QuestionForm.where, reason: w);
      }
      for (final w in ['لماذا', 'ليه', 'ليش']) {
        expect(form('$w رُفض الإقفال'), QuestionForm.why, reason: w);
      }
      for (final w in ['كم', 'كام', 'قديش', 'شگد']) {
        expect(form('$w مبيعات'), QuestionForm.quantity, reason: w);
      }
    });

    test('conjunction glued to a question word is split ("وأين")', () {
      final a = engine.analyze('من يمنح الصلاحيات وأين؟');
      expect(a.forms, contains(QuestionForm.where));
      expect(a.concepts.map((c) => c.token), isNot(contains('واين')));
    });

    test('question words, desire words and filler never become concepts', () {
      expect(concepts('عاوز أقفل الشهر'), ['اقفل', 'شهر']);
      expect(concepts('بدي أقفل الشهر لو سمحت'), ['اقفل', 'شهر']);
      expect(concepts('أريد أن أقفل الشهر'), ['اقفل', 'شهر']);
      expect(concepts('شلون أسوّي أقفل الشهر'), ['اقفل', 'شهر']);
      expect(concepts('هواية مشكلة ماكو حل'), ['مشكل', 'حل']);
    });

    test('light verbs ("فعّل", "أضيف", "ألاقي") do not count as concepts', () {
      expect(concepts('كيف أفعّل الفوترة'), ['فوتر']);
      expect(concepts('ألاقي ميزان المراجعة فين'), ['ميزان', 'مراجع']);
    });
  });

  group('synonym expansion', () {
    test('Levantine/Egyptian/Iraqi "close" reaches the MSA noun', () {
      final close = stem('إقفال');
      // «ب» الملتصقة تُحذف بوزن كامل (د-3ب): المفهوم «سكر» لا «بسكر».
      expect(altsOf('كيف بسكّر الشهر', 'سكر'), contains(close));
      expect(altsOf('تسكير الشهر', stem('تسكير')), contains(close));
      expect(altsOf('أقفل الشهر', 'اقفل'), contains(close));
    });

    test('the dialect form of "re-open" maps to the MSA phrase', () {
      final a = engine.analyze('كيف برجّع أفتح شهر مسكّر');
      final all = {for (final c in a.concepts) ...c.alternatives};
      expect(all, containsAll([stem('فتح'), stem('مقفل')]));
    });

    test('sales tax and VAT are interchangeable', () {
      final alts = altsOf('ضريبة المبيعات', stem('مبيعات'));
      expect(alts, contains(stem('مضافة')));
      expect(alts, contains('vat'));
    });

    test('customer/client and cost/كلفة', () {
      expect(altsOf('الزبون', stem('الزبون')), contains(stem('عميل')));
      expect(altsOf('الكلفة', stem('الكلفة')), contains(stem('تكلفة')));
    });

    test('give-permission verbs across dialects', () {
      expect(altsOf('ينطي صلاحيات', 'ينطي'), contains(stem('منح')));
      expect(altsOf('يدي صلاحيات', 'يدي'), contains(stem('منح')));
    });

    test('expansion never adds stop words or one-/two-letter tokens', () {
      for (final q in [
        'كيف أقفل الشهر', 'ضريبة المبيعات', 'نسخة احتياطية', 'باك اب',
      ]) {
        for (final c in engine.analyze(q).concepts) {
          for (final a in c.alternatives) {
            expect(a.length, greaterThanOrEqualTo(3), reason: '$q -> $a');
          }
        }
      }
    });

    test('expansion is deterministic and order-stable', () {
      final a = engine.analyze('شلون أقفل الشهر');
      final b = engine.analyze('شلون أقفل الشهر');
      expect([for (final c in a.concepts) '${c.token}:${c.alternatives}'],
          [for (final c in b.concepts) '${c.token}:${c.alternatives}']);
    });
  });
}
