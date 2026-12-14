// م-ح-56 (ب) (ج2-12): تغييرُ النسبة الافتراضية للضريبة (`pos_default_tax_rate`)
// يُسجَّل بالقيمتين قبل/بعد في سجل النشاط.
//
// مسارُ `POST /api/settings` يُدقِّق هذا المفتاحَ سلفاً (المجموعة `tax` في
// `sensitive_settings_guard.dart`)، أمّا الحفظُ المحليُّ من شاشة الإعدادات
// (`SettingsRepositoryImpl.saveSetting`) فكان بلا أثر. هنا يُكتب السطرُ بالنمط
// نفسه (`settings_change` / `settings` / وصفٌ واحد) عبر
// [auditAppliedSensitiveSettings] كي لا يختلف الشكلُ بين المسارين.
//
//   * يُدقَّق التغييرُ الفعليُّ فقط (`16` و`0.16` بصيغتين لقيمةٍ واحدة لا يُسجَّل
//     إن تساويا رقماً)، فحفظُ الشاشة الجماعيُّ بلا تغيير لا يُنتج ضجيجاً؛
//   * أوّلُ كتابةٍ (لا قيمةَ سابقة: التهيئةُ الأولى) لا «قبل» لها فلا تُدقَّق؛
//   * لا مستخدمَ مسجَّلاً (سياقُ نظام) لا يُدقَّق ولا يُرفض؛
//   * السطرُ والحفظُ في معاملةٍ واحدة: فشلُ السجل يُلغي الحفظَ ولا يُبتلع.
import '../../domain/models/default_tax_rate.dart'
    show kDefaultTaxRateSettingKey;
import '../../services/api/sensitive_settings_guard.dart';
import '../database/database.dart';
import '../database/sync_interceptor.dart';

/// يحفظ [value] لمفتاح [key]، ويُدقِّقه بالقيمتين إن كان النسبةَ الافتراضيّة.
Future<void> setSettingWithTaxRateAudit(
  AppDatabase db,
  String key,
  String value,
) async {
  if (key != kDefaultTaxRateSettingKey) {
    await db.setSetting(key, value);
    return;
  }
  await db.transaction(() async {
    final old = await db.getSettingValue(key);
    await db.setSetting(key, value);
    final actor = SyncInterceptor.currentUserId;
    final group = sensitiveSettingGroupOf(key);
    if (actor == null || actor == 0 || group == null || old == null) return;
    if (!settingValueChanged(old, value)) return;
    await auditAppliedSensitiveSettings(
      db,
      actor,
      SensitiveSettingsVerdict(
        const [],
        [SensitiveSettingChange(key, group, old, value)],
      ),
    );
  });
}
