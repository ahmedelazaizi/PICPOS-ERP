import '../../core/config/assistant_gate.dart';
import '../../data/database/database.dart';

/// رفضُ كتابةِ مفتاحٍ من مفاتيح المساعد. [code] ثابتٌ للاختبار، [message] للعرض.
class AssistantSettingsDenied implements Exception {
  const AssistantSettingsDenied(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => 'AssistantSettingsDenied($code): $message';
}

/// قراءةُ مفاتيح المساعد الثلاثة وكتابتُها — **الطريقُ الوحيد المشروع** للكتابة.
///
/// * الكتابةُ لمدير النظام وحدَه: تُعاد فحصُ الدور هنا عند كلّ كتابة (الواجهةُ
///   تُخفي القسمَ فقط)، بمرآة `EInvoiceMasterSwitch._isSystemAdmin`.
/// * كلُّ تغييرٍ يُدوَّن في `activity_logs` (الاستثناءُ الإداريُّ الوحيد المسموح
///   في وثيقة التصميم §4.2): المفتاحُ والقيمةُ القديمةُ والجديدةُ فقط.
/// * لا أسرارَ ولا نصَّ أسئلةٍ يمرّان من هنا.
class AssistantSettingsService {
  AssistantSettingsService(this._db);
  final AppDatabase _db;

  Future<bool> _isSystemAdmin(int userId) async {
    final user = await (_db.select(_db.users)..where((x) => x.id.equals(userId)))
        .getSingleOrNull();
    final roleId = user?.roleId;
    if (roleId == null || roleId == 0) return false;
    final role = await _db.getRoleById(roleId);
    return role != null && role.isSystemRole && role.name == 'مدير النظام';
  }

  /// الحكمُ الحاليّ. لا يرمي (الفشلُ ⇒ مطفأ).
  Future<AssistantSettings> read() => readAssistantSettings(_db.getSettingValue);

  /// يكتب [key] (أحدُ `kAssistantSettingKeys`) بقيمةٍ منطقيّة ويدوّن التغيير.
  Future<AssistantSettings> setFlag({
    required int actorUserId,
    required String key,
    required bool value,
  }) async {
    if (!isAssistantSettingKey(key)) {
      throw const AssistantSettingsDenied(
          'unknown_key', 'مفتاحٌ غير معروف للمساعد الذكي');
    }
    if (!await _isSystemAdmin(actorUserId)) {
      throw const AssistantSettingsDenied(
          'not_system_admin', 'إعدادات المساعد الذكي لمدير النظام وحده');
    }
    final before = await _db.getSettingValue(key);
    final user = await (_db.select(_db.users)
          ..where((x) => x.id.equals(actorUserId)))
        .getSingleOrNull();
    await _db.transaction(() async {
      await _db.setSetting(key, assistantFlagStorage(value));
      await _db.logActivity(
        userId: actorUserId,
        userName: user?.displayName ?? 'user#$actorUserId',
        action: 'assistant_setting_changed',
        entityType: 'settings',
        description: 'تغيير إعداد المساعد الذكي: $key',
        oldValue: before ?? '-',
        newValue: assistantFlagStorage(value),
      );
    });
    return read();
  }
}
