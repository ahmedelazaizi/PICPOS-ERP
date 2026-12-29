// MTOOL: the operations of the maintenance tool (`lib/maintenance_main.dart`).
//
// Every operation follows the same steps:
//   1. The refusals: a client device, a store that declared production, a
//      closed year or month (the last two only for operations that erase
//      documents).
//   2. A backup, taken before anything is touched. No backup, no operation.
//   3. One transaction: the operation, the recomputed balances and the
//      maintenance log are saved together or not at all.
//
// A preview runs the very same code and rolls it back, so the numbers shown
// before the confirmation are the numbers of the run itself.
//
// What each operation touches is in `lib/services/maintenance/`.
import 'package:flutter/foundation.dart';

import '../../core/i18n/tr.dart';
import '../../data/database/backup_diagnostics.dart';
import '../../data/database/backup_retention.dart' show BackupKind;
import '../../data/database/connection.dart'
    show createDatabaseBackup, snapshotViaReaderConnection;
import '../../data/database/database.dart';
import '../../data/database/pg_config.dart';
import '../../data/database/sync_interceptor.dart';
import '../../data/database/wal_checkpoint.dart';
import '../balance_reconciliation_service.dart'
    show runBalanceReconciliationGuard;
import '../maintenance/catalog_and_stock.dart';
import '../maintenance/invoice_purge.dart';
import '../maintenance/maintenance_log.dart';
import '../maintenance/maintenance_tx.dart';
import '../maintenance/postgres_dump.dart';
import '../maintenance/production_start.dart';
import '../maintenance/zero_data.dart';

enum MaintenanceOperation {
  deleteSales(erasesDocuments: true),
  deletePurchases(erasesDocuments: true),
  deleteUnusedCatalog(erasesDocuments: false),
  zeroData(erasesDocuments: true),
  zeroStock(erasesDocuments: false);

  const MaintenanceOperation({required this.erasesDocuments});

  /// Refused once production started or a period was closed.
  final bool erasesDocuments;
}

/// The outcome of a preview or a run.
@immutable
class WipeResult {
  const WipeResult.success(this.deleted, {this.backupPath, this.warnings = const []})
      : error = null;
  const WipeResult.failure(String this.error)
      : deleted = const {},
        warnings = const [],
        backupPath = null;

  /// Rows per table.
  final Map<String, int> deleted;

  /// What the operator should know before confirming.
  final List<String> warnings;
  final String? backupPath;

  /// Why nothing was done, in Arabic; null on success.
  final String? error;

  bool get ok => error == null;
}

/// Takes the backup and returns its path; throws [BackupUnavailable].
typedef MaintenanceBackup = Future<String> Function(AppDatabase db);

class _PreviewDone implements Exception {
  const _PreviewDone();
}

class DataWipeService {
  DataWipeService(
    this.db, {
    this.userId,
    this.userName = '',
    this.backup = backupBeforeMaintenance,
    @visibleForTesting this.debugBeforeCommit,
  });

  final AppDatabase db;
  final int? userId;
  final String userName;
  final MaintenanceBackup backup;

  /// Runs last inside the transaction (tests make it fail).
  final Future<void> Function()? debugBeforeCommit;

  Future<List<MaintenanceLogEntry>> log() => readMaintenanceLog(db);

  // ── Refusals ────────────────────────────────────────────────────────────

  /// Why [op] may not run here, or null.
  Future<String?> refusalFor(MaintenanceOperation op) async {
    final mode = (await db.getSettingValue('network_mode'))?.trim();
    if (SyncInterceptor.isClientMode || mode == 'client' || mode == 'mirror') {
      return tr(
          'هذا جهاز فرعي (عميل). بياناته نسخة من الجهاز الرئيسي؛ شغّل الأداة على الجهاز الرئيسي.');
    }
    if (!op.erasesDocuments) return null;
    if (await productionStartedAt(db) != null) {
      return tr(
          'أُعلن بدء التشغيل الفعلي في هذه القاعدة، فلا تُحذف فواتيرها ولا حركاتها. البديل: إقفال السنة المالية وأرشفتها وبدء تسلسل جديد.');
    }
    if (await _hasClosedPeriod()) {
      return tr(
          'توجد سنة مالية أو فترة محاسبية مقفلة، فلا تُحذف الفواتير ولا الحركات. البديل: إقفال السنة المالية وأرشفتها وبدء تسلسل جديد.');
    }
    return null;
  }

  Future<bool> _hasClosedPeriod() async {
    final row = await db.customSelect(
      'SELECT (SELECT COUNT(*) FROM fiscal_years WHERE is_closed) '
      '+ (SELECT COUNT(*) FROM accounting_periods WHERE is_closed) AS n',
      readsFrom: {db.fiscalYears, db.accountingPeriods},
    ).getSingle();
    return (row.data['n'] as num) > 0;
  }

  // ── Preview and run ─────────────────────────────────────────────────────

  Future<WipeResult> previewMaintenance(MaintenanceOperation op) async {
    final refusal = await refusalFor(op);
    if (refusal != null) return WipeResult.failure(refusal);
    late WipeResult result;
    try {
      await db.transaction(() async {
        final before = await _factsBefore(op);
        final counts = await _perform(op);
        result = WipeResult.success(counts, warnings: [
          ...before,
          if (op == MaintenanceOperation.deletePurchases)
            ...await _negativeStockWarning(),
        ]);
        throw const _PreviewDone();
      });
    } on _PreviewDone {
      return result;
    } catch (e, st) {
      debugPrint('[MAINTENANCE] preview ${op.name} failed: $e\n$st');
      return WipeResult.failure(tr('تعذّرت المعاينة ولم يتغير شيء: {e}', {'e': e}));
    } finally {
      _forgetCaches();
    }
  }

  Future<WipeResult> runMaintenance(MaintenanceOperation op) async {
    final label = op.name;
    final refusal = await refusalFor(op);
    if (refusal != null) return WipeResult.failure(refusal);

    final before = await _documentMarks(op);
    final String backupPath;
    try {
      backupPath = await backup(db);
    } on BackupUnavailable catch (e) {
      return WipeResult.failure(e.message);
    } catch (e) {
      return WipeResult.failure(
          tr('فشل إنشاء النسخة الاحتياطية فأُلغيت العملية: {e}', {'e': e}));
    }

    try {
      final counts = await db.transaction(() async {
        // The answer may have changed while the backup was being written.
        final refusedNow = await refusalFor(op);
        if (refusedNow != null) throw StateError(refusedNow);
        await _lockDocuments();
        // ر2: the backup is the only way back, so nothing may be newer than it.
        if (await _documentMarks(op) != before) {
          throw StateError(tr(
              'سُجِّلت حركات أثناء أخذ النسخة الاحتياطية، فأُلغيت العملية ولم يُحذف شيء. أوقف البيع على كل الأجهزة ثم أعد المحاولة.'));
        }
        final counts = await _perform(op);
        await appendMaintenanceLog(
          db,
          MaintenanceLogEntry(
            at: DateTime.now(),
            by: userName,
            operation: op.name,
            counts: counts,
            backup: backupPath,
          ),
        );
        await debugBeforeCommit?.call();
        return counts;
      });
      _forgetCaches();
      await runBalanceReconciliationGuard(db, trigger: 'data-wipe:$label');
      debugPrint('[MAINTENANCE] $label done: $counts');
      return WipeResult.success(counts, backupPath: backupPath);
    } catch (e, st) {
      _forgetCaches();
      debugPrint('[MAINTENANCE] $label failed: $e\n$st');
      return WipeResult.failure(tr(
          'فشل التنفيذ ولم يتغير شيء في البيانات: {e}',
          {'e': e is StateError ? e.message : e}));
    }
  }

  Future<void> _lockDocuments() async {
    if (db.isPostgres) {
      // Other devices may still be connected: they can read, but nothing is
      // posted between measuring the effect of the rows and deleting them.
      await db.customStatement('LOCK TABLE sales_invoices, purchase_invoices, '
          'journal_entries, stock_movements, safe_transactions, '
          'inventory_balances, products, parties, safes '
          'IN SHARE ROW EXCLUSIVE MODE');
    }
  }

  /// What a sale, purchase, voucher or stock movement adds to: compared before
  /// the backup and again under the lock. Empty when nothing is erased.
  Future<String> _documentMarks(MaintenanceOperation op) async {
    if (!op.erasesDocuments) return '';
    final marks = StringBuffer();
    for (final table in const [
      'sales_invoices',
      'purchase_invoices',
      'journal_entries',
      'stock_movements',
      'safe_transactions',
    ]) {
      final row = await db
          .customSelect(
              'SELECT COUNT(*) AS n, COALESCE(MAX(id), 0) AS m FROM $table')
          .getSingle();
      marks.write('${row.data['n']}/${row.data['m']};');
    }
    return marks.toString();
  }

  Future<Map<String, int>> _perform(MaintenanceOperation op) async {
    await _lockDocuments();
    final tx = await MaintenanceTx.open(db);
    // An account that loses its last line must fall to zero, and afterwards
    // nothing names it: the accounts are listed first.
    final touched = op == MaintenanceOperation.zeroData
        ? await tx.ids('accounts', '1 = 1')
        : await tx.ids('journal_entry_lines', '1 = 1', column: 'account_id');
    switch (op) {
      case MaintenanceOperation.deleteSales:
        await purgeInvoices(tx, InvoiceFamily.sales);
      case MaintenanceOperation.deletePurchases:
        await purgeInvoices(tx, InvoiceFamily.purchases);
      case MaintenanceOperation.deleteUnusedCatalog:
        await deleteUnusedCatalog(tx);
      case MaintenanceOperation.zeroData:
        await zeroTransactionalData(tx);
      case MaintenanceOperation.zeroStock:
        await zeroStockByCount(tx, userId: userId);
    }
    if (op.erasesDocuments) {
      final all = touched.toList();
      for (var i = 0; i < all.length; i += 900) {
        await db.recomputeAccountBalances(all.skip(i).take(900).toSet());
      }
    }
    return tx.counts;
  }

  void _forgetCaches() {
    resetProductCaches();
    db.invalidateCategoryCache();
    db.invalidateCashLinkCache();
    db.markTablesUpdated(db.allTables);
  }

  // ── What the numbers alone do not say ───────────────────────────────────

  Future<List<String>> _factsBefore(MaintenanceOperation op) async {
    if (!op.erasesDocuments) return const [];
    final tx = await MaintenanceTx.open(db);
    final openShifts = await tx.count('shifts', "status = 'open'");
    final shiftTransfers =
        await tx.count('safe_transactions', "reference_type = 'shift_closing'");
    final sent = await tx.count('e_invoice_submissions');
    final vouchers = await tx.count('payment_allocations',
        op == MaintenanceOperation.deleteSales
            ? "invoice_type = 'sales'"
            : "invoice_type = 'purchase'");
    final unlinkedParties = await tx.count('parties',
        'account_id IS NULL AND balance <> 0');
    final others = db.isPostgres
        ? (await tx.select('SELECT COUNT(*) AS n FROM pg_stat_activity '
                'WHERE datname = current_database() '
                'AND pid <> pg_backend_pid()'))
            .single['n']! as num
        : 0;
    final zero = op == MaintenanceOperation.zeroData;
    final sales = op == MaintenanceOperation.deleteSales;
    return [
      if (others > 0)
        tr('يوجد {n} اتصال آخر بقاعدة البيانات: أغلق PicPos على كل الأجهزة قبل التنفيذ.',
            {'n': others}),
      if (openShifts > 0)
        tr('توجد {n} وردية مفتوحة: أغلق التطبيق على كل الأجهزة قبل التنفيذ.',
            {'n': openShifts}),
      if (sent > 0 && (zero || sales))
        tr('{n} فاتورة لها إرسالية في الفوترة الإلكترونية: حذفها هنا لا يلغيها لدى الجهة الضريبية.',
            {'n': sent}),
      if (!zero && vouchers > 0)
        tr('{n} توزيع سند على هذه الفواتير يُلغى، والسندات نفسها تبقى رصيداً على حساب الطرف.',
            {'n': vouchers}),
      if (sales && shiftTransfers > 0)
        tr('ترحيلات إغلاق الورديات ({n}) تبقى لأنها حركات بين الصناديق، فقد يظهر صندوق كاشير برصيد سالب يقابله زيادة في الصندوق المركزي.',
            {'n': shiftTransfers}),
      if (!zero && unlinkedParties > 0)
        tr('{n} طرف بلا حساب فرعي: رصيده لا يتبع القيود فيبقى كما هو؛ راجعه يدوياً.',
            {'n': unlinkedParties}),
    ];
  }

  Future<List<String>> _negativeStockWarning() async {
    final tx = await MaintenanceTx.open(db);
    final n = await tx.count('inventory_balances', 'quantity < 0');
    return [
      if (n > 0)
        tr('{n} رصيد مخزون سيصبح سالباً لأن بضاعته بيعت: احذف فواتير البيع أيضاً أو أدخل رصيداً افتتاحياً.',
            {'n': n}),
    ];
  }
}

/// SQLite: the application's own verified, encrypted backup (a protected kind
/// that rotation keeps). PostgreSQL: `pg_dump` ([dumpPostgres]).
Future<String> backupBeforeMaintenance(AppDatabase db) async {
  if (db.isPostgres) return dumpPostgres(await PostgresConfig.load());
  final path = await createDatabaseBackup(
    checkpoint: () => walCheckpointTruncate(db),
    requireCheckpoint: true,
    snapshot: snapshotViaReaderConnection,
    kind: BackupKind.preWipe,
  );
  if (path != null && path.isNotEmpty) return path;
  throw BackupUnavailable(tr(
      'تعذّر إنشاء نسخة احتياطية كاملة فأُلغيت العملية. {why}',
      {'why': BackupDiagnostics.lastFailure ?? ''}));
}
