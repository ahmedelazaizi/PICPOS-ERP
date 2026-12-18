// د3: حرّاس المولّد: الطفرات (مخرجات معيبة عمداً يلتقطها المُحكِّم) وتثبيت نص
// التعبيرات الحارسة في المصدر بـSHA-256. تعديل أي تعبير حارس في المصدر يُسقط
// اختباراً هنا؛ والطفرات الحقيقية على المصدر مسجَّلة في التقرير.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'jo_ubl_mutants.dart';

const _dir = 'lib/services/e_invoicing/jofotara/';

String _sha(String s) => sha256.convert(utf8.encode(s)).toString();

String _src(String f) => File('$_dir$f').readAsStringSync().replaceAll('\r\n', '\n');

/// (الملف، التعبير، SHA-256 لنص المطابقة).
const _pins = <(String, String, String)>[
  ('jo_xml.dart', r'final local = instant\.toUtc\(\)\.add\(kJoLocalUtcOffset\);',
      'd2e0e2119fb39fc6d83c2c0ffea537c5c09a44f318fce522a580b4caea2a4d56'),
  ('jo_xml.dart', r"\.replaceAll\('&', '&amp;'\)",
      '64b56ca95c5ef4e48b817452055c2a3ad5f7ba452e62bc6f3026f9130ec7ff41'),
  ('jo_xml.dart', r"\.replaceAll\('<', '&lt;'\)",
      '274504571ffc1f83190a0ed248ebed7e746eebaef56e418635d9efd067ebe539'),
  ('jo_xml.dart', r"\.replaceAll\('>', '&gt;'\)",
      '9f6ea9a7f9d7a2dd95eaf1453f471e79270495bd9c2dcc25c6534a845ec79a03'),
  ('jo_xml.dart', r"\.replaceAll\('" + '"' + r"', '&quot;'\)",
      'bfe1aae6dc58106b83d68bffc03f60926fb17f614c1b375eadb324885ac2efa2'),
  ('jo_xml.dart', r"\.replaceAll\(" + '"' + r"'" + '"' + r", '&apos;'\)",
      'b93d1babc2d2d1069ac0cf5206057d294af5cd0a4801a4a95b29348fde90aef5'),
  ('jo_ubl_builder.dart', r'const String kJoInvoiceOpenTag =[^;]*;',
      '858f871f0b28343fef7697154268e5e691af89d3c9ce54efd9d47b8bb96cb81e'),
  ('jo_invoice_model.dart', r"s\('S'\),\s*z\('Z'\),\s*o\('O'\);",
      '971a9bd40619e5d92edfdcfd615d80078509e44d3c58c78bf7e20f96b3736b9a'),
  ('jo_ubl_builder.dart', r"if \(m\.isTaxable\) \{\s*w\.open\('cac:TaxTotal'\);",
      '62be96442893c4b5a519d1dd4299ba1e38ded82c576be5ade0eeb7f4e24b9089'),
  ('jo_ubl_lines.dart', r'if \(taxable\) _lineTax\(w, l, t\);',
      'ce1d720e55f4975af0e288d7432b5579a48657071728d482528369682f82a786'),
];

void main() {
  group('طفرات (المُحكِّم يلتقطها)', () {
    test('المولّد الحقيقي بلا مخالفات', () {
      expect(ublViolations(real), isEmpty);
    });
    test('كسر الوسم الأول على سطرين ⇒ first-tag', () {
      expect(ublViolations(mutSplitFirstTag), contains('first-tag'));
    });
    test('التبديل Z↔O ⇒ tax-category', () {
      expect(ublViolations(mutSwapZO), contains('tax-category'));
    });
    test('التاريخ بـUTC بدل عمّان ⇒ date', () {
      expect(ublViolations(mutUtcDate).where((v) => v.startsWith('date')), isNotEmpty);
    });
    test('حذف هروب الأحرف ⇒ escape', () {
      expect(ublViolations(mutNoEscape), contains('escape'));
    });
  });

  group('تعبيرات المصدر الحارسة مثبَّتة SHA-256', () {
    for (final p in _pins) {
      test('${p.$1}: ${p.$2}', () {
        final m = RegExp(p.$2).firstMatch(_src(p.$1));
        expect(m, isNotNull, reason: 'التعبير غير موجود في ${p.$1}');
        expect(_sha(m!.group(0)!), p.$3, reason: _sha(m.group(0)!));
      });
    }

    test('لا double في أي ملف من المولّد', () {
      for (final f in [
        'jo_invoice_model.dart',
        'jo_ubl_builder.dart',
        'jo_ubl_lines.dart',
        'jo_ubl_parties.dart',
        'jo_xml.dart',
        'jo_type_code.dart',
      ]) {
        final code = _src(f).split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');
        expect(RegExp(r'\bdouble\b|\.toDouble\(|double\.parse').hasMatch(code), isFalse, reason: f);
      }
    });
  });
}