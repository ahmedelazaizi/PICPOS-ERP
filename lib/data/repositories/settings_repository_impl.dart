import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../database/database.dart';
// بـ prefix عن قصد: الملف ده فيه دوال بنفس أسماء دوال connection_io
// (`getBackupStats` مثلاً)، والاستدعاء غير المُسمّى بيحلّ لدالة الكلاس نفسها
// مش لدالة الملف — وde كان بيعمل استدعاء لا نهائي.
import '../database/backup_diagnostics.dart';
import '../database/connection.dart' as conn;
import '../database/wal_checkpoint.dart';
import '../../core/i18n/tr.dart';
import '../../domain/repositories/settings_repository.dart';
import '../../services/scale_access_guard.dart';
import 'base_repository.dart';
import 'default_tax_rate_audit.dart';

class SettingsRepositoryImpl extends BaseRepository<Setting> implements ISettingsRepository {
  SettingsRepositoryImpl(super.db);

  @override
  Stream<List<Setting>> watchAll() => db.select(db.settings).watch();

  @override
  Future<Setting?> getById(int id) async => null; // Settings use String keys

  @override
  Future<Map<String, String>> getAllSettings() async {
    final settingsArr = await db.getAllSettings();
    return {for (var s in settingsArr) s.key: s.value ?? ''};
  }

  @override
  Future<String?> getSetting(String key) {
    return db.getSettingValue(key);
  }

  @override
  Future<void> saveSetting(String key, String value) async {
    // SEC-3: بادئاتُ باركود الميزان إعدادُ شركة — `settings_scale` + نطاقُ الشركة.
    await ScaleAccessGuard.requireForSetting(key, value, db: db);
    // م-ح-56 (ب): النسبةُ الافتراضيّةُ للضريبة تُدقَّق بالقيمتين قبل/بعد.
    await setSettingWithTaxRateAudit(db, key, value);
  }

  @override
  Future<void> saveCompanyInfo({
    required String name,
    String? phone,
    String? address,
    String? taxId,
  }) async {
    await db.setSetting('companyName', name);
    if (phone != null) await db.setSetting('companyPhone', phone);
    if (address != null) await db.setSetting('companyAddress', address);
    if (taxId != null) await db.setSetting('companyTaxId', taxId);
  }

  @override
  Future<List<String>> getAvailableBackups() async {
    if (kIsWeb) return [];
    final entities = await conn.listBackups();
    return entities.map((e) => e.path).toList();
  }

  @override
  Future<String?> createBackup() async {
    if (kIsWeb) return null;
    // م-3 (BLK-1): بياناتُ هذا الجهاز في PostgreSQL لا في الملفّ المحلّيّ، فنسخُه
    // كان يقول «نجح» لنسخةٍ بلا فاتورةٍ واحدة.
    if (db.isPostgres) {
      BackupDiagnostics.lastFailure = tr(
          'بيانات هذا الجهاز في PostgreSQL ولا تُنسخ من البرنامج. استعمل سكربت النسخ المجدول (docs/ops/POSTGRES-BACKUP.md) أو اتصل بالدعم');
      return null;
    }
    // تفريغ الـ WAL قبل النسخ عشان النسخة تعكس الحالة دلوقتي — من غيره
    // بتعكس آخر تفريغ تلقائي بس. مش إجباري: نسخة ناقصة أحسن من ولا نسخة.
    return conn.createDatabaseBackup(
      checkpoint: () => walCheckpointTruncate(db),
      // H5: لقطة متسقة (VACUUM INTO على اتصال قراءة مستقل) + فحص قبل الاعتماد.
      snapshot: conn.snapshotViaReaderConnection,
    );
  }

  @override
  Future<Map<String, dynamic>> getBackupStats() async {
    if (kIsWeb) return {'count': 0, 'totalSize': 0, 'lastBackup': null};
    return conn.getBackupStats();
  }

  @override
  Future<bool> exportBackup(String destinationFolder) async {
    if (kIsWeb) return false;
    return conn.exportBackupToPath(destinationFolder);
  }

  @override
  Future<bool> deleteBackup(String path) async {
    if (kIsWeb) return false;
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
        return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  @override
  Future<bool> restoreBackup(String path) async {
    if (kIsWeb) return false;
    return conn.restoreDatabaseBackup(path);
  }

  @override
  Future<Map<String, dynamic>> getReceiptSettings() {
    return db.getReceiptSettingsMap();
  }

  @override
  Future<void> saveReceiptSettings({
    String? companyName,
    String? companyAddress,
    String? companyPhone,
    String? companyPhone2,
    String? companyEmail,
    String? taxNumber,
    String? headerText,
    String? footerText,
    String? termsText,
    dynamic logoImage,
    bool? showLogo,
    bool? showQrCode,
    bool? showBarcode,
    bool? showTaxDetails,
    bool? showItemCode,
    bool? showSalesperson,
    bool? showCustomerInfo,
    int? headerFontSize,
    int? bodyFontSize,
    int? footerFontSize,
    int? paperWidth,
    String? currencySymbol,
  }) {
    return db.saveReceiptSettings(
      companyName: companyName,
      companyAddress: companyAddress,
      companyPhone: companyPhone,
      companyPhone2: companyPhone2,
      companyEmail: companyEmail,
      taxNumber: taxNumber,
      headerText: headerText,
      footerText: footerText,
      termsText: termsText,
      logoImage: logoImage,
      showLogo: showLogo,
      showQrCode: showQrCode,
      showBarcode: showBarcode,
      showTaxDetails: showTaxDetails,
      showItemCode: showItemCode,
      showSalesperson: showSalesperson,
      showCustomerInfo: showCustomerInfo,
      headerFontSize: headerFontSize,
      bodyFontSize: bodyFontSize,
      footerFontSize: footerFontSize,
      paperWidth: paperWidth,
      currencySymbol: currencySymbol,
    );
  }

  @override
  Stream<dynamic> watchReceiptSettings() {
    return db.watchReceiptSettings();
  }

  @override
  Stream<String?> watchSettingValue(String key) {
    return db.watchSettingValue(key);
  }
}
