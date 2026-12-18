// د2: الحساب العشري ومعادلات المجاميع لـJoFotara (الدليل v1.5 ص18-19 و39-42).
// الأمثلة F3/F5/F7/F8 منسوخة نصاً في test/fixtures/jofotara/ مع مصدرها.
//
// الطفرات: المُحكِّم [_failures] يُشغَّل على الحاسبة الحقيقية فلا يجد فشلاً، وعلى
// ثلاث طفرات (TaxExclusive بعد الخصم، تقريب كل سطر قبل الجمع، تقريب عبر double)
// فيجد فشلاً في كلٍّ. ونصُّ التعبيرات الحارسة في المصدر مثبَّتٌ بـSHA-256.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_amount.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_totals.dart';

import 'jo_totals_mutants.dart';

typedef _Calc = Map<String, String> Function(List<JoTotalsLine>, bool taxable);

const _dir = 'test/fixtures/jofotara/guide_totals_examples.json';
const _src = 'lib/services/e_invoicing/jofotara/jo_totals.dart';

JoAmount _a(String s) => JoAmount.parse(s);

List<JoTotalsLine> _lines(List<dynamic> raw) => [
      for (final l in raw)
        JoTotalsLine(
          qty: _a(l['qty'] as String),
          unitPriceExTax: _a(l['price'] as String),
          discount: _a(l['discount'] as String),
          ratePct: _a(l['ratePct'] as String),
        ),
    ];

/// يُرجع أسماء الحالات التي خالفت المتوقع.
List<String> _failures(_Calc calc) {
  final fx = jsonDecode(File(_dir).readAsStringSync()) as Map<String, dynamic>;
  final bad = <String>[];
  void check(String id, Map<String, String> got, Map<String, dynamic> want) {
    for (final k in want.keys) {
      if (got[k] != want[k]) bad.add('$id.$k got ${got[k]} want ${want[k]}');
    }
  }

  for (final c in fx['cases'] as List<dynamic>) {
    check(c['id'] as String, calc(_lines(c['lines'] as List<dynamic>), c['taxable'] as bool),
        c['expected'] as Map<String, dynamic>);
  }
  final d = (fx['derived'] as List<dynamic>).first as Map<String, dynamic>;
  final line = JoTotalsLine.fromInclusive(
    qty: _a(d['qty'] as String),
    unitPriceInclusive: _a(d['inclusivePrice'] as String),
    discount: JoAmount.zero,
    ratePct: _a(d['ratePct'] as String),
  );
  check('D-INCL-16', calc([line], true), d['expected'] as Map<String, dynamic>);

  // ثلاثة أسطر كسرية: التقريب لا يقع قبل الجمع (0.3012 / 0.349392 لا 0.300 / 0.348).
  final three = [
    for (var i = 0; i < 3; i++)
      JoTotalsLine(
          qty: _a('1'), unitPriceExTax: _a('0.1004'), discount: JoAmount.zero, ratePct: _a('16')),
  ];
  check('THREE', calc(three, true),
      {'exclusive': '0.301', 'tax': '0.048', 'inclusive': '0.349'});

  // نصف بعيداً عن الصفر عند 3 خانات: 1.0005 ⇒ 1.001 (double يعطي 1.000).
  final half = [
    JoTotalsLine(qty: _a('1'), unitPriceExTax: _a('1.0005'), discount: JoAmount.zero, ratePct: JoAmount.zero),
  ];
  check('HALF', calc(half, true), {'exclusive': '1.001', 'inclusive': '1.001'});
  return bad;
}

String _sha(String s) => sha256.convert(utf8.encode(s)).toString();

void main() {
  group('JoAmount', () {
    final fx = jsonDecode(File(_dir).readAsStringSync()) as Map<String, dynamic>;
    final samples = (fx['inputReading'] as Map<String, dynamic>)['samples'] as List<dynamic>;
    for (final s in samples) {
      test('قراءة ${s[0]} وكتابتها بثلاث منازل = ${s[1]}', () {
        expect(JoAmount.parse(s[0] as String).toXml(), s[1]);
      });
    }

    test('تسع خانات تُحفظ، وأكثر منها يُقرَّب، ولا يُقبل نص فاسد', () {
      expect(JoAmount.parse('0.123456789').toXml(places: 9), '0.123456789');
      expect(JoAmount.parse('0.1234567895').toXml(places: 9), '0.123456790');
      expect(() => JoAmount.parse('1,5'), throwsFormatException);
      expect(() => JoAmount.parse(''), throwsFormatException);
    });

    test('الجمع دقيق (0.1 + 0.2 = 0.3) والضرب بتقريب واحد', () {
      expect((_a('0.1') + _a('0.2')).toXml(), '0.300');
      expect(_a('0.1') + _a('0.2'), _a('0.3'));
      expect((_a('3.333') * _a('0.862068966')).toXml(places: 9), '2.873275864');
      expect(_a('100').pct(_a('16')).toXml(), '16.000');
    });

    test('within: الفرق 0.001 مقبول و0.0011 لا', () {
      expect(_a('1.000').within(_a('1.001')), isTrue);
      expect(_a('1.000').within(_a('1.0011')), isFalse);
    });

    test('fromDouble يُسقط ضجيج التمثيل ويرفض NaN', () {
      expect(JoAmount.fromDouble(0.1 + 0.2), _a('0.3'));
      expect(() => JoAmount.fromDouble(double.nan), throwsArgumentError);
    });
  });

  group('JoTotals (أمثلة الدليل)', () {
    test('الحاسبة الحقيقية تطابق F3 وF5 وF7 وF8 والسعر الشامل والحالات الكسرية', () {
      expect(_failures(real), isEmpty);
    });

    test('TaxExclusive قبل الخصم وليس بعده', () {
      final t = computeJoTotals([
        JoTotalsLine(qty: _a('33'), unitPriceExTax: _a('2'), discount: _a('2'), ratePct: _a('7')),
      ]);
      expect(t.taxExclusive.toXml(), '66.000');
      expect(t.allowance.toXml(), '2.000');
      expect(t.lines.single.lineExtension.toXml(), '64.000');
      expect(t.lines.single.tax.toXml(), '4.480');
      expect(t.lines.single.rounding.toXml(), '68.480');
    });

    test('فاتورة الدخل بلا ضريبة ولو طُلبت نسبة على الأسطر', () {
      final t = computeJoTotals(
          [JoTotalsLine(qty: _a('1'), unitPriceExTax: _a('10'), discount: _a('1'), ratePct: _a('16'))],
          taxable: false);
      expect(t.tax.isZero, isTrue);
      expect(t.taxInclusive.toXml(), '9.000');
    });

    test('القيم المكتوبة متسقة ضمن 0.001 في كل الأمثلة', () {
      final fx = jsonDecode(File(_dir).readAsStringSync()) as Map<String, dynamic>;
      for (final c in fx['cases'] as List<dynamic>) {
        final t = computeJoTotals(_lines(c['lines'] as List<dynamic>), taxable: c['taxable'] as bool);
        expect(t.writtenValuesBalance(), isTrue, reason: c['id'] as String);
      }
    });

    test('مسح عشوائي ثابت البذرة: عدد الحالات التي تخرج فيها القيم المكتوبة عن 0.001', () {
      var seed = 20261217, outside = 0;
      int next(int n) => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) % n;
      for (var i = 0; i < 2000; i++) {
        final n = 1 + next(4);
        final ls = [
          for (var k = 0; k < n; k++)
            JoTotalsLine(
              qty: _a('${1 + next(9)}.${next(1000).toString().padLeft(3, '0')}'),
              unitPriceExTax: _a('${next(20)}.${next(1000000).toString().padLeft(6, '0')}'),
              discount: JoAmount.zero,
              ratePct: _a(const ['0', '1', '4', '7', '16'][next(5)]),
            ),
        ];
        if (!computeJoTotals(ls).writtenValuesBalance()) outside++;
      }
      // مقيسٌ: صفر من 2000 (بذرة ثابتة)؛ يثبّت أن الكتابة بثلاث منازل تبقى ضمن 0.001.
      expect(outside, 0);
    });
  });

  group('طفرات (المُحكِّم يلتقطها)', () {
    test('TaxExclusive بعد الخصم ⇒ يفشل F3', () {
      expect(_failures(mutAfterDiscount), isNotEmpty);
    });
    test('تقريب كل سطر قبل الجمع ⇒ يفشل', () {
      expect(_failures(mutRoundPerLine).any((e) => e.startsWith('THREE')), isTrue);
    });
    test('التقريب عبر double ⇒ يفشل', () {
      expect(_failures(mutDouble).any((e) => e.startsWith('HALF')), isTrue);
    });
  });

  group('تعبيرات المصدر الحارسة مثبَّتة SHA-256', () {
    final source = File(_src).readAsStringSync().replaceAll('\r\n', '\n');
    const pins = {
      r'exclusive = exclusive \+ gross;':
          '37da247a713ee37e6abead92d59d4d7a480259acc22db1cb086d16ff4ea80cfc',
      r'final gross = l\.qty \* l\.unitPriceExTax;': '04735a29f3d63a3e9775040ae2157d6682c53be84f227c6a677509b2d2a438da',
      r'final ext = gross - l\.discount;': '6a2fe5b9d7708c7335f3bffc3c1c25968c67757a48acb4d2f745fa1f7d96ab56',
      r'final lineTax = taxable \? ext\.pct\(l\.ratePct\) : JoAmount\.zero;': '834def0a881d7bdf910adb6aa0b066b02cfc9781367fddffc8cd1c14d523917a',
      r'final rounding = ext \+ lineTax;': 'd9dae066751ada8ce48d0542dc04f9043fcbd9a8b77f2a29a3693f0faf97cb73',
    };
    for (final e in pins.entries) {
      test(e.key, () {
        final m = RegExp(e.key).firstMatch(source);
        expect(m, isNotNull, reason: 'التعبير غير موجود في $_src');
        expect(_sha(m!.group(0)!), e.value, reason: _sha(m.group(0)!));
      });
    }
    test('لا double في المصدر', () {
      expect(RegExp(r'\bdouble\b').hasMatch(File('lib/services/e_invoicing/jofotara/jo_totals.dart').readAsStringSync().split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n')), isFalse);
    });
  });
}
