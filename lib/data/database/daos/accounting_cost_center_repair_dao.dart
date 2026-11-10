// Cost-center remediation / repair writes split out of accounting_dao_writes.dart
// (file-size ratchet). Same AppDatabase extension pattern, no behaviour change.
part of '../database.dart';

extension AccountingDaoCostCenterRepairExt on AppDatabase {
  /// ONE-TIME REMEDIATION: Backfill missing cost center IDs from parent entries to lines.
  /// This fixes visibility issues in financial reports for historical transactions.
  Future<int> remediateHistoricalCostCenters() async {
    debugPrint('[ACCOUNTING_REMEDIATION] Starting cost center backfill...');

    // SQLite/PostgreSQL-agnostic update using a JOIN/Subquery logic
    // We update journal_entry_lines with the cost_center_id of their parent journal_entry
    // only if the line's cost_center_id is currently NULL.

    const sql = '''
      UPDATE journal_entry_lines 
      SET cost_center_id = (
        SELECT cost_center_id FROM journal_entries 
        WHERE journal_entries.id = journal_entry_lines.entry_id
      )
      WHERE cost_center_id IS NULL 
      AND EXISTS (
        SELECT 1 FROM journal_entries 
        WHERE journal_entries.id = journal_entry_lines.entry_id 
        AND journal_entries.cost_center_id IS NOT NULL
      )
    ''';

    try {
      await customStatement(sql);

      // Count how many lines were fixed (for logging)
      final countQuery = await customSelect(
        'SELECT COUNT(*) as cnt FROM journal_entry_lines WHERE cost_center_id IS NOT NULL',
      ).getSingle();
      final totalWithCC = countQuery.read<int>('cnt');

      debugPrint(
        '[ACCOUNTING_REMEDIATION] Backfill complete. Lines with CC: $totalWithCC',
      );
      return totalWithCC;
    } catch (e) {
      debugPrint('[ACCOUNTING_REMEDIATION] Error: $e');
      return 0;
    }
  }

  /// ONE-OFF REPAIR: re-attribute historical AUTO-POSTED journal entries that
  /// landed on the global «عام» (GEN) cost center back to their branch's OWN
  /// centre — falling back to the branch's region centre — matching the fixed
  /// resolution priority in [createJournalEntry] (explicit → branch → region →
  /// GEN). This repairs pre-fix history where every branch sale/purchase was
  /// attributed to «عام».
  ///
  /// [dryRun] true (default) only COUNTS what would move and writes nothing.
  /// Balance-neutral: only the analytical cost-center dimension changes; no
  /// debit/credit amount, trial balance, or P&L total is touched. Manual
  /// journal entries are left untouched (only `is_auto_posted` rows move).
  ///
  /// Mirror of scripts/repair_branch_cost_centers.sql, run through the app so
  /// it works on both the encrypted local (SQLCipher) and Postgres backends.
  Future<BranchCostCenterRepairReport> repairBranchCostCenterAttribution({
    bool dryRun = true,
  }) async {
    final boolTrue = sqlBool(true);

    // Entries currently on a GEN «عام» centre whose branch (or its region) has
    // its own non-GEN centre — i.e. the ones that should move.
    final entryCountSql =
        '''
      SELECT COUNT(*) AS cnt
      FROM journal_entries je
      JOIN branches b     ON b.id = je.branch_id
      LEFT JOIN regions r ON r.id = b.region_id
      WHERE je.is_auto_posted = $boolTrue
        AND je.cost_center_id IN (SELECT id FROM cost_centers WHERE code = 'GEN')
        AND COALESCE(b.cost_center_id, r.cost_center_id) IS NOT NULL
        AND COALESCE(b.cost_center_id, r.cost_center_id)
              NOT IN (SELECT id FROM cost_centers WHERE code = 'GEN')
    ''';

    final lineCountSql =
        '''
      SELECT COUNT(*) AS cnt
      FROM journal_entry_lines jel
      WHERE jel.cost_center_id IN (SELECT id FROM cost_centers WHERE code = 'GEN')
        AND EXISTS (
          SELECT 1
          FROM journal_entries je
          JOIN branches b     ON b.id = je.branch_id
          LEFT JOIN regions r ON r.id = b.region_id
          WHERE je.id = jel.entry_id
            AND je.is_auto_posted = $boolTrue
            AND je.cost_center_id IN (SELECT id FROM cost_centers WHERE code = 'GEN')
            AND COALESCE(b.cost_center_id, r.cost_center_id) IS NOT NULL
            AND COALESCE(b.cost_center_id, r.cost_center_id)
                  NOT IN (SELECT id FROM cost_centers WHERE code = 'GEN')
        )
    ''';

    try {
      final entries = (await customSelect(
        entryCountSql,
      ).getSingle()).read<int>('cnt');
      final lines = (await customSelect(
        lineCountSql,
      ).getSingle()).read<int>('cnt');

      if (dryRun || entries == 0) {
        debugPrint(
          '[CC_REPAIR] dryRun=$dryRun preview: entries=$entries lines=$lines',
        );
        return BranchCostCenterRepairReport(
          affectedEntries: entries,
          affectedLines: lines,
          applied: false,
        );
      }

      // Move LINES first (while headers still point at GEN, so target entries
      // remain identifiable), then the HEADERS. One transaction — all or nothing.
      await transaction(() async {
        await customStatement('''
          UPDATE journal_entry_lines
          SET cost_center_id = (
                SELECT COALESCE(b.cost_center_id, r.cost_center_id)
                FROM journal_entries je
                JOIN branches b     ON b.id = je.branch_id
                LEFT JOIN regions r ON r.id = b.region_id
                WHERE je.id = journal_entry_lines.entry_id
              )
          WHERE journal_entry_lines.cost_center_id IN (SELECT id FROM cost_centers WHERE code = 'GEN')
            AND EXISTS (
              SELECT 1
              FROM journal_entries je
              JOIN branches b     ON b.id = je.branch_id
              LEFT JOIN regions r ON r.id = b.region_id
              WHERE je.id = journal_entry_lines.entry_id
                AND je.is_auto_posted = $boolTrue
                AND je.cost_center_id IN (SELECT id FROM cost_centers WHERE code = 'GEN')
                AND COALESCE(b.cost_center_id, r.cost_center_id) IS NOT NULL
                AND COALESCE(b.cost_center_id, r.cost_center_id)
                      NOT IN (SELECT id FROM cost_centers WHERE code = 'GEN')
            )
        ''');

        await customStatement('''
          UPDATE journal_entries
          SET cost_center_id = (
                SELECT COALESCE(b.cost_center_id, r.cost_center_id)
                FROM branches b
                LEFT JOIN regions r ON r.id = b.region_id
                WHERE b.id = journal_entries.branch_id
              )
          WHERE journal_entries.is_auto_posted = $boolTrue
            AND journal_entries.cost_center_id IN (SELECT id FROM cost_centers WHERE code = 'GEN')
            AND journal_entries.branch_id IS NOT NULL
            AND (SELECT COALESCE(b.cost_center_id, r.cost_center_id)
                 FROM branches b LEFT JOIN regions r ON r.id = b.region_id
                 WHERE b.id = journal_entries.branch_id) IS NOT NULL
            AND (SELECT COALESCE(b.cost_center_id, r.cost_center_id)
                 FROM branches b LEFT JOIN regions r ON r.id = b.region_id
                 WHERE b.id = journal_entries.branch_id)
                  NOT IN (SELECT id FROM cost_centers WHERE code = 'GEN')
        ''');
      });

      debugPrint(
        '[CC_REPAIR] applied: entries=$entries lines=$lines moved to branch centres',
      );
      return BranchCostCenterRepairReport(
        affectedEntries: entries,
        affectedLines: lines,
        applied: true,
      );
    } catch (e) {
      debugPrint('[CC_REPAIR] Error: $e');
      rethrow;
    }
  }
}
