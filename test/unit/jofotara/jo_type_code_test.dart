// د3: مصفوفة رمز نوع الفاتورة (F2 وF6 وF4 وF8). الرموز المكتوبة حرفياً في نص
// الدليل تُقارَن بـtest/fixtures/jofotara/guide_type_codes.json (نص السطر
// وأرقامه)، وجدول الملحق §2.4 مثبَّت هنا للاثني عشر الباقية [لم أتحقق].
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_type_code.dart';
import 'package:picpos_erp/services/e_invoicing/jofotara/jo_ubl_builder.dart';

import 'jo_ubl_support.dart';

const _typesPath = 'test/fixtures/jofotara/guide_type_codes.json';

/// الملحق §2.4: لكل نوع [دخل نقدي، دخل ذمم، عامة نقدي، عامة ذمم، خاصة نقدي، خاصة ذمم].
const _addendum = <JoInvoiceKind, List<String>>{
  JoInvoiceKind.local: ['011', '021', '012', '022', '013', '023'],
  JoInvoiceKind.export: ['111', '121', '112', '122', '113', '123'],
  JoInvoiceKind.devZone: ['211', '221', '212', '222', '213', '223'],
  JoInvoiceKind.transit: ['311', '321', '312', '322', '313', '323'],
  JoInvoiceKind.foreignTrade: ['411', '421', '412', '422', '413', '423'],
  JoInvoiceKind.freeZoneAssign: ['511', '521', '512', '522', '513', '523'],
};

T _byName<T extends Enum>(List<T> values, String n) => values.firstWhere((v) => v.name == n);

void main() {
  group('المصفوفة الكاملة (36 رمزاً)', () {
    test('ستة أنواع × دفعان × ثلاث فئات بلا تكرار، وتطابق جدول الملحق §2.4', () {
      expect(JoTypeCode.all, hasLength(36));
      expect({for (final c in JoTypeCode.all) c.name}, hasLength(36));
      _addendum.forEach((kind, row) {
        final got = [
          for (final t in JoTaxpayerKind.values)
            for (final p in JoPayment.values) JoTypeCode.of(t, kind, p).name,
        ];
        expect(got, row, reason: kind.name);
      });
    });

    test('tryParse يعيد الرمز، ويرد null لغير المصفوفة', () {
      expect(JoTypeCode.tryParse('012')!.taxpayer, JoTaxpayerKind.generalSales);
      expect(JoTypeCode.tryParse('012')!.kind, JoInvoiceKind.local);
      expect(JoTypeCode.tryParse('322')!.kind, JoInvoiceKind.transit);
      expect(JoTypeCode.tryParse('322')!.payment, JoPayment.receivable);
      for (final bad in ['', '999', '611', '010', '014', '0120']) {
        expect(JoTypeCode.tryParse(bad), isNull, reason: bad);
      }
    });

    test('388 فاتورة و381 إرجاع', () {
      expect(JoTypeCode.documentCode(isReturn: false), '388');
      expect(JoTypeCode.documentCode(isReturn: true), '381');
    });
  });

  group('الرموز المكتوبة حرفياً في نص الدليل (24 من 36)', () {
    final codes = (loadJson(_typesPath)['codes'] as List<dynamic>).cast<Map<String, dynamic>>();

    test('عددها 24 وكل رمز يطابق وصف سطره العربي في الدليل', () {
      expect(codes, hasLength(24));
      for (final c in codes) {
        final code = JoTypeCode.of(
          _byName(JoTaxpayerKind.values, c['taxpayer'] as String),
          _byName(JoInvoiceKind.values, c['kind'] as String),
          _byName(JoPayment.values, c['payment'] as String),
        );
        final id = c['code'] as String;
        expect(code.name, id);
        expect(c['guideText'] as String, contains(id), reason: id);
        expect(code.inGuideText, isTrue, reason: id);
        expect(code.guideLines, contains(c['guideLine']), reason: id);
      }
    });

    test('الأسطر المسجلة في المصدر مطابقة للمقطع المنسوخ (لا رمز بلا سطر)', () {
      final inText = JoTypeCode.all.where((c) => c.inGuideText).map((c) => c.name).toSet();
      expect(inText, {for (final c in codes) c['code'] as String});
      for (final c in JoTypeCode.all) {
        expect(c.guideLines.isNotEmpty, c.inGuideText);
      }
    });

    test('أمثلة F2 وF6 وF4 وF8 الحرفية: اسم الرمز مع 388 أو 381', () {
      final f2 = fragmentLines('F2').join('\n');
      expect(f2, contains('<cbc:InvoiceTypeCode name="011">388</cbc:InvoiceTypeCode>'));
      expect(fragmentLines('F6').join('\n'), contains('name="012">388<'));
      expect(fragmentLines('F4').join('\n'), contains('name="011">381<'));
      expect(fragmentLines('F8').join('\n'), contains('name="012">381<'));
    });
  });

  group('غير المدعوم صريح لا تخمين', () {
    test('اثنا عشر رمزاً من الملحق وحده [لم أتحقق] ⇒ JoUnsupportedError', () {
      final notInText = JoTypeCode.all.where((c) => !c.inGuideText).toList();
      expect(notInText.map((c) => c.name).toSet(), {
        '211', '221', '311', '411', '421', //
        '113', '123', '213', '223', '313', '413', '523',
      });
      for (final c in notInText) {
        expect(c.requireSupported, throwsA(isA<JoUnsupportedError>()), reason: c.name);
      }
      try {
        JoTypeCode.tryParse('211')!.requireSupported();
        fail('لم يُرفع');
      } on JoUnsupportedError catch (e) {
        expect(e.message, contains('[لم أتحقق]'));
      }
    });

    test('المبيعات الخاصة (F9) مؤجَّلة: كل رموزها غير مدعومة ولو وردت في النص', () {
      for (final c in JoTypeCode.all.where((c) => c.taxpayer == JoTaxpayerKind.specialSales)) {
        expect(c.requireSupported, throwsA(isA<JoUnsupportedError>()), reason: c.name);
      }
      expect(JoTypeCode.tryParse('013')!.inGuideText, isTrue);
    });

    test('المولّد يرفض الرمز غير المدعوم ولا يبني فاتورة', () {
      for (final tp in [JoTaxpayerKind.specialSales]) {
        expect(() => JoUblBuilder.build(model(tp: tp)), throwsA(isA<JoUnsupportedError>()));
      }
      expect(() => JoUblBuilder.build(model(kind: JoInvoiceKind.devZone)),
          throwsA(isA<JoUnsupportedError>()));
      expect(() => JoUblBuilder.build(model(kind: JoInvoiceKind.export)), returnsNormally);
    });

    test('كل الرموز المدعومة (19) تُبنى بخاصية name صحيحة', () {
      final ok = JoTypeCode.all.where((c) => c.inGuideText && c.taxpayer != JoTaxpayerKind.specialSales);
      expect(ok, hasLength(19));
      for (final c in ok) {
        final xml = JoUblBuilder.build(model(tp: c.taxpayer, kind: c.kind, pay: c.payment));
        expect(xml, contains('<cbc:InvoiceTypeCode name="${c.name}">388</cbc:InvoiceTypeCode>'));
      }
    });
  });
}
