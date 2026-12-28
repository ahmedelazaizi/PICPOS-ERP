// G3 — التفريغ (DataWipeService) كان يحذف كل القيود ويترك accounts.balance قديماً: الحساب الذي لا يمسّه قيد
// لاحق يبقى برصيد خاطئ إلى الأبد. الآن يعيد الحسابات التي كان لها سطور داخل معاملة التفريغ نفسها
// (recomputeAccountBalances) ثم يشغّل حارس التسوية. الأرقام ثلاث خانات.
// الحزام (PathProvider وهمي + ملف قاعدة مزروع): test/helpers/wipe_test_harness.dart.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/pending_restore.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/admin/data_wipe_service.dart';
import 'package:picpos_erp/services/network_service.dart';

import '../helpers/ledger_balance_oracles.dart';
import '../helpers/wipe_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late DataWipeService svc;
  late Directory docsDir;
  late List<int> acc;
  final date = DateTime(2026, 8, 27);

  Future<int> storedMilli(int id) async =>
      milli((await (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle()).balance);

  setUp(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    DiagnosticLogger.enableTestMode();
    docsDir = Directory.systemTemp.createTempSync('picpos_wipe_gap_');
    PathProviderPlatform.instance = FakePathProvider(docsDir.path);
    await plantDatabaseFile(docsDir);
    PendingRestore.openerOverride = (f) async => f.existsSync();
    db = AppDatabase.forTesting();
    await db.customStatement('PRAGMA foreign_keys = ON');
    final n = DateTime.now();
    try {
      await db.into(db.fiscalYears).insert(FiscalYearsCompanion.insert(
          name: '${n.year}', startDate: DateTime(n.year, 1, 1), endDate: DateTime(n.year, 12, 31), isClosed: const Value(false)));
    } catch (_) {}
    acc = [for (final a in (await db.select(db.accounts).get()).where((a) => a.accountNature == 'detail').take(4)) a.id];
    svc = DataWipeService(db);
  });

  tearDown(() async {
    await db.close();
    PendingRestore.openerOverride = null;
    SyncInterceptor.instance = null;
    for (var i = 0; docsDir.existsSync(); i++) {
      try {
        docsDir.deleteSync(recursive: true);
      } on FileSystemException {
        if (i >= 50) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  Future<void> postManual(List<(int, double, double)> ls) => db.createJournalEntry(
        description: 'w',
        date: date,
        lines: [for (final (a, dr, cr) in ls) JournalLine(accountId: a, debit: dr, credit: cr)],
        referenceType: 'manual',
      );

  test('زيرو داتا: كل الحسابات ذات السطور تعود إلى 0.000 (كانت تبقى 1500.250 و-1500.250)', () async {
    await postManual([(acc[0], 1500.25, 0), (acc[1], 0, 1500.25)]);
    await postManual([(acc[2], 0.001, 0), (acc[3], 0, 0.001)]);
    expect(await storedMilli(acc[0]), 1500250);
    expect(await storedMilli(acc[1]), -1500250);
    final res = await svc.runMaintenance(MaintenanceOperation.zeroData);
    expect(res.ok, isTrue, reason: res.error);
    expect((await db.select(db.journalEntryLines).get()), isEmpty);
    for (final a in acc) {
      expect(await storedMilli(a), 0, reason: 'account $a بعد التفريغ');
    }
    await compareAllAccounts(db, ctx: 'zero data');
    expect(await db.verifyAccountBalancesIntegrity(), isEmpty);
  });

  test('زيرو داتا: رصيد حساب بلا سطور يُصفَّر أيضاً (قرار المالك: كل الأرصدة صفر)', () async {
    await postManual([(acc[0], 9999999.999, 0), (acc[1], 0, 9999999.999)]);
    await db.customStatement('UPDATE accounts SET balance = 321.123 WHERE id = ?', [acc[3]]); // افتتاحي بلا سطور
    final res = await svc.runMaintenance(MaintenanceOperation.zeroData);
    expect(res.ok, isTrue, reason: res.error);
    expect(await storedMilli(acc[0]), 0);
    expect(await storedMilli(acc[1]), 0);
    expect(await storedMilli(acc[3]), 0);
  });

  test('حذف المشتريات: قيد يدوي وأرصدته باقية، والحارس (trigger data-wipe) لا يجد فرقاً', () async {
    await postManual([(acc[0], 10.5, 0), (acc[1], 0, 10.5)]);
    final res = await svc.runMaintenance(MaintenanceOperation.deletePurchases);
    expect(res.ok, isTrue, reason: res.error);
    expect(await storedMilli(acc[0]), 10500);
    expect(DiagnosticLogger.testLog.where((l) => l.contains('ACCOUNT-BALANCE-DRIFT')), isEmpty);
  });
}
