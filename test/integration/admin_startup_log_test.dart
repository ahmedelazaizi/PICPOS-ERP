import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/services/security_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('DEFECT-109: startup diagnostics preserve seeded credentials and secrets', () async {
    final dir = await Directory.systemTemp.createTemp('admin_startup_log_');
    DataDir.debugEnvironment = {'PICPOS_DATA_DIR': dir.path};
    final oldPrint = debugPrint;
    final lines = <String>[];
    debugPrint = (message, {wrapWidth}) => lines.add(message ?? '');
    final dbFile = File('${dir.path}/test.sqlite');
    var db = AppDatabase.withExecutor(markTestExecutor(NativeDatabase(dbFile)));
    addTearDown(() async {
      await db.close();
      debugPrint = oldPrint;
      // Deferred startup work must never fall back to the owner's data directory.
      // The isolated temporary directory remains valid until this test process exits.
    });
    await db.select(db.users).get();
    var admin = (await db.select(db.users).get()).firstWhere((u) => u.username == 'admin');
    final originalHash = admin.passwordHash;
    final originalSalt = admin.passwordSalt;
    expect(originalHash, startsWith(r'$argon2id$'));
    expect(lines.join('\n'), contains('defaultVerifies(admin/admin)=true'));
    expect(lines.join('\n'), isNot(contains('preserving custom password')));
    expect(lines.join('\n'), isNot(contains('resetting to')));
    await db.close();

    lines.clear();
    db = AppDatabase.withExecutor(markTestExecutor(NativeDatabase(dbFile)));
    admin = (await db.select(db.users).get()).firstWhere((u) => u.username == 'admin');
    expect(admin.passwordHash, originalHash);
    expect(admin.passwordSalt, originalSalt);
    expect(admin.forcePasswordChange, isTrue);
    expect(await db.authenticateUser('admin', 'admin'), isNotNull);
    final log = lines.join('\n');
    expect(log, contains('defaultVerifies(admin/admin)=true'));
    expect(log, contains('admin_password_customized=false'));
    expect(log, isNot(contains('preserving custom password')));
    expect(log, isNot(contains('resetting to')));
    for (final secret in [originalSalt, originalHash]) {
      expect(RegExp(RegExp.escape(secret)).hasMatch(log), isFalse);
      expect(RegExp(RegExp.escape(secret.substring(0, 8))).hasMatch(log), isFalse);
    }

    const customPassword = 'test-private-password-109';
    final customHash = await SecurityService.hashPasswordArgon2(customPassword);
    await db.customStatement("UPDATE users SET password_hash = ? WHERE username = 'admin'", [customHash]);
    await db.close();
    lines.clear();
    db = AppDatabase.withExecutor(markTestExecutor(NativeDatabase(dbFile)));
    admin = (await db.select(db.users).get()).firstWhere((u) => u.username == 'admin');
    final customLog = lines.join('\n');
    expect(admin.passwordHash, customHash);
    expect(customLog, contains('admin_password_customized=false'));
    expect(customLog, isNot(contains('preserving custom password')));
    for (final secret in [originalSalt, customHash, customPassword]) {
      expect(RegExp(RegExp.escape(secret)).hasMatch(customLog), isFalse);
    }
    await db.setSetting('admin_password_customized', 'true');
    await db.close();
    lines.clear();
    db = AppDatabase.withExecutor(markTestExecutor(NativeDatabase(dbFile)));
    admin = (await db.select(db.users).get()).firstWhere((u) => u.username == 'admin');
    expect(admin.passwordHash, customHash);
    expect(lines.join('\n'), contains(
      'admin_password_customized=true — preserving custom password',
    ));
  });
}
