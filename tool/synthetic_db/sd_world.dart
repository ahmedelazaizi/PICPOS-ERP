// عالَم التوليد: يفتح قاعدة SQLCipher حقيقية بمسار الإقلاع الإنتاجي (resolveDatabaseKey + openConnection)
// داخل مجلد بيانات معزول، ويبني الخدمات المالية نفسها التي تستعملها الشاشات.
// ignore_for_file: avoid_print, depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:drift/drift.dart' show QueryInterceptor, ApplyInterceptor;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/core/config/data_dir_plugins.dart';
import 'package:picpos_erp/data/database/connection.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/db_paths.dart';
import 'package:picpos_erp/data/providers/providers.dart';
// ignore_for_file: unnecessary_import
import 'package:picpos_erp/data/repositories/purchases_repository_impl.dart';
import 'package:picpos_erp/data/repositories/sales_repository_impl.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/data/repositories/treasury_repository_impl.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/db_key_boot.dart';

/// مفتاح اختبار عشوائي (64 hex) من Rng النظام (غير حتمي عن قصد: المفتاح ليس بيانات).
String randomKeyHex() {
  final r = math.Random.secure();
  return List.generate(32, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

class SynthWorld {
  SynthWorld._(this.dir, this.db, this.container, this.accounting);

  final Directory dir;
  final AppDatabase db;
  final ProviderContainer container;
  final AccountingService accounting;

  late final SalesTransactionOrchestrator sales = SalesTransactionOrchestrator(db, accounting);
  late final SalesRepositoryImpl salesRepo = SalesRepositoryImpl(db, accounting);
  late final PurchasesRepositoryImpl purchases = PurchasesRepositoryImpl(db, accounting);

  /// يهيّئ مجلد البيانات المعزول: support/secure_storage.json بالمفتاح، ثم يفتح القاعدة (تُنشأ وتُبذَر).
  /// [useRealEnv] true = PICPOS_DATA_DIR مضبوط فعلاً من الخارج (مشغّل ps1)، وإلا نستعمل debugEnvironment.
  static Future<SynthWorld> boot(Directory dir, String keyHex, {QueryInterceptor? interceptor}) async {
    dir.createSync(recursive: true);
    final support = Directory(p.join(dir.path, 'support'))..createSync(recursive: true);
    // اسم الملف يتبع العلامة/الـflavor الفعليين (الافتراضُ picpos؛ لو مُرِّر APP_BRAND آخر لاختلف الاسم عن picpos_unified.db).
    final slot = getDatabaseFileName();
    File(p.join(support.path, 'secure_storage.json')).writeAsStringSync(
      jsonEncode({
        'db_key_v2__$slot': keyHex,
        'db_key_v2_shadow__$slot': keyHex,
      }),
      encoding: utf8,
    );
    DataDir.debugEnvironment = {'PICPOS_DATA_DIR': dir.path};
    installDataDirPluginRedirects();
    DbKeyBoot.resetMemo();
    final db = AppDatabase.withExecutor(interceptor == null ? openConnection() : openConnection().interceptWith(interceptor));
    await db.customSelect('SELECT 1').get(); // يفتح ويبذر (onCreate/beforeOpen)
    // أداء التوليد فقط: لا fsync لكل معاملة (الناتج ملف يُغلق بـcheckpoint كامل؛ لا أثر على المحتوى/المسارات).
    // SYNTH_DURABLE=1 يبقي الإعداد الإنتاجي.
    if (Platform.environment['SYNTH_DURABLE'] != '1') {
      await db.customStatement('PRAGMA synchronous = OFF');
      await db.customStatement('PRAGMA temp_store = MEMORY');
    }
    await db.syncDefaultAccounts();
    late final ProviderContainer c;
    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      accountingServiceProvider.overrideWith((ref) => AccountingService(
            ref.watch(accountingRepositoryProvider),
            ref.watch(partiesRepositoryProvider),
            TreasuryRepositoryImpl(db, ref),
            ref.watch(productRepositoryProvider),
            ref.watch(inventoryRepositoryProvider),
            ref.watch(settingsRepositoryProvider),
            ref.watch(auditRepositoryProvider),
          )),
    ]);
    return SynthWorld._(dir, db, c, c.read(accountingServiceProvider));
  }

  Future<void> close() async {
    container.dispose();
    await db.close();
    DataDir.debugEnvironment = null;
  }

  /// يمنح دوراً كل صلاحيات تدفقات البيع/المرتجع/الإلغاء المطلوبة.
  Future<void> grantAllSalesPerms(int roleId) async {
    final all = await db.select(db.permissions).get();
    for (final perm in all) {
      try {
        await db.addPermissionToRole(roleId, perm.id);
      } catch (_) {}
    }
  }
}
