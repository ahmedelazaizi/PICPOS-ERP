import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:picpos_assistant/src/attached_baa.dart';
import 'package:test/test.dart';

/// الجذوع الأولى للمفاهيم (بلا البدائل).
List<String> _tokens(LocalRetrievalEngine e, String q) =>
    [for (final c in e.analyze(q).concepts) c.token];

void main() {
  late LocalRetrievalEngine real;
  setUpAll(() {
    final f = File('../../assets/assistant/kb.json');
    real = LocalRetrievalEngine(KbIndex.parse(f.readAsStringSync()));
  });

  group('attached baa is a joining form (full weight, not an alternative)', () {
    test('Jordanian present-tense verbs lose the attached baa', () {
      expect(_tokens(real, 'كيف برجّع فاتورة بيع'), contains('رجع'));
      expect(_tokens(real, 'كيف برجّع فاتورة بيع'), isNot(contains('برجع')));
      expect(_tokens(real, 'كيف بعدّل فاتورة محفوظة'), contains('عدل'));
      expect(_tokens(real, 'كيف بحوّل بضاعة لفرع'), contains('حول'));
      expect(_tokens(real, 'كيف بسوّي جرد'), isNot(contains('بسوي')));
    });

    test('generic verbs behind the baa are stop words, not concepts', () {
      final t = _tokens(real, 'كيف بعمل فاتورة');
      expect(t, isNot(contains('بعمل')));
      expect(t, isNot(contains('عمل')));
      expect(t, contains('فاتور'));
    });

    test('«بدي/بده/بدك/بدنا/بدون» are stop words', () {
      for (final w in ['بدي', 'بده', 'بدك', 'بدنا', 'بدون']) {
        expect(_tokens(real, 'كيف $w أقفل الشهر'), isNot(contains(w)),
            reason: w);
      }
      expect(_tokens(real, 'بدك تقفل الشهر كيف'), isNot(contains('بدك')));
    });
  });

  group('words with an original baa are never stripped', () {
    // إن اعتُبر كل ما عدا الكلمة نفسها «معروفاً» فالحماية وحدها تمنع الحذف.
    const rootWords = [
      'بيع', 'بنك', 'بطاقة', 'باركود', 'بضاعة', 'بيان', 'بيانات', 'برنامج',
      'بند', 'بنود', 'بريد', 'باسورد', 'بحث', 'بدل', 'بعد', 'بدء', 'بداية',
      'بلد', 'بنزين', 'بصمة', 'بقية', 'بناء', 'بلاغ', 'بائع', 'بوابة',
    ];
    test('explicit list stays intact even when the remainder looks known', () {
      for (final w in rootWords) {
        final stem = stemToken(normalizeArabic(w));
        expect(stripAttachedBaa(stem, (s) => s == stem ? 0 : 5), stem,
            reason: w);
      }
    });

    test('through the engine: the concept keeps its baa', () {
      for (final w in ['بنك', 'بطاقة', 'باركود', 'بضاعة', 'برنامج', 'بنود']) {
        final stem = stemToken(normalizeArabic(w));
        expect(_tokens(real, 'كيف أطبع $w'), contains(stem), reason: w);
      }
    });
  });

  group('stripAttachedBaa rules', () {
    int freq(String s) => const {'عمل': 10, 'طبع': 10, 'فاتور': 10}[s] ?? 0;

    test('drops the baa only when the remainder is known', () {
      expect(stripAttachedBaa('بعمل', freq), 'عمل');
      expect(stripAttachedBaa('بفاتور', freq), 'فاتور');
      expect(stripAttachedBaa('بزرنك', freq), 'بزرنك');
    });

    test('drops baa plus the second present-tense letter (بتطبع)', () {
      expect(stripAttachedBaa('بتطبع', freq), 'طبع');
    });

    test('a word more frequent than its remainder keeps its baa', () {
      expect(stripAttachedBaa('بعمل', (s) => s == 'بعمل' ? 20 : 10), 'بعمل');
      expect(stripAttachedBaa('بعمل', (s) => s == 'بعمل' ? 3 : 10), 'عمل');
    });

    test('short and non-Arabic tokens are untouched', () {
      expect(stripAttachedBaa('بعد', (s) => 9), 'بعد');
      expect(stripAttachedBaa('bank', (s) => 9), 'bank');
    });
  });
  group('protected behaviour is unchanged', () {
    test('data requests still out of scope', () {
      for (final q in ['كم مبيعات أمس؟', 'من أكبر مدين؟']) {
        expect(real.answer(q, const AssistantContext()).outOfScope, isTrue,
            reason: q);
      }
    });

    test('Jordanian how-to still reaches the right card', () {
      final a = real.answer('كيف برجّع فاتورة بيع؟',
          const AssistantContext(userPermissions: {'sales_return'}));
      expect(a.citations, isNotEmpty);
    });
  });
}
