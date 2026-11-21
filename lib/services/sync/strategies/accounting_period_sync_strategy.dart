// ignore_for_file: avoid_dynamic_calls
import 'package:drift/drift.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/sync/sync_strategy.dart';
import 'package:flutter/foundation.dart';

class AccountingPeriodSyncStrategy extends SyncStrategy {
  AccountingPeriodSyncStrategy(super.db);

  @override
  String get tableName => 'accounting_periods';

  @override
  String get apiEndpoint => '/api/accounting-periods';

  @override
  Future<void> syncFromJson(Map<String, dynamic> json) async {
    final periods = json['accounting_periods'] as List? ?? [];
    var written = 0;
    for (final p in periods) {
      final map = p as Map<String, dynamic>;
      // DEFECT-100: never insert an orphan period (FK -> fiscal_years). A
      // missing year skips only this period; it must not fail the whole table.
      // The year is bound by GLOBAL id when the server sends one (the local
      // integer id of a merged/pre-existing year differs from the server's);
      // an old server without the field keeps the raw-id behaviour.
      final yearGid = map['fiscalYearGlobalId'] as String?;
      final serverYearId = parseInt(map['fiscalYearId']);
      final year = (yearGid != null && yearGid.isNotEmpty)
          ? await (db.select(db.fiscalYears)
                ..where((y) => y.globalId.equals(yearGid)))
              .getSingleOrNull()
          : await (db.select(db.fiscalYears)
                ..where((y) => y.id.equals(serverYearId)))
              .getSingleOrNull();
      if (year == null) {
        debugPrint('[Sync] SYNC-WARN accounting_periods: period '
            '${map['id']} skipped — fiscal year '
            '${yearGid ?? serverYearId} not present locally');
        continue;
      }
      final month = parseInt(map['month']);
      final periodYear = parseInt(map['year']);
      final periodGid = map['globalId'] as String?;
      // Reuse the local row of the same period (global id, else the table's
      // unique month+year) so a surviving local period is updated in place
      // instead of colliding with the server's id / unique key.
      AccountingPeriodData? existing;
      if (periodGid != null && periodGid.isNotEmpty) {
        existing = await (db.select(db.accountingPeriods)
              ..where((p) => p.globalId.equals(periodGid)))
            .getSingleOrNull();
      }
      existing ??= await (db.select(db.accountingPeriods)
            ..where((p) => p.month.equals(month) & p.year.equals(periodYear)))
          .getSingleOrNull();
      written++;
      await db.into(db.accountingPeriods).insertOnConflictUpdate(
        AccountingPeriodsCompanion(
          id: Value(existing?.id ?? parseInt(map['id'])),
          fiscalYearId: Value(year.id),
          name: Value(map['name'] as String? ?? ''),
          month: Value(parseInt(map['month'])),
          year: Value(parseInt(map['year'])),
          startDate: Value(DateTime.tryParse(map['startDate']?.toString() ?? '') ?? DateTime.now()),
          endDate: Value(DateTime.tryParse(map['endDate']?.toString() ?? '') ?? DateTime.now()),
          isClosed: Value(parseBool(map['isClosed'])),
          closedAt: Value(DateTime.tryParse(map['closedAt']?.toString() ?? '')),
          closedBy: Value(parseIntNullable(map['closedBy'])),
          notes: Value(map['notes'] as String?),
          createdAt: Value(DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? DateTime.now()),
          globalId: Value(map['globalId'] as String?),
        ),
      );
    }
    if (written > 0) {
      db.markTablesUpdated({db.accountingPeriods});
      debugPrint('[Sync] AccountingPeriods: $written synced');
    }
  }

  @override
  Future<int> syncIncremental(DateTime since) async => 0;

  @override
  Future<void> upsert(Insertable record) async {
    if (record is AccountingPeriodsCompanion) {
      await db.into(db.accountingPeriods).insertOnConflictUpdate(record);
    }
  }
}