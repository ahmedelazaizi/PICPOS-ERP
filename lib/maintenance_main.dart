// Entry point of the maintenance tool, a program separate from PicPos:
//   tool\maintenance\build.ps1
//
// It opens the database of the PicPos installed on this device the way PicPos
// does: the same settings store, the same SQLCipher key from the Windows secure
// store of the signed-in Windows user, the same PostgreSQL connection. It never
// creates a database and never falls back from PostgreSQL to the local file.
//
// Build it from the same version as the installed PicPos: opening the database
// brings its schema to the version of the program that opens it.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'core/config/data_dir_plugins.dart' show installDataDirPluginRedirects;
import 'core/config/db_instance_guard.dart';
import 'core/i18n/tr.dart';
import 'data/database/connection.dart'
    show
        checkDatabaseKeyGate,
        getDatabasePath,
        openPostgresConnection,
        testPostgresConnection;
import 'data/database/database.dart';
import 'data/database/pg_config.dart';
import 'presentation/maintenance/maintenance_app.dart';
import 'services/maintenance/maintenance_access.dart';
import 'services/network_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installDataDirPluginRedirects();
  await I18nCatalog.load();
  GoogleFonts.config.allowRuntimeFetching = false;
  await windowManager.ensureInitialized();
  await windowManager.setTitle(tr('PicPos — أداة صيانة قاعدة البيانات'));

  MaintenanceApp app;
  try {
    app = MaintenanceApp.signIn(MaintenanceAccess(await _openDatabase()));
  } on _CannotStart catch (e) {
    app = MaintenanceApp.blocked(e.message);
  } catch (e) {
    app = MaintenanceApp.blocked(tr('تعذّر فتح قاعدة البيانات: {e}', {'e': e}));
  }
  runApp(app);
}

class _CannotStart implements Exception {
  const _CannotStart(this.message);
  final String message;
}

Future<AppDatabase> _openDatabase() async {
  await NetworkService.instance.loadSettings();
  if (NetworkService.instance.isBranchScopedDevice) {
    throw _CannotStart(tr(
        'هذا جهاز فرعي (عميل). بياناته نسخة من الجهاز الرئيسي؛ شغّل الأداة على الجهاز الرئيسي.'));
  }
  final prefs = await SharedPreferences.getInstance();
  final onPostgres = await PostgresConfig.loadMode() == DatabaseMode.postgres &&
      (prefs.getBool('pg_provisioned_ok') ?? false);
  final db = onPostgres ? await _postgres() : await _sqlite();
  await db.customSelect('SELECT 1').get(); // opens it now, not on first use
  return db;
}

Future<AppDatabase> _postgres() async {
  final config = await PostgresConfig.load();
  final problem = await testPostgresConnection(config);
  if (problem != null) {
    throw _CannotStart(tr(
        'خادم PostgreSQL غير متاح ({server}). شغّله ثم أعد فتح الأداة. السبب: {why}',
        {'server': config.displayString, 'why': problem.split('\n').first}));
  }
  return AppDatabase.withExecutor(openPostgresConnection(config),
      isPostgres: true);
}

Future<AppDatabase> _sqlite() async {
  final path = await getDatabasePath();
  if (!File(path).existsSync()) {
    throw _CannotStart(tr(
        'لا توجد قاعدة بيانات PicPos لهذا المستخدم على هذا الجهاز ({path}). سجّل الدخول إلى Windows بالمستخدم الذي يشغّل PicPos.',
        {'path': path}));
  }
  if (!await claimDbInstance(path)) {
    throw _CannotStart(tr('PicPos يعمل الآن على هذا الجهاز. أغلقه ثم أعد فتح الأداة.'));
  }
  if (await checkDatabaseKeyGate() != null) {
    throw _CannotStart(tr(
        'لم يُعثر على مفتاح تشفير القاعدة على هذا الجهاز. افتح PicPos وأكمل استرداد المفتاح، ثم أعد فتح الأداة.'));
  }
  return AppDatabase();
}
