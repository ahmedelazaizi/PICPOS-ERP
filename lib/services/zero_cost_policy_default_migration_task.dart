// مهمّةُ إقلاعٍ واحدة: تحويلُ `zero_cost_policy` المبذورِ `warn` إلى `block`
// (قرار المالك 2026-11-20: «منع الصرف والبيع بتكلفة صفرية افتراضياً»).
//
// المشكلة: المنشآتُ القائمة بُذر لها `warn` قبل القرار، وبذرةُ اليوم تزرع
// `block` للجديدة فقط. وجدولُ `settings` (مفتاحٌ + قيمةٌ فقط، بلا تاريخ ولا
// مصدر) لا يُميّز «مبذورٌ» عن «ضبطه مشغّلٌ بنفسه».
//
// القاعدةُ المعتمدة (الأدقّ المتاحة بلا مخطّط جديد):
//  • الأثرُ الوحيد لضبطٍ صريح هو سجلُّ النشاط: واجهةُ الإعداد وبوّابةُ
//    `POST /api/settings` تسجّلان `settings_change` بوصفٍ يحوي
//    `zero_cost_policy`. فـ`warn` **بلا** هذا الأثر ⇒ مبذورٌ ⇒ يُحوَّل إلى
//    `block`؛ و`warn` **معه** ⇒ اختيارُ مشغّلٍ ⇒ يبقى.
//  • `allow` و`block` (وأيُّ قيمةٍ أخرى) لا تُمسّ إطلاقاً.
//  • متساويةُ الأثر: علَمٌ في `settings` يُختم بعد التقييم، فلا يُعاد الفحصُ
//    (ومن اختار `warn` بعد الهجرة لا يُردّ). ولا يُختم حين يغيب المفتاحُ
//    أصلاً (تتولّاه البذرةُ بـ`block`).
//
// ⚠️ المخاطرةُ المعلومة: مشغّلٌ ضبط `warn` قبل هذا الإصدار بطريقةٍ لا تترك
// أثراً (SQL يدوي/نسخةٌ استُعيدت) يُحوَّل خطأً إلى `block`. وهذا الاتجاهُ
// الآمن: الأسوأ فيه رسالةُ منعٍ تُرشده إلى الإعداد الجديد، بينما الاتجاهُ
// المعاكس يُبقي تكلفةً صفريةً صامتةً في قيود الأرباح. ولم يكن لـ`warn`
// واجهةٌ قبل اليوم فلا ضبطَ صريحَ مشروعاً قبلها.

import 'package:drift/drift.dart' show StringExpressionOperators;

import '../data/database/database.dart';

const String kZeroCostPolicyKey = 'zero_cost_policy';
const String kZeroCostPolicyDefaultMigratedFlag =
    'zero_cost_policy_default_migrated_v1';

enum ZeroCostPolicyMigrationResult {
  /// `warn` مبذورٌ حُوِّل إلى `block`.
  convertedWarnToBlock,

  /// القيمةُ ليست `warn` مبذوراً (block/allow/ضبطٌ صريح) — لم يُمسّ شيء.
  keptExplicitOrOther,

  /// الهجرةُ نُفِّذت سابقاً (العلَمُ مختوم).
  alreadyDone,

  /// لا صفَّ للمفتاح — لا شيء يُحوَّل ولا يُختم العلَم.
  noKey,
}

class ZeroCostPolicyDefaultMigrationTask {
  ZeroCostPolicyDefaultMigrationTask(this.db);

  final AppDatabase db;

  Future<ZeroCostPolicyMigrationResult> run() async {
    if (await db.getSettingValue(kZeroCostPolicyDefaultMigratedFlag) ==
        'true') {
      return ZeroCostPolicyMigrationResult.alreadyDone;
    }
    final current = await db.getSettingValue(kZeroCostPolicyKey);
    if (current == null) return ZeroCostPolicyMigrationResult.noKey;

    var result = ZeroCostPolicyMigrationResult.keptExplicitOrOther;
    if (current.trim().toLowerCase() == 'warn' &&
        !await _hasExplicitSetTrace()) {
      await db.setSetting(kZeroCostPolicyKey, 'block');
      await db.logActivity(
        userId: null,
        userName: 'system',
        action: 'settings_migration',
        entityType: 'settings',
        description:
            'ترحيلُ $kZeroCostPolicyKey من «تحذير» المبذور إلى «منع» (القرار الافتراضي)',
        oldValue: 'warn',
        newValue: 'block',
      );
      result = ZeroCostPolicyMigrationResult.convertedWarnToBlock;
    }
    // الختمُ بعد النجاح لا قبله: فشلٌ في المنتصف يُعاد في الإقلاع التالي.
    await db.setSetting(kZeroCostPolicyDefaultMigratedFlag, 'true');
    return result;
  }

  Future<bool> _hasExplicitSetTrace() async {
    final rows = await (db.select(db.activityLogs)
          ..where((l) => l.action.equals('settings_change'))
          ..where((l) => l.description.like('%$kZeroCostPolicyKey%'))
          ..limit(1))
        .get();
    return rows.isNotEmpty;
  }
}
