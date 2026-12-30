// ع-8: نسخةٌ من جهازٍ آخر — ما يلزم لفتحها، وأسبابُ رفضها، وأنّ الرفض لا يترك أثراً.
// بمحاكي المحرّك؛ والمسارُ على SQLCipher الحقيقيّ في
// test/integration/restore_on_another_device_real_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/data/database/foreign_restore.dart';
import 'package:picpos_erp/data/database/pending_restore.dart';
import 'package:picpos_erp/data/database/schema_version_limit.dart';
import 'package:picpos_erp/services/backup/restore_attempt.dart';
import 'package:picpos_erp/services/db_key_recovery.dart';
import 'package:picpos_erp/services/db_key_types.dart';
import 'package:picpos_erp/services/db_keyinfo_file.dart';

import '../helpers/db_key_harness.dart';

void main() {
  final foreignKey = DbKey.raw('b' * 64);
  final hereKey = DbKey.raw('c' * 64);
  final code = RecoveryCode.generate();
  const tables = {'parties': 7, 'journal_entry_lines': 40};

  late DbKeyHarness here;
  late File backup;

  Future<void> writeKeyInfo({
    DbKeyKind kind = DbKeyKind.rawV2,
    bool envelope = true,
  }) async =>
      KeyInfoFile.write(
        backup,
        KeyInfo(
          kind: kind,
          createdAt: '2026-01-01T00:00:00',
          recoveryEnvelope: envelope
              ? await RecoveryEnvelope.wrap(foreignKey.value, code,
                  memoryKb: 64, iterations: 1)
              : null,
        ),
      );

  Future<RestoreAttempt> attempt([String? secret]) => ForeignRestore.schedule(
      backup.path, here.path,
      secret: secret, manager: here.manager());

  File pending() => here.sibling(PendingRestore.pendingSuffix);

  /// كلُّ ما في مجلد القاعدة، بمحتواه.
  Map<String, String> folder() => {
        for (final f in here.dir.listSync().whereType<File>())
          p.basename(f.path): f.readAsStringSync(),
      };

  setUp(() async {
    here = DbKeyHarness();
    await here.manager().writeSlots('picpos_unified.db', hereKey.value);
    await FakeSqlCipherEngine.create(here.db, hereKey);
    final usb = Directory(p.join(here.dir.path, 'usb'))..createSync();
    backup = File(p.join(usb.path, 'picpos_unified.db_backup_1.db'));
    await FakeSqlCipherEngine.create(backup, foreignKey, tables: tables);
  });
  tearDown(() => here.dispose());

  /// [secret] يُرفض بـ[expected]، والمجلدُ والتخزينُ كما كانا.
  Future<void> expectRefused(RestoreAttempt expected, [String? secret]) async {
    final files = folder();
    final secrets = Map.of(here.memory.values);
    expect(await attempt(secret), expected);
    expect(folder(), files);
    expect(here.memory.values, secrets);
  }

  test('الرمز الصحيح: تُجدول بمفتاح هذا الجهاز، والحيّة والتخزين كما هما',
      () async {
    await writeKeyInfo();
    final live = here.db.readAsStringSync();
    final secrets = Map.of(here.memory.values);

    expect(await attempt(code), RestoreAttempt.scheduled);

    final staged = await here.engine.inspect(pending(), hereKey);
    expect(staged.tableRowCounts, tables);
    expect(here.db.readAsStringSync(), live);
    expect(here.memory.values, secrets);
    expect(folder().keys.where((n) => n.contains('restore')),
        [p.basename(pending().path)]);
  });

  test('بلا رمز يُطلب، وبرمز خاطئ يُرفض، بلا أثر', () async {
    await writeKeyInfo();
    await expectRefused(RestoreAttempt.needsRecoveryCode);
    await expectRefused(RestoreAttempt.wrongSecret, RecoveryCode.generate());
    await expectRefused(RestoreAttempt.wrongSecret, 'abc');
  });

  test('غلافٌ معبوث به يُرفض كرمز خاطئ', () async {
    await writeKeyInfo();
    final side = KeyInfoFile.of(backup);
    side.writeAsStringSync(side
        .readAsStringSync()
        .replaceFirst(RegExp('"ct": "....'), '"ct": "AAAA'));
    await expectRefused(RestoreAttempt.wrongSecret, code);
  });

  test('بلا keyinfo بجانبها', () => expectRefused(RestoreAttempt.noKeyInfo));

  test('مفتاحٌ مشتقٌّ من جهازها، أو بلا غلاف: لا تُفتح إلا عليه', () async {
    await writeKeyInfo(kind: DbKeyKind.legacyDerived);
    await expectRefused(RestoreAttempt.deviceBound, code);
    await writeKeyInfo(envelope: false);
    await expectRefused(RestoreAttempt.deviceBound, code);
  });

  test('إصدارٌ أحدث، وتالفة، وملفُّ مفتاحٍ لنسخة أخرى', () async {
    await writeKeyInfo();
    await FakeSqlCipherEngine.create(backup, foreignKey,
        userVersion: kMaxSupportedSchemaVersion + 1);
    await expectRefused(RestoreAttempt.newerVersion, code);
    await FakeSqlCipherEngine.create(backup, foreignKey, quickCheckOk: false);
    await expectRefused(RestoreAttempt.damaged, code);
    await FakeSqlCipherEngine.create(backup, DbKey.raw('d' * 64));
    await expectRefused(RestoreAttempt.damaged, code);
  });

  test('نسخةُ هذا الجهاز التي رُفضت لمحتواها: السببُ لا طلبُ رمز', () async {
    await writeKeyInfo();
    await FakeSqlCipherEngine.create(backup, hereKey, quickCheckOk: false);
    await expectRefused(RestoreAttempt.damaged);
    await FakeSqlCipherEngine.create(backup, hereKey,
        userVersion: kMaxSupportedSchemaVersion + 1);
    await expectRefused(RestoreAttempt.newerVersion);
  });

  test('نسخةٌ أُعيد تشفيرُها ناقصةً لا تُجدول', () async {
    await writeKeyInfo();
    for (final tamper in ['dropRows', 'wrongUserVersion', 'corruptQuickCheck']) {
      here.engine.tamper = tamper;
      await expectRefused(RestoreAttempt.failed, code);
    }
  });

  test('محمولةٌ بكلمة مرور', () async {
    const password = 'عبارة مرور طويلة';
    await FakeSqlCipherEngine.create(
        backup, const DbKey(DbKeyKind.passphrase, password),
        tables: tables);
    await writeKeyInfo(kind: DbKeyKind.passphrase, envelope: false);
    await expectRefused(RestoreAttempt.needsPassword);
    await expectRefused(RestoreAttempt.wrongSecret, 'كلمة أخرى طويلة');
    expect(await attempt(password), RestoreAttempt.scheduled);
    expect(await here.engine.canOpen(pending(), hereKey), isTrue);
  });
}
