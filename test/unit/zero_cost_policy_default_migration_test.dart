// هجرةُ «الافتراضي block» لـ`zero_cost_policy` (قرار المالك 2026-11-20).
//
// المنشآتُ القائمة بُذر لها `warn` قبل القرار، ولا تمييزَ في جدول `settings`
// (مفتاحٌ+قيمةٌ فقط) بين المبذور والمضبوط. القاعدةُ: `warn` بلا أثرِ ضبطٍ في
// سجلّ النشاط ⇒ مبذورٌ ⇒ يُحوَّل إلى `block` مرّةً واحدة. و`allow`/`block`
// لا تُمسّان أبداً. والتشغيلُ الثاني لا يفعل شيئاً (علَمٌ في settings).
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/role_grant_preflight_service.dart';
import 'package:picpos_erp/services/zero_cost_policy_default_migration_task.dart';

void main() {
  late AppDatabase db;
  // الإقلاعُ نفسُه يشغّل المهمّةَ على القاعدة الجديدة (فيُختم العلَمُ على block)؛
  // فنمحو العلَمَ لنحاكي تنصيبةً قائمةً قبل هذا الإصدار.
  setUp(() async {
    db = AppDatabase.forTesting();
    await db.customStatement(
        "DELETE FROM settings WHERE key = '$kZeroCostPolicyDefaultMigratedFlag'");
  });
  tearDown(() => db.close());

  Future<void> logExplicit(String newValue) => db.logActivity(
        userId: null,
        userName: 'مدير',
        action: 'settings_change',
        entityType: 'settings',
        description: 'تغيير إعداد: zero_cost_policy',
        newValue: newValue,
      );

  test('warn مبذورٌ بلا أثرِ ضبطٍ ⇒ block ويُختم العلَم', () async {
    await db.setSetting('zero_cost_policy', 'warn');

    final r = await ZeroCostPolicyDefaultMigrationTask(db).run();

    expect(r, ZeroCostPolicyMigrationResult.convertedWarnToBlock);
    expect(await db.getSettingValue('zero_cost_policy'), 'block');
    expect(await db.getSettingValue(kZeroCostPolicyDefaultMigratedFlag), 'true');
  });

  test('allow مضبوطٌ صراحةً لا يُمسّ ويُختم العلَم', () async {
    await db.setSetting('zero_cost_policy', 'allow');
    await logExplicit('allow');

    final r = await ZeroCostPolicyDefaultMigrationTask(db).run();

    expect(r, ZeroCostPolicyMigrationResult.keptExplicitOrOther);
    expect(await db.getSettingValue('zero_cost_policy'), 'allow');
    expect(await db.getSettingValue(kZeroCostPolicyDefaultMigratedFlag), 'true');
  });

  test('allow بلا أثرٍ في السجلّ أيضاً لا يُمسّ (لا تغيير لغير warn)', () async {
    await db.setSetting('zero_cost_policy', 'allow');
    await ZeroCostPolicyDefaultMigrationTask(db).run();
    expect(await db.getSettingValue('zero_cost_policy'), 'allow');
  });

  test('warn مضبوطٌ صراحةً (أثرٌ في سجلّ النشاط) يبقى warn', () async {
    await db.setSetting('zero_cost_policy', 'warn');
    await logExplicit('warn');

    final r = await ZeroCostPolicyDefaultMigrationTask(db).run();

    expect(r, ZeroCostPolicyMigrationResult.keptExplicitOrOther);
    expect(await db.getSettingValue('zero_cost_policy'), 'warn');
  });

  test('block يبقى block', () async {
    await db.setSetting('zero_cost_policy', 'block');
    await ZeroCostPolicyDefaultMigrationTask(db).run();
    expect(await db.getSettingValue('zero_cost_policy'), 'block');
  });

  test('المفتاحُ غائبٌ ⇒ لا يُكتب شيء، والعلَمُ لا يُختم (تتولّاه البذرة)',
      () async {
    await db.customStatement("DELETE FROM settings WHERE key = 'zero_cost_policy'");

    final r = await ZeroCostPolicyDefaultMigrationTask(db).run();

    expect(r, ZeroCostPolicyMigrationResult.noKey);
    expect(await db.getSettingValue('zero_cost_policy'), isNull);
    expect(await db.getSettingValue(kZeroCostPolicyDefaultMigratedFlag), isNull);
  });

  test('تشغيلٌ ثانٍ بعد الختم لا يفعل شيئاً: warn اختاره المشغّلُ لاحقاً يبقى',
      () async {
    await db.setSetting('zero_cost_policy', 'warn');
    await ZeroCostPolicyDefaultMigrationTask(db).run(); // ⇒ block
    // المشغّلُ يختار «تحذير وتسجيل» بعد الهجرة (يُسجَّل أثرُه).
    await db.setSetting('zero_cost_policy', 'warn');
    await logExplicit('warn');

    final r = await ZeroCostPolicyDefaultMigrationTask(db).run();

    expect(r, ZeroCostPolicyMigrationResult.alreadyDone);
    expect(await db.getSettingValue('zero_cost_policy'), 'warn');
  });

  test('تشغيلٌ ثانٍ حتى بلا أثرٍ لا يُحوّل (العلَمُ هو الحارس)', () async {
    await db.setSetting('zero_cost_policy', 'warn');
    await ZeroCostPolicyDefaultMigrationTask(db).run();
    await db.setSetting('zero_cost_policy', 'warn'); // كتابةٌ خارج المسار
    expect(await ZeroCostPolicyDefaultMigrationTask(db).run(),
        ZeroCostPolicyMigrationResult.alreadyDone);
    expect(await db.getSettingValue('zero_cost_policy'), 'warn');
  });

  test('تُستدعى من grantMissingDefaultsOnce (مسار الإقلاع)', () async {
    await db.setSetting('zero_cost_policy', 'warn');

    await RoleGrantPreflightService(db).grantMissingDefaultsOnce();

    expect(await db.getSettingValue('zero_cost_policy'), 'block');
  });
}
