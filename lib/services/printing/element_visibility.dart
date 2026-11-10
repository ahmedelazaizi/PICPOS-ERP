/// هل يُطبع العنصرُ؟ — القاعدةُ الواحدةُ التي يشترك فيها المحرّكُ والكانفاس.
///
/// كانت في `LayoutEngine._shows` وحدَها، فرسم كانفاسُ المحرّر **كلَّ** العناصر:
/// بديلا التذييل «ملاحظة» و«شكراً لتعاملكم» (شرطان متنافيان) يتراكبان في المربّع
/// نفسه على الشاشة ويُطبع واحدٌ فقط. فصارت هنا، والمحرّكُ يستدعيها.
///
/// نقيّة: لا `package:pdf` ولا `package:flutter`.
library;

import '../../domain/printing/condition_evaluator.dart';
import '../../domain/printing/template_document.dart';
import 'layout_collapse.dart';

/// هل يُطبع [el] على [values]؟ ثلاثةُ حواجزَ بالترتيب.
bool templateElementShown(TemplateElement el, Map<String, String> values) {
  // ١ · أطفأه المستخدمُ في المحرّر.
  if (!el.visible) return false;

  // ٢ · شرطُ الإظهار. والغموضُ يُظهِر — انظر `condition_evaluator`.
  if (!evaluateCondition(el.condition, values)) return false;

  // ٢ مكرّر · `hideWhenZero` (اختياريّ): قيمةٌ فارغةٌ أو صفرٌ لا تُطبع.
  if (el.boxStyle.hideWhenZero &&
      !el.structural &&
      el.contentKey.isNotEmpty &&
      isEmptyOrZeroValue(values[el.contentKey])) {
    return false;
  }

  // ٣ · التسميةُ المعلَّقة: حقلٌ بقيمةٍ فارغةٍ لا يُطبع ولو كانت له تسمية.
  //     «الكاشير:» بلا اسمٍ يجعل القارئَ يظنّ البيانَ ناقصاً لا الحقلَ
  //     غيرَ مفعَّل — وهو عطبٌ مرصودٌ على ورقٍ حقيقيّ (2026-08-11).
  //
  //     والنصُّ الثابتُ (`contentKey` فارغ) يُستثنى: هو نفسُه القيمة،
  //     وخلطُه بالحقلِ الفارغ يمحو تذييلَ كلِّ إيصال.
  //
  //     والعنصرُ **البنيويُّ** يُستثنى كذلك: فاصلٌ أو شعارٌ أو مربّعُ QR
  //     لا قيمةَ له أصلاً، فالقاعدةُ تُسقطه وهي تحرس شيئاً آخر. مقيسٌ:
  //     ١٤ عنصراً من ٣٠ تصل الورقةَ بدونه.
  if (el.structural) return true;
  if (el.contentKey.isEmpty ||
      {'page_number', 'page_count'}.contains(el.contentKey)) {
    return true;
  }
  return (values[el.contentKey] ?? '').isNotEmpty;
}

/// معرّفاتُ عناصر [band] التي **لا** تصل الورقةَ على [values]: ما أسقطه
/// [templateElementShown] وما طوته قاعدةُ الكتلة الفارغة (`hideWhenEmpty` + `group`).
Set<String> unprintedElementIds(TemplateBand band, Map<String, String> values) {
  final collapse = planBandCollapse(
    band,
    (el) => templateElementShown(el, values),
  );
  return {
    for (final el in band.elements)
      if (!templateElementShown(el, values) || collapse.hides(el.id)) el.id,
  };
}
