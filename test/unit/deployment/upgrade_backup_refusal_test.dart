// ن2: فشل نسخة ما قبل الترقية يصل من `reconcileWithDb` باسمه، لا كقاعدة تالفة.
// القاعدة تُفتح هنا كما يفتحها البرنامج: في الخلفية، وبعد `ensure` التي تبتلع.
import 'dart:io';

import 'package:drift/drift.dart' show QueryExecutor;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/deployment/reconcile_result.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/security_service.dart'
    show DatabaseKeyUnavailableException;
import 'package:shared_preferences/shared_preferences.dart';

/// قاعدة ترمي [error] عند كل فتح.
class _Refusing implements QueryExecutor {
  _Refusing(this.error);
  final Object error;
  @override
  dynamic noSuchMethod(Invocation i) => throw error;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late File file;

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (_) async => null);
    SharedPreferences.setMockInitialValues({});
    DiagnosticLogger.enableTestMode();
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    dir = Directory.systemTemp.createTempSync('picpos_refusal_');
    file = File(p.join(dir.path, 'main.db'));
    final db = AppDatabase.withExecutor(NativeDatabase(file));
    await db.setSetting('network_mode', 'server');
    await db.customStatement(
        'PRAGMA user_version = ${db.schemaVersion - 1}');
    await db.close();
    preMigrationBackupOverride = () async => null;
    liveDatabaseFileExistsOverride = () async => true;
  });
  tearDown(() {
    preMigrationBackupOverride = null;
    liveDatabaseFileExistsOverride = null;
    dir.deleteSync(recursive: true);
  });

  for (final (name, open) in [
    ('في الخلفية', () => NativeDatabase.createInBackground(file)),
    ('مباشرة', () => NativeDatabase(file)),
  ]) {
    test('نسخة ما قبل الترقية فشلت ($name): السبب يصل كما هو', () async {
      final db = AppDatabase.withExecutor(open());
      addTearDown(db.close);
      await expectLater(NetworkService.instance.reconcileWithDb(db),
          throwsA(isA<PreMigrationBackupFailedException>()));
      expect(
          DiagnosticLogger.testLog.where((l) => l.contains('DB_READ_ERROR')),
          isNotEmpty);
    });
  }

  for (final error in <Object>[
    const DatabaseKeyUnavailableException(),
    const PgSchemaParityException(reasonAr: 'لا صلاحية'),
  ]) {
    test('${error.runtimeType} يصل كما هو', () async {
      final db = AppDatabase.withExecutor(_Refusing(error));
      await expectLater(NetworkService.instance.reconcileWithDb(db),
          throwsA(same(error)));
    });
  }

  test('عطل آخر في القراءة يبقى كما كان: حكم لا استثناء', () async {
    final db = AppDatabase.withExecutor(_Refusing(StateError('disk')));
    final result = await NetworkService.instance.reconcileWithDb(db);
    expect((result as ReconcileInconsistent).reasonCode,
        ReconcileReasonCode.dbReadError);
  });
}