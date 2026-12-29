import '../data/database/database.dart';
import 'api/client_schema_gate.dart';
import 'delta_pull_service.dart';
import 'host_schema_feature_guard.dart';
import 'server_proxy.dart';
import 'sync/host_epoch_follow.dart';
import 'sync/schema_v203_sync_tables.dart';

/// اختلاف المخطط بين الجهاز والرئيسي في سحب الدلتا، من الجهتين:
///
///  * رئيسي أقدم: لا يُطلب منه جدول لا يعرفه (`kPullTableHostSchema`).
///  * جهاز رُقّي: ما سحبه وهو أقدم وصله بلا الأعمدة الجديدة (ينزعها الرئيسي)
///    وتقدمت علامته، فلا تُطلب تلك الصفوف ثانية. تُفتح علامات جداولها مرة
///    واحدة بعد الترقية؛ والتطبيق إدراج متساوي الأثر، فلا تكرار.
class DeltaPullSchemaFollow {
  /// المخطط الذي كُتبت عليه العلامات المحفوظة. ببادئتها، فهو مثلها محلي للجهاز
  /// في الاتجاهين (`isDeviceLocalSettingKey`).
  static const settingKey = '_watermark__schema';

  bool _followed = false;

  void reset() => _followed = false;

  /// هل يُسحب [table] الآن؟
  Future<bool> ready(AppDatabase db, String table) async {
    // خ-1: بيانات الرئيسي استُبدلت: لا سحب قبل مراجعة المدير.
    await HostEpochFollow.instance.beforeSync();
    if (await HostEpochFollow.instance.halted()) return false;
    await reopenAfterUpgrade(db);
    final needed = kPullTableHostSchema[table];
    if (needed == null) return true;
    final guard = HostSchemaFeatureGuard.instance;
    if (guard.observedHostSchema == null) {
      final health = await ServerProxy.instance.hostHealth();
      if (health != null) guard.observeHostJson(health);
    }
    return (guard.observedHostSchema ?? 0) >= needed;
  }

  Future<void> reopenAfterUpgrade(AppDatabase db) async {
    if (_followed) return;
    final current = db.schemaVersion;
    // بلا قيمة: كتب العلامات برنامج سبق هذا المفتاح، وأقدمه المنشور 195.
    final written = int.tryParse(await db.getSettingValue(settingKey) ?? '') ??
        ClientSchemaGate.legacySchema;
    if (written < current) {
      await db.transaction(() async {
        for (final table in DeltaPullService.pullTables) {
          if (ClientSchemaGate.columnsToStrip(table, written).isEmpty) continue;
          final key = '_watermark__$table';
          if ((await db.getSettingValue(key) ?? '').isEmpty) continue;
          await db.setSetting(key, '');
        }
        await db.setSetting(settingKey, '$current');
      });
    }
    _followed = true;
  }
}