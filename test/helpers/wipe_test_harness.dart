// حزام مشترك لاختبارات تعمل فيها DataWipeService: PathProvider وهمي + ملف قاعدة مزروع ليجد
// `createDatabaseBackup` ما ينسخه (منسوخ من data_wipe_service_test.dart).
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:picpos_erp/data/database/connection_io.dart';

class FakePathProvider extends PathProviderPlatform {
  FakePathProvider(this.docsPath);
  final String docsPath;
  @override
  Future<String?> getApplicationDocumentsPath() async => docsPath;
}

class _PlantDb extends GeneratedDatabase {
  _PlantDb(File f) : super(NativeDatabase(f));
  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];
  @override
  int get schemaVersion => 1;
}

/// يزرع ملف قاعدة صغيراً في «مجلد المستندات» ليجد `createDatabaseBackup` ما ينسخه.
Future<void> plantDatabaseFile(Directory docsDir) async {
  final planted = _PlantDb(File('${docsDir.path}${Platform.pathSeparator}${getDatabaseFileName()}'));
  try {
    await planted.customStatement('CREATE TABLE plant_marker (v TEXT)');
    await planted.customStatement("INSERT INTO plant_marker VALUES ('planted')");
  } finally {
    await planted.close();
  }
}