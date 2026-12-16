part of '../database.dart';

// لا تحذف الصيانة سجلات العملاء: قرار 16-12-2026 يوجب الاحتفاظ ≥ 10 سنوات،
// وفقدان التفاصيل المالية وأثر التدقيق لا يمكن التراجع عنه.
// ═══════════════════════════════════════════════════════════════════════════
// DATA MAINTENANCE DAO — صيانة البيانات والأرشفة
// ═══════════════════════════════════════════════════════════════════════════

extension DataMaintenanceDao on AppDatabase {

  /// Get activity log statistics for maintenance dashboard
  Future<Map<String, dynamic>> getActivityLogStats() async {
    final total = await customSelect(
      'SELECT COUNT(*) as cnt FROM activity_logs',
    ).getSingle();
    final oldest = await customSelect(
      'SELECT MIN(created_at) as oldest FROM activity_logs',
    ).getSingle();
    final sizeResult = await customSelect(
      "SELECT SUM(LENGTH(description) + LENGTH(COALESCE(old_value,'')) + LENGTH(COALESCE(new_value,''))) as bytes FROM activity_logs",
    ).getSingle();

    return {
      'totalRecords': (total.data['cnt'] as int?) ?? 0,
      'oldestRecord': oldest.data['oldest'],
      'estimatedBytes': (sizeResult.data['bytes'] as int?) ?? 0,
    };
  }

  /// Get data retention summary (sizes and counts per table)
  Future<Map<String, int>> getDataRetentionSummary() async {
    final tables = [
      'activity_logs',
      'safe_transactions',
      'stock_movements',
      'journal_entry_lines',
      'sales_invoices',
      'purchase_invoices',
    ];
    final summary = <String, int>{};
    for (final table in tables) {
      try {
        final result = await customSelect(
          'SELECT COUNT(*) as cnt FROM $table',
        ).getSingle();
        summary[table] = (result.data['cnt'] as int?) ?? 0;
      } catch (_) {
        summary[table] = 0;
      }
    }
    return summary;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // DATABASE COMPACTION — ضغط قاعدة البيانات
  // ─────────────────────────────────────────────────────────────────────────

  /// Run VACUUM to reclaim unused disk space
  /// WARNING: This locks the database during execution
  Future<void> compactDatabase() async {
    debugPrint('[MAINTENANCE] Starting database VACUUM...');
    await customStatement('VACUUM');
    debugPrint('[MAINTENANCE] Database VACUUM complete');
  }

  /// Run ANALYZE to update SQLite query planner statistics
  Future<void> optimizeQueryPlanner() async {
    debugPrint('[MAINTENANCE] Running ANALYZE...');
    await customStatement('ANALYZE');
    debugPrint('[MAINTENANCE] ANALYZE complete');
  }

  /// Run integrity check
  Future<bool> checkDatabaseIntegrity() async {
    final result = await customSelect('PRAGMA integrity_check').getSingle();
    final status = result.data['integrity_check'] as String?;
    final isOk = status == 'ok';
    debugPrint('[MAINTENANCE] Integrity check: $status');
    return isOk;
  }

  /// Get database file size in bytes
  Future<int> getDatabaseSizeBytes() async {
    final result = await customSelect(
      'SELECT page_count * page_size as size FROM pragma_page_count(), pragma_page_size()',
    ).getSingle();
    return (result.data['size'] as int?) ?? 0;
  }

  /// Full maintenance run without deleting records.
  Future<Map<String, dynamic>> runFullMaintenance() async {
    final results = <String, dynamic>{};

    await optimizeQueryPlanner();
    await compactDatabase();
    results['integrityOk'] = await checkDatabaseIntegrity();
    results['dbSizeBytes'] = await getDatabaseSizeBytes();

    debugPrint('[MAINTENANCE] Full maintenance complete: $results');
    return results;
  }
}
