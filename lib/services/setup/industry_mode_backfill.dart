// تنصيباتٌ أنهت معالجَ التشغيل الأوّل واختارت الطاولاتِ قبل أن يكتب المعالجُ
// `industry_mode`: طاولاتُها مخفيّةٌ لأنّ «نوع النشاط» هو الحاكم.
//
// ⚠️ الغائبُ وحدَه يُملأ: من اختار نشاطاً من الإعدادات لا يُمسّ. ولا يُستدعى
// على عميلٍ أو مرآة — الإعدادُ يصلهما من الخادم.
library;

import '../../core/config/feature_key.dart';
import '../../core/config/industry_tables_policy.dart';
import '../../data/database/database.dart';

Future<void> backfillIndustryModeForTables(AppDatabase db) async {
  if (await db.getSettingValue('setup_completed') != 'true') return;
  if (await db.getSettingValue(FeatureKey.posTables.settingKey) != 'true') {
    return;
  }
  final mode = await db.getSettingValue(industryModeSettingKey);
  if (mode != null && mode.trim().isNotEmpty) return;
  await db.setSetting(
      industryModeSettingKey, industryModeForSetup(tables: true));
}
