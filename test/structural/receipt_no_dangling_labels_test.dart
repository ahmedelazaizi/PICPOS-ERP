// §٥-٣ — الإيصالُ لا يطبع تسميةً معلَّقةً، ولا رقمين بدقّتين.
//
// ── لماذا حارسٌ بنيويٌّ لا سلوكيّ ─────────────────────────────────────────
// `TemplatedInvoiceService.printWithTemplate` يبني مستندَ `pw.Document` ثم
// يدفعه للطابعة مباشرةً — لا يُرجع الوثيقةَ ولا البايتات، فلا مِقبضَ يقيس به
// اختبارٌ ما طُبع. وبناءُ مِقبضٍ لذلك تغييرٌ في التصميم أوسعُ من البلاغ.
//
// فالمقيسُ هنا **القرارُ في المصدر**، والسلوكُ يُتحقَّق منه ميدانياً بإيصالٍ
// مطبوع. وهذا يُعلَن لا يُخفى: حارسٌ يمنع العودةَ ولا يثبت الخروج.
//
// ── فئةُ العطب ────────────────────────────────────────────────────────────
// إيصالٌ مرصودٌ ميدانياً (2026-08-11) طبع:
//   · «الكاشير:» و«المخزن:» — تسمياتٌ بلا قيم
//   · «طريقة الدفع: cash» — كودٌ إنجليزيٌّ في مستندٍ عربيّ
//   · خانتين عشريتين في الجدول وثلاثاً في الإجماليات — في نفس الورقة

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import '../helpers/library_source.dart';

const _servicePath = 'lib/services/templated_invoice_service.dart';

void main() {
  final src = readLibrarySource(_servicePath);

  test('ملفُّ الطابعة الحيّة موجود', () {
    // §٦-٥: كان في المشروع `template_based_printer.dart` لا يناديه شيء،
    // فأيُّ إصلاحٍ يُكتب هناك لا يصل إلى ورقة. **حُذف** بعد إحصاءِ رمزَيه
    // (`TemplatePrintRenderer` و`_ColDef`) بصفرِ مستدعٍ خارجيّ. الحيُّ هو هذا.
    expect(File(_servicePath).existsSync(), isTrue);
  });

  test('عنصرٌ بلا قيمةٍ لا يُطبع — ولو كانت له تسمية', () {
    // كان `if (label.isEmpty && value.isEmpty)`، فتسميةٌ معروفةٌ بقيمةٍ
    // فارغةٍ تُطبع معلَّقة. والحقولُ التي ترجع `''` مقصودةٌ ومعلومةٌ بنصِّ
    // التعليق في `_getDataValue`: «Fields where data is not yet passed
    // through to the print service».
    expect(
      src.contains('if (label.isEmpty && value.isEmpty)'),
      isFalse,
      reason: 'عودةُ `&&` تعيد «الكاشير:» و«المخزن:» بلا قيمٍ إلى الإيصال. '
          'تسميةٌ وحدَها أسوأُ من لا شيء: القارئُ يظنّ البيانَ ناقصاً لا '
          'الحقلَ غيرَ مفعَّل.',
    );
    expect(src.contains('if (value.isEmpty) {'), isTrue,
        reason: 'الشرطُ على القيمة وحدَها هو ما يمنع التسميةَ المعلَّقة');
  });

  test('طريقةُ الدفع تمرّ بالمحوِّل في **موضعَي** العرض', () {
    // موضعان يطبعان `payment_method`: العنصرُ الصريح (‏`case
    // 'payment_method'` في بناء العنصر) والافتراضيُّ عبر `_getDataValue`.
    // إصلاحُ أحدهما يترك الآخرَ يطبع «cash» — وهو ما رُصد.
    final calls = 'mapPaymentMethodLabel('.allMatches(src).length;
    expect(calls, greaterThanOrEqualTo(3),
        reason: 'التعريفُ + موضعا العرض. أقلُّ من ذلك يعني مساراً ما زال '
            'يطبع الكودَ خاماً (الموجود: $calls)');
  });

  test('دقّةُ المستند مصدرٌ واحدٌ يقرؤه الجدولُ والإجمالياتُ معاً', () {
    // «خانتان عشريتان في الجدول وثلاثٌ في الإجماليات» في نفس المستند:
    // الجدولُ كان يبدأ من رقمٍ مكتوبٍ عنده، والإجمالياتُ تُنسَّق بثابتٍ آخر.
    //
    // والثابتةُ المحروسةُ ليست «رقماً بعينه» بل **أن يقرأ الطرفان مصدراً
    // واحداً**: أيُّ عودةٍ لـ`AppConstants.decimalPlaces` داخل هذا الملفّ
    // تعني طرفاً انفصل عن دقّة المستند.
    expect(
      // TRIAGE (TEST-DEFECT, guard outdated): since the currency-precision change
      // the single source IS `kReceiptDecimalPlaces`, defined once as
      // `=> AppConstants.decimalPlaces` (JOD = 3, follows setCurrency). Any OTHER
      // direct use remains forbidden.
      RegExp(r'^(?!\s*///)(?!.*kReceiptDecimalPlaces =>).*AppConstants\.decimalPlaces',
              multiLine: true)
          .hasMatch(src),
      isFalse,
      reason: 'تنسيقٌ بثابتٍ خارج دقّة المستند يُعيد رقمين بدقّتين في ورقةٍ '
          'واحدة — وهو البلاغُ نفسُه',
    );
    expect(src.contains('int decimalPlaces = _docDecimals;'), isTrue,
        reason: 'الجدولُ يقرأ دقّةَ المستند لا رقماً عنده');
    expect(src.contains('_docDecimals = _resolveDocDecimals(ts);'), isTrue,
        reason: 'تُحسم مرّةً **قبل** بناء أيّ عنصر: الإجمالياتُ قد تُبنى قبل '
            'الجدول بحسب ترتيب الأقسام، فحسمُها داخل باني الجدول يترك أحدَ '
            'الطرفين على قيمةٍ بائتة');
  });

  test('صفُّ العناوين لا يتّكئ على تعبئةٍ قد لا تصل إلى الورق', () {
    // رسمُ المستند بـ`Windows.Data.Pdf` أثبت أن الصفَّ **موجودٌ وواضحٌ** في
    // الوثيقة، فنفى كلَّ فرضيات الكود. بقي أن النصَّ كان أبيضَ يتّكئ على
    // تعبئةٍ سوداء تُسقطها الطابعةُ الحرارية ⇒ أبيضُ على ورقٍ أبيض.
    expect(
      src.contains('decoration: const pw.BoxDecoration(color: PdfColors.black)'),
      isFalse,
      reason: 'تعبئةٌ سوداءُ تحت نصٍّ أبيضَ تجعل ظهورَ العناوين رهناً بما '
          'يفعله الجهاز بالخلفيات',
    );
    expect(src.contains('font: _arabicBoldFont ?? baseStyle.font'), isTrue,
        reason: 'بعد رفع التعبئة يصير الوزنُ هو الفاصل — والحزمةُ لا تصطنع '
            'العريض، فبلا وجهٍ محمَّلٍ يذوب الصفُّ في البدن');
  });
}
