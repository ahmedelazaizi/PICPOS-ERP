// نصُّ صندوق العنصر على الكانفاس — **نفسُ ما يطبعه المحرّكُ** على بيانات العيّنة.
//
// ثلاثةُ عطبٍ كانت تظهر على الشاشة ولا تصل الورقةَ (مقيسٌ على الكانفاس الحيّ):
//  ١ · المستطيلُ `rect` يرسم اسمَ نوعه «rect» فوق الحقول المجاورة — والورقُ يرسمه
//      إطاراً بلا نصّ.
//  ٢ · حقلٌ بلا قيمةٍ ولا تسمية يرسم مفتاحَه الخامَّ (`cash_paid` / `bank_paid`).
//  ٣ · عنصرٌ لا يُطبع (شرطُ إظهارٍ كاذب · `hideWhenZero` · كتلةٌ فارغة) كان يرسم
//      نصَّه — فيتراكب بديلا التذييل في المربّع نفسه.
//
// نقيّةٌ: لا واجهةَ هنا، فتُختبر بلا ويدجت.

import '../../../domain/printing/inline_print_tokens.dart';
import '../../../domain/printing/template_document.dart';

/// ما يُرسم بدل قيمةٍ لا تُحَلّ على العيّنة.
const String kCanvasUnresolved = '—';

/// أشكالٌ تُرسم خطّاً أو إطاراً أو فراغاً — **لا نصَّ لها** على الورق.
bool isCanvasShape(ElementKind kind) =>
    kind == ElementKind.rect ||
    kind == ElementKind.line ||
    kind == ElementKind.spacer;

/// نصُّ [el] على الكانفاس.
///
/// [printed] = هل يصل الورقةَ على هذه العيّنة؟ (`unprintedElementIds`). ما لا
/// يُطبع لا يُرسم نصُّه، فلا يتراكب مع بديله.
String canvasElementText(
  TemplateElement el,
  Map<String, String> values, {
  bool printed = true,
}) {
  if (!printed || isCanvasShape(el.kind)) return '';

  final value = values[el.contentKey];
  if (value != null && value.isNotEmpty) return value;

  final label = el.labelAr;
  if (label != null && label.isNotEmpty) {
    return _resolveTokens(label, values);
  }

  // الشعارُ والباركود يُعرفان باسمهما؛ أمّا حقلُ النصّ بلا قيمةٍ فلا يُعرض
  // مفتاحُه الخام.
  if (el.kind != ElementKind.text && el.contentKey.isNotEmpty) {
    return el.contentKey;
  }
  return kCanvasUnresolved;
}

/// يحلّ `{token}` من العيّنة كما يفعل المحرّك. وترقيمُ الصفحات يُعرض `1`، وما
/// بقي غيرَ محلولٍ يُعرض `—` لا `{اسم}` خاماً.
String _resolveTokens(String text, Map<String, String> values) {
  final substituted = substitutePrintTokens(text, {
    'page_number': '1',
    'page_count': '1',
    ...values,
  });
  return substituted.replaceAll(inlinePrintTokenPattern, kCanvasUnresolved);
}
