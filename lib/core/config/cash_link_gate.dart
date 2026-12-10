// مفتاحا ربط البيع النقدي (ب2): إعداداتُ تشغيلٍ يكتبها مديرُ النظام على
// المضيف محلياً (db.setSetting/مستودع الإعدادات) وتهبط بالمزامنة، ولا تصعد
// عبر `POST /api/settings` من جهازٍ عميل (انظر `isEditionConfigSettingKey`).
// خالصٌ بلا قاعدة. القيمتان تطابقان `kCashLinkWalkInSettingKey` و
// `kWalkInNameMatchPromptKey` (يحرس التطابقَ اختبار).
library;

const List<String> kCashLinkSettingKeys = <String>[
  'cash_link_walk_in_sales',
  'walk_in_name_match_prompt',
];

bool isCashLinkSettingKey(String key) => kCashLinkSettingKeys.contains(key);