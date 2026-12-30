// S-01 / S-13: مفاتيح إعدادات يملكها الخادم/النظام (ترخيص، تجربة، انتقال
// الـbearer القديم). لا تُكتب عبر `POST /api/settings` ولا بمزامنة من عميل.
// المسارات الداخلية الشرعية تكتبها مباشرة بـ`db.setSetting` فلا تتأثر.

import '../../core/config/assistant_gate.dart' show isAssistantSettingKey;
import '../../core/config/cash_link_gate.dart' show isCashLinkSettingKey;
import '../../core/config/edition_effective_gate.dart'
    show isEditionEffectiveSettingKey;
import '../../core/config/einvoice_gate.dart' show isEInvoiceControlSettingKey;
import '../../core/config/einvoice_obligation_gate.dart'
    show isEInvoiceObligationSettingKey;
import '../../core/config/industry_tables_policy.dart'
    show industryModeSettingKey, tablelessServiceSettingKey;
import '../../core/config/maintenance_setting_keys.dart';
import '../../core/trial/manual_journal_source.dart';
import '../admin_commands/admin_setting_keys.dart';

/// المفاتيح المحجوبة (مطابقة تامة).
const List<String> kHostOwnedSettingKeys = <String>[
  'lan_legacy_token_enabled',
  'lan_legacy_transition_started_at',
  'lan_legacy_transition_days',
  'lan_legacy_transition_ended',
  'trial_policy',
  trialManualGrandfatherSetting,
  'install_date',
  'license_key',
  'admin_password_customized',
  'table_bill_legacy_accepted',
  // MTOOL: إعلان التشغيل الفعلي وسجل الصيانة لا يُكتبان من جهاز آخر.
  kProductionStartedAtSettingKey,
  kMaintenanceLogSettingKey,
];

/// مراجعة أمنية S1–S5 (I3): مفتاح الإيقاف الشامل وتمكين مستخدم الهاتف يحرسان
/// أوامر الإدارة الموقَّعة؛ من يكتبهما عبر API أو مزامنة يعيد فتح ما أغلقه
/// المالك. يتغيّران فقط من واجهة سطح المكتب المحلية (`db.setSetting`).
bool isAdminSecuritySettingKey(String key) =>
    key == kAdminRemoteCommandsSettingKey ||
    key.startsWith(kMobileAdminUserSettingPrefix);

const String kBusinessProfileSettingKey = 'business_profile';
const String kFeatureSettingPrefix = 'feature.';

/// بوابة الإصدار B-2: إعدادات الباقة يكتبها الخادم محلياً وتهبط إلى الفروع
/// بالمزامنة، ولا تصعد عبر `POST /api/settings`.
///
/// ⚠️ لا تُضَف إلى [kHostOwnedSettingKeys]: تلك القائمة تحجب المزامنة الهابطة
/// أيضاً فينكسر وصول الباقة إلى العملاء. تُطبَّق في `postSettings` وحده
/// (محروس في `test/security/edition_config_not_writable_test.dart`).
bool isEditionConfigSettingKey(String key) =>
    key == kBusinessProfileSettingKey ||
    key.startsWith(kFeatureSettingPrefix) ||
    key == industryModeSettingKey ||
    key == tablelessServiceSettingKey ||
    // مفاتيحُ الفوترة الإلكترونيّة (المفتاحُ الرئيسيّ، بدءُ الإرسال، نوعُ
    // المكلَّف، الدولة): يكتبها مديرُ النظام محلّياً وتهبط ولا تصعد عبر API.
    isEInvoiceControlSettingKey(key) ||
    // مفاتيحُ المساعد الذكي الثلاثة (د-4): مديرُ النظام يكتبها محلّياً.
    isAssistantSettingKey(key) ||
    // ربطُ البيع النقدي (ب2): يكتبه مدير النظام على المضيف محلياً.
    isCashLinkSettingKey(key) ||
    // حالةُ «ملزم بالفوترة الإلكترونية؟» (LITE-2b): توثيقٌ يكتبه المضيفُ محلياً.
    isEInvoiceObligationSettingKey(key) ||
    // الإصدار الفعليّ (lite/full): قيدٌ يشتقّه المضيف، لا يُكتب من عميل.
    isEditionEffectiveSettingKey(key);

/// هل [key] يملكه الخادم فلا يُكتب من API/مزامنة؟
///
/// `fy_activation.` (علامات «مستعمَل» وأرضية الثقة لرمز تفعيل السنة): يكتبها
/// المضيف وحده داخل معاملة الإنشاء؛ لا من عميل ولا عبر API ولا بمزامنة واردة.
bool isHostOwnedSettingKey(String key) =>
    kHostOwnedSettingKeys.contains(key) ||
    isAdminSecuritySettingKey(key) ||
    key.startsWith('fy_activation.');
