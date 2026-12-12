// SEC-3 (ق-10 / العيب 309): حراسةٌ لكلّ عمليةِ ميزانٍ على حدة.
//
// كانت `settings_scale` تفتح شاشةَ الميزان وكلَّ عملياتها بلا أيّ فحصٍ داخليّ.
// الميزانُ يعمل على الكمبيوتر محلّياً (لا مسارَ له على المضيف) فتُفحص العمليةُ
// عند طبقة المستودع/الخدمة المحلّية التي يمرّ عليها كلُّ مستدعٍ، لا في الواجهة.
//
// العمليةُ ← الرموز القائمة (لا رمزَ جديد):
//   * تعريفُ الأجهزة وتعديلُها وحذفُها وتفعيلُها  ← `settings_scale`
//   * ترحيلُ الأصناف والأسعار إلى الميزان         ← `products_scale_upload`
//   * مسحُ ذاكرة الميزان                          ← الاثنان معاً (+ تدقيق)
//   * تعديلُ بادئات الباركود (إعدادُ شركة)        ← `settings_scale` + نطاقُ الشركة كلِّها
//
// نطاقُ الجهاز بالفرع بلا عمودٍ جديد: مفتاحُ إعدادٍ `scale_device_branch_<id>`
// يربط الجهازَ بفرعه (قرارُ ق-10: «إلى حين النافذة مفتاحُ إعدادٍ يربط الجهازَ
// بالفرع»). جهازٌ مربوطٌ لا يمسّه إلا من يملك فرعَه؛ وجهازٌ غيرُ مربوطٍ يبقى على
// سلوكه السابق (بلا حصر فرع). عمودُ `branch_id` الحقيقيّ يلزمه مخطّط.
import '../core/permissions/permission_codes.dart';
import '../data/database/database.dart';
import '../data/database/sync_interceptor.dart';
import '../domain/printing/scale_barcode_config.dart';

/// عملياتُ الميزان التي تُفصل بالصلاحيات.
enum ScaleOperation { defineDevice, uploadItems, clearMemory, editPrefixes }

class ScaleAccessGuard {
  ScaleAccessGuard._();

  /// مفاتيحُ بادئات الباركود (إعدادُ شركة).
  static const List<String> prefixKeys = [
    ScaleBarcodeConfig.weightPrefixKey,
    ScaleBarcodeConfig.pricePrefixKey,
    ScaleBarcodeConfig.fallbackPrefixKey,
  ];

  static const String deviceBranchKeyPrefix = 'scale_device_branch_';

  /// مفتاحُ ربط جهازٍ بفرع.
  static String deviceBranchKey(int scaleId) => '$deviceBranchKeyPrefix$scaleId';

  /// الرموزُ القائمةُ المطلوبةُ مجتمعةً لكلّ عملية.
  static List<String> codesFor(ScaleOperation op) {
    switch (op) {
      case ScaleOperation.defineDevice:
        return const [PermissionCodes.settingsScale];
      case ScaleOperation.uploadItems:
        return const [PermissionCodes.productsScaleUpload];
      case ScaleOperation.clearMemory:
        return const [
          PermissionCodes.settingsScale,
          PermissionCodes.productsScaleUpload,
        ];
      case ScaleOperation.editPrefixes:
        return const [PermissionCodes.settingsScale];
    }
  }

  static String _what(ScaleOperation op) {
    switch (op) {
      case ScaleOperation.defineDevice:
        return 'تعريف أجهزة الميزان';
      case ScaleOperation.uploadItems:
        return 'ترحيل الأصناف إلى الميزان';
      case ScaleOperation.clearMemory:
        return 'مسح ذاكرة الميزان';
      case ScaleOperation.editPrefixes:
        return 'تعديل بادئات باركود الميزان';
    }
  }

  /// يفحص [op] للمستخدم الجاري (`SyncInterceptor.currentUserId`).
  /// بلا مستخدمٍ جارٍ (مهمّةُ خلفيّة/اختبار بلا جلسة) لا شخصَ يُفحص فيمرّ، كباقي
  /// بوّاباتِ المستودع (`requireAmbient`).
  ///
  /// [scaleId]: يُفحص نطاقُ فرع الجهاز المربوط. [userId]/[db]: للاختبار.
  static Future<void> require(
    ScaleOperation op, {
    int? scaleId,
    AppDatabase? db,
    int? userId,
  }) async {
    final uid = userId ?? SyncInterceptor.currentUserId;
    if (uid == null || uid == 0) return;
    final d = db ?? AppDatabase();
    for (final code in codesFor(op)) {
      await d.permissionEnforcer.requireCode(
        userId: uid,
        code: code,
        what: _what(op),
      );
    }
    if (op == ScaleOperation.editPrefixes && !await hasCompanyScope(d, uid)) {
      throw PermissionDeniedException(
        PermissionCodes.settingsScale,
        'permission_denied:${PermissionCodes.settingsScale} — بادئات الباركود '
        'إعدادُ شركة لا يعدّله إلا من يملك نطاق الشركة كلَّها',
      );
    }
    if (scaleId != null && !await deviceInScope(d, uid, scaleId)) {
      throw PermissionDeniedException(
        PermissionCodes.settingsScale,
        'permission_denied:${PermissionCodes.settingsScale} — جهازُ الميزان '
        'مربوطٌ بفرعٍ خارج نطاقك',
      );
    }
  }

  /// بادئةُ باركود تُكتب؟ يفحص فقط إن تغيّرت القيمة (إعادةُ حفظ القيمة الحالية
  /// لا تتطلّب شيئاً).
  static Future<void> requireForSetting(
    String key,
    String value, {
    AppDatabase? db,
    int? userId,
  }) async {
    if (!prefixKeys.contains(key)) return;
    final uid = userId ?? SyncInterceptor.currentUserId;
    if (uid == null || uid == 0) return;
    final d = db ?? AppDatabase();
    final current = await d.getSettingValue(key);
    if ((current ?? '') == value) return;
    await require(ScaleOperation.editPrefixes, db: d, userId: uid);
  }

  /// نطاقُ الشركة كلِّها: مميَّزٌ بلا حصر فروع، أو يملك كلَّ الفروع القائمة.
  static Future<bool> hasCompanyScope(AppDatabase db, int userId) async {
    if (await db.isFullBranchAccessUser(userId)) return true;
    final mine = (await db.getUserAccessibleBranchIds(userId)).toSet();
    if (mine.isEmpty) return false;
    final all = (await db.select(db.branches).get()).map((b) => b.id).toSet();
    return all.isNotEmpty && all.every(mine.contains);
  }

  /// هل الجهازُ ضمن نطاق المستخدم؟ غيرُ المربوط ⇒ نعم (سلوكُ ما قبل SEC-3).
  static Future<bool> deviceInScope(
    AppDatabase db,
    int userId,
    int scaleId,
  ) async {
    final raw = await db.getSettingValue(deviceBranchKey(scaleId));
    final branchId = int.tryParse((raw ?? '').trim());
    if (branchId == null) return true;
    if (await db.isFullBranchAccessUser(userId)) return true;
    return (await db.getUserAccessibleBranchIds(userId)).contains(branchId);
  }
}
