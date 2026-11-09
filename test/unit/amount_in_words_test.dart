import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/amount_in_words.dart';

/// التفقيط — مبالغُ بالدينار الأردنيّ (٣ منازل: دينار/فلس) وغيره.
String jod(double v) => amountInWords(v, WordsCurrency.jod);

void main() {
  group('JOD تفقيط', () {
    test('owner example: 125.500', () {
      expect(
        jod(125.5),
        'فقط مئة وخمسة وعشرون ديناراً وخمسمئة فلس لا غير',
      );
    });

    test('zero', () {
      expect(jod(0), 'فقط صفر دينار لا غير');
    });

    test('one and two use singular-with-واحد and dual', () {
      expect(jod(1), 'فقط دينار واحد لا غير');
      expect(jod(2), 'فقط ديناران لا غير');
    });

    test('3–10 take the plural', () {
      expect(jod(3), 'فقط ثلاثة دنانير لا غير');
      expect(jod(10), 'فقط عشرة دنانير لا غير');
    });

    test('11–19 take the accusative singular', () {
      expect(jod(11), 'فقط أحد عشر ديناراً لا غير');
      expect(jod(12), 'فقط اثنا عشر ديناراً لا غير');
      expect(jod(19), 'فقط تسعة عشر ديناراً لا غير');
    });

    test('20–99 compose units before tens', () {
      expect(jod(20), 'فقط عشرون ديناراً لا غير');
      expect(jod(21), 'فقط واحد وعشرون ديناراً لا غير');
      expect(jod(99), 'فقط تسعة وتسعون ديناراً لا غير');
    });

    test('hundreds: exact hundreds drop the tanween, 200 is construct', () {
      expect(jod(100), 'فقط مئة دينار لا غير');
      expect(jod(200), 'فقط مئتا دينار لا غير');
      expect(jod(300), 'فقط ثلاثمئة دينار لا غير');
      expect(jod(900), 'فقط تسعمئة دينار لا غير');
      expect(jod(101), 'فقط مئة وواحد ديناراً لا غير');
    });

    test('thousands: ألف / ألفا / آلاف / ألفاً', () {
      expect(jod(1000), 'فقط ألف دينار لا غير');
      expect(jod(2000), 'فقط ألفا دينار لا غير');
      expect(jod(3000), 'فقط ثلاثة آلاف دينار لا غير');
      expect(jod(10000), 'فقط عشرة آلاف دينار لا غير');
      expect(jod(11000), 'فقط أحد عشر ألفاً دينار لا غير');
      expect(jod(100000), 'فقط مئة ألف دينار لا غير');
      expect(jod(200000), 'فقط مئتا ألف دينار لا غير');
      expect(
        jod(1125),
        'فقط ألف ومئة وخمسة وعشرون ديناراً لا غير',
      );
    });

    test('millions and billions', () {
      expect(jod(1000000), 'فقط مليون دينار لا غير');
      expect(jod(2000000), 'فقط مليونا دينار لا غير');
      expect(jod(3000000), 'فقط ثلاثة ملايين دينار لا غير');
      expect(jod(1500000), 'فقط مليون وخمسمئة ألف دينار لا غير');
      expect(jod(1000000000), 'فقط مليار دينار لا غير');
    });

    test('fils: singular, dual, plural, accusative', () {
      expect(jod(0.001), 'فقط فلس واحد لا غير');
      expect(jod(0.002), 'فقط فلسان لا غير');
      expect(jod(0.005), 'فقط خمسة فلوس لا غير');
      expect(jod(0.025), 'فقط خمسة وعشرون فلساً لا غير');
      expect(jod(0.5), 'فقط خمسمئة فلس لا غير');
    });

    test('dinars and fils are joined by و', () {
      expect(jod(1.001), 'فقط دينار واحد وفلس واحد لا غير');
      expect(jod(2.5), 'فقط ديناران وخمسمئة فلس لا غير');
    });

    test('binary-float noise does not leak into the fils', () {
      // 0.1 + 0.2 = 0.30000000000000004
      expect(jod(0.1 + 0.2), 'فقط ثلاثمئة فلس لا غير');
    });

    test('negative, NaN, infinite and over-range amounts give empty', () {
      expect(jod(-1), '');
      expect(jod(double.nan), '');
      expect(jod(double.infinity), '');
      expect(jod(1e13), '');
    });
  });

  group('other currencies', () {
    test('EGP uses جنيه / قرش with two decimals', () {
      final egp = WordsCurrency.fromCode('EGP');
      expect(
        amountInWords(15.5, egp),
        'فقط خمسة عشر جنيهاً وخمسون قرشاً لا غير',
      );
      expect(amountInWords(3, egp), 'فقط ثلاثة جنيهات لا غير');
    });

    test('currency code lookup is case-insensitive', () {
      expect(
        WordsCurrency.fromCode('jod').major.singular,
        WordsCurrency.jod.major.singular,
      );
    });

    test('unknown currency uses its Arabic name and a numeric fraction', () {
      final usd = WordsCurrency.fromCode('USD', nameAr: 'دولار أمريكي');
      expect(
        amountInWords(12.34, usd),
        'فقط اثنا عشر دولار أمريكي و34/100 لا غير',
      );
    });

    test('unknown currency without a name falls back to its code', () {
      final xyz = WordsCurrency.fromCode('XYZ');
      expect(amountInWords(5, xyz), 'فقط خمسة XYZ لا غير');
    });
  });
}
