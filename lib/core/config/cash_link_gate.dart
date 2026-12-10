// مفتاح ربط البيع النقدي: إعدادُ تشغيلٍ يكتبه مديرُ النظام على المضيف محلياً
// (db.setSetting/مستودع الإعدادات) ويهبط بالمزامنة، ولا يصعد عبر
// `POST /api/settings` من جهازٍ عميل (انظر `isEditionConfigSettingKey`).
// خالصٌ بلا قاعدة. القيمةُ تطابق `kCashLinkWalkInSettingKey` (يحرس التطابقَ
// اختبار).
library;

const List<String> kCashLinkSettingKeys = <String>[
  'cash_link_walk_in_sales',
];

bool isCashLinkSettingKey(String key) => kCashLinkSettingKeys.contains(key);

/// الربطُ **مشغَّلٌ افتراضياً**: غيابُ القيمة (أو فراغُها) = مشغَّل، و`0`/`false`
/// وحدهما = مطفأ (مفتاحُ طوارئ للرجوع).
bool isCashLinkSettingOn(String? value) {
  final t = value?.trim().toLowerCase();
  return t != '0' && t != 'false';
}
