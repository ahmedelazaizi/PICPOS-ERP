// مفتاح «الإصدار الفعلي» (lite/full): إعدادُ إصدارٍ يكتبه المضيفُ محلياً
// فقط (مرآةٌ للعرض والمزامنة الهابطة) ولا يصعد عبر `POST /api/settings`
// من جهازٍ عميل (انظر `isEditionConfigSettingKey`). خالصٌ بلا قاعدة.
//
// ⚠️ القيمة المخزَّنة **ليست مصدرَ القرار**: القرارُ يُشتقّ عند القراءة من
// الترخيص الموقَّع أو علامة البناء (`EffectiveEdition`)، فتعديلُ الصفّ في
// القاعدة لا يفتح شيئاً.
library;

const String kEditionEffectiveSettingKey = 'edition_effective';

const List<String> kEditionEffectiveSettingKeys = <String>[
  kEditionEffectiveSettingKey,
];

bool isEditionEffectiveSettingKey(String key) =>
    kEditionEffectiveSettingKeys.contains(key);
