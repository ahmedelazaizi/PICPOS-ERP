// المصدرُ الواحدُ للنسبة الافتراضيّة لضريبة الشركة (S-TAX-2 · ت-3).
//
// كانت ثلاثةُ مفاتيح تُقرأ بلا ترتيب: `pos_default_tax_rate` (كسريّ 0.16، يكتبه
// شاشةُ الإعدادات) و`tax_rate` (مئويّ 14، يُكتب عند التهيئة والبذر فقط) وعمودُ
// السحابة `companies.default_tax_rate` (يصدَّر من `tax_rate`). فمن يغيّر النسبة
// من الإعدادات كان يغيّر نقطةَ البيع والحارسَ ويترك فاتورةَ المبيعات ومرحِّلَ
// مستند المندوب والتصديرَ على قيمة التهيئة.
//
// الأسبقيّة المعلنة (مرجعُها ق-3):
//   1. `pos_default_tax_rate` — **المرجع الوحيد**، كسريّاً، إن كان رقماً منتهياً
//      غير سالب؛
//   2. وإلا [kDefaultTaxFractionFallback] (0.16).
// `tax_rate` **مرآةٌ تُكتب للتوافق ولا تُقرأ**؛ وعمودُ السحابة مرآةٌ يغذّيها
// المصدِّرُ من هذه الدالة. لا مخطط ولا تغيير للقيم المخزَّنة. الإعدادُ واحدٌ
// للشركة كلِّها (لا إعداد لكلّ فرع في المخطط الحاليّ)، فلا معاملَ فرع هنا.
import 'table_order_totals.dart';

/// مفتاحُ المرجع (كسريّ).
const String kDefaultTaxRateSettingKey = 'pos_default_tax_rate';

/// المرآةُ المئويّةُ القديمة: تُكتب ولا تُقرأ.
const String kDefaultTaxRateMirrorKey = 'tax_rate';

/// النسبةُ كسريّاً حين لا إعدادَ صالح.
const double kDefaultTaxFractionFallback = 0.16;

/// قارئُ إعدادٍ بالمفتاح (مثل `db.getSettingValue`) كي لا تعتمد الدالةُ على
/// قاعدة البيانات فتُستعمل من الواجهة والخدمات معاً.
typedef DefaultTaxSettingReader = Future<String?> Function(String key);

/// نسبةُ الشركة الافتراضيّة **كسريّاً** (0.16 = ١٦٪).
Future<double> readDefaultTaxFraction(DefaultTaxSettingReader read) async {
  final raw = await read(kDefaultTaxRateSettingKey);
  final parsed = raw == null ? null : double.tryParse(raw.trim());
  if (parsed != null && parsed.isFinite && parsed >= 0) return parsed;
  return kDefaultTaxFractionFallback;
}

/// نفسُها **مئويّةً** (16) بالمحوِّل المعتمد.
Future<double> readDefaultTaxPercent(DefaultTaxSettingReader read) async =>
    TableOrderTotals.taxPercentFromRate(await readDefaultTaxFraction(read));
