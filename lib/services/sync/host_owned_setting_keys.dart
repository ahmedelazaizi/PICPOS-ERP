// S-01 / S-13: مفاتيح إعدادات يملكها الخادم/النظام (ترخيص، تجربة، انتقال
// الـbearer القديم). لا تُكتب عبر `POST /api/settings` ولا بمزامنة من عميل.
// المسارات الداخلية الشرعية تكتبها مباشرة بـ`db.setSetting` فلا تتأثر.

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
];

/// مراجعة أمنية S1–S5 (I3): مفتاح الإيقاف الشامل وتمكين مستخدم الهاتف يحرسان
/// أوامر الإدارة الموقَّعة؛ من يكتبهما عبر API أو مزامنة يعيد فتح ما أغلقه
/// المالك. يتغيّران فقط من واجهة سطح المكتب المحلية (`db.setSetting`).
bool isAdminSecuritySettingKey(String key) =>
    key == kAdminRemoteCommandsSettingKey ||
    key.startsWith(kMobileAdminUserSettingPrefix);

/// هل [key] يملكه الخادم فلا يُكتب من API/مزامنة؟
bool isHostOwnedSettingKey(String key) =>
    kHostOwnedSettingKeys.contains(key) || isAdminSecuritySettingKey(key);
