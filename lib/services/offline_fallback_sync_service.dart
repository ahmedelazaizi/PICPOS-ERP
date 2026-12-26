import 'dart:async';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import '../core/i18n/tr.dart';
import '../data/database/database.dart';
import '../data/database/pg_config.dart';
import 'admin_commands/admin_setting_keys.dart'
    show kAdminRemoteCommandsSettingKey, kMobileAdminUserSettingPrefix;
import 'sync/strategies/setting_sync_strategy.dart'
    show isDeviceLocalSettingKey;
import '../data/database/connection.dart'
    show openPostgresConnection, testPostgresConnection;

/// Progress state for the offline→PostgreSQL sync process.
class SyncProgress {
  final String currentTable;
  final int tablesCompleted;
  final int tablesTotal;
  final int rowsSynced;
  final String? error;
  final bool isDone;

  const SyncProgress({
    this.currentTable = '',
    this.tablesCompleted = 0,
    this.tablesTotal = 0,
    this.rowsSynced = 0,
    this.error,
    this.isDone = false,
  });

  double get progress =>
      tablesTotal > 0 ? tablesCompleted / tablesTotal : 0.0;

  String get statusText {
    if (isDone) return error != null ? 'فشلت المزامنة' : 'تمت المزامنة بنجاح';
    if (currentTable.isEmpty) return 'جاري الاتصال...';
    return 'مزامنة $currentTable ($tablesCompleted/$tablesTotal)';
  }
}

/// BLK-1 (م-2): the local file and PostgreSQL gave the same [id] to different
/// rows of [table]. Uploading would write one invoice over another, so nothing
/// is uploaded.
class OfflineIdClash implements Exception {
  const OfflineIdClash(this.table, this.id);
  final String table;
  final Object? id;

  @override
  String toString() => tr(
      'لم يُرفع شيء: الرقم {p1} في «{p0}» مستعمل في القاعدة الأصلية لسجل آخر، والرفع كان سيكتب فوقه. اتصل بالدعم لنقل ما سُجّل أثناء الانقطاع.',
      {'p0': table, 'p1': id});
}

/// Service that copies data created during offline fallback (SQLite)
/// back to the PostgreSQL server when the connection is restored.
///
/// Uses raw SQL to read rows from the local SQLite database where
/// `created_at >= offlineFallbackStart`, then upserts them into
/// a temporary PostgreSQL-backed AppDatabase.
class OfflineFallbackSyncService {
  OfflineFallbackSyncService._();
  static final OfflineFallbackSyncService instance =
      OfflineFallbackSyncService._();

  /// Progress notifier for UI
  final ValueNotifier<SyncProgress> progress =
      ValueNotifier(const SyncProgress());

  bool _isSyncing = false;
  bool get isSyncing => _isSyncing;

  Timer? _autoSyncTimer;

  /// Tables to sync, ordered by dependency (parents before children).
  /// Names MUST match the actual Drift-generated SQLite table names.
  static const _syncTables = [
    // ── Master / Reference data ──
    'settings',
    'regions',
    'branches',
    'warehouses',
    'units',
    'categories',
    'parties',
    'products',
    'product_barcodes',
    'product_units',
    'product_batches',
    'inventory_balances',
    'warehouse_prices',
    'safes',
    // ── Accounting structure ──
    'cost_centers',
    'fiscal_years',
    'accounting_periods',
    'accounts',
    'account_mappings',
    // ── Document sequences (counter continuity) ──
    'document_sequences',
    // ── Shifts ──
    'shifts',
    // ── Sales (invoices + items) ──
    'sales_invoices',
    'sales_invoice_items',
    // ── Purchases (invoices + items) ──
    'purchase_invoices',
    'purchase_invoice_items',
    // ── Treasury / Safe transactions ──
    'safe_transactions',
    // ── Inventory movements ──
    'stock_movements',
    'inventory_bonds',
    'inventory_bond_items',
    // ── Stock audits ──
    'stock_audits',
    'stock_audit_items',
    // ── Accounting entries ──
    'journal_entries',
    'journal_entry_lines',
    // ── Commercial Papers ──
    'commercial_papers',
    'paper_status_history',
    // ── HR ──
    'employees',
    'employee_transactions',
    'salary_payments',
    'employee_attendance',
    // ── Kitchen / Restaurant ──
    'work_orders',
    'work_order_items',
    'restaurant_tables',
    'table_orders',
    'table_order_items',
    // ── Held orders ──
    'held_orders',
    'held_order_items',
    // ── Offers ──
    'offers',
    'offer_items',
    // ── Quotations ──
    'quotations',
    'quotation_items',
    // ── Audit trail ──
    'activity_logs',
    // ── Region access control ──
    'user_region_access',
  ];

  /// Start a periodic auto-sync timer that attempts to push offline data
  /// to PostgreSQL every 60 seconds when in offline fallback mode.
  void startAutoSync(AppDatabase localDb) {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer.periodic(const Duration(seconds: 60), (_) async {
      if (!PostgresConfig.isOfflineFallback || _isSyncing) return;

      // Quick connectivity check before attempting full sync
      try {
        final pgConfig = await PostgresConfig.load();
        final error = await testPostgresConnection(pgConfig);
        if (error == null) {
          debugPrint('[OfflineSync] Auto-sync: server reachable, starting sync...');
          final success = await syncToPostgres(localDb);
          if (success) {
            debugPrint('[OfflineSync] Auto-sync completed successfully!');
          }
        }
      } catch (e) {
        debugPrint('[OfflineSync] Auto-sync check failed: $e');
      }
    });
    debugPrint('[OfflineSync] Auto-sync timer started (60s interval)');
  }

  /// Stop the auto-sync timer
  void stopAutoSync() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = null;
  }

  /// Run the full sync from local SQLite to PostgreSQL.
  ///
  /// Returns true if all data was synced successfully.
  /// The [localDb] should be the current active SQLite database.
  Future<bool> syncToPostgres(AppDatabase localDb) async {
    if (_isSyncing) return false;
    _isSyncing = true;

    final offlineStart = PostgresConfig.offlineFallbackStart;
    if (offlineStart == null) {
      debugPrint('[OfflineSync] No offline start timestamp — nothing to sync');
      _isSyncing = false;
      return true;
    }

    AppDatabase? pgDb;
    int totalRowsSynced = 0;

    try {
      // 1. Test connectivity
      progress.value = const SyncProgress(currentTable: 'اختبار الاتصال...');
      final pgConfig = await PostgresConfig.load();
      final error = await testPostgresConnection(pgConfig);
      if (error != null) {
        progress.value = SyncProgress(
          error: 'السيرفر غير متاح: $error',
          isDone: true,
        );
        _isSyncing = false;
        return false;
      }

      // 2. Open temporary PostgreSQL database
      pgDb = AppDatabase.withExecutor(
        openPostgresConnection(pgConfig),
        isPostgres: true,
      );

      // 3. Sync each table
      const tables = _syncTables;
      final totalTables = tables.length;

      // Every table is checked before the first row is written.
      for (final tableName in tables) {
        await _syncTable(localDb, pgDb, tableName, offlineStart,
            checkOnly: true);
      }
      final failed = <String>[];

      for (int i = 0; i < tables.length; i++) {
        final tableName = tables[i];
        progress.value = SyncProgress(
          currentTable: tableName,
          tablesCompleted: i,
          tablesTotal: totalTables,
          rowsSynced: totalRowsSynced,
        );

        try {
          final count = await _syncTable(localDb, pgDb, tableName, offlineStart);
          totalRowsSynced += count;
          if (count > 0) {
            debugPrint('[OfflineSync] ✅ $tableName: $count rows synced');
          }
        } catch (e) {
          // The other tables still go; the upload is not reported as done.
          failed.add(tableName);
          debugPrint('[OfflineSync] ⚠️ $tableName failed: $e');
        }
      }
      if (failed.isNotEmpty) {
        throw StateError('${tr('جداول لم تُرفع كاملة')}: ${failed.join(', ')}');
      }

      // 4. Mark sync complete
      await PostgresConfig.setOfflineFallback(false);
      stopAutoSync();
      progress.value = SyncProgress(
        tablesCompleted: totalTables,
        tablesTotal: totalTables,
        rowsSynced: totalRowsSynced,
        isDone: true,
      );
      debugPrint('[OfflineSync] ✅ Sync complete: $totalRowsSynced total rows');
      _isSyncing = false;
      return true;
    } catch (e) {
      debugPrint('[OfflineSync] ❌ Sync failed: $e');
      progress.value = SyncProgress(
        error: e.toString(),
        isDone: true,
        rowsSynced: totalRowsSynced,
      );
      _isSyncing = false;
      return false;
    } finally {
      // Close the temporary PostgreSQL connection
      try {
        await pgDb?.close();
      } catch (_) {}
    }
  }

  /// Whether a `settings` row may be uploaded after an outage.
  ///
  /// Device-local keys never travel. The admin-security keys (review I3/N2)
  /// travel only with their *restricting* value: an owner who switched remote
  /// commands off, or disabled a phone user, during the outage must not see
  /// that undone by the upload (the absent row means "enabled"), while an
  /// *activating* value written on the fallback copy never reaches PostgreSQL.
  @visibleForTesting
  static bool shouldUploadSetting(String key, Object? value) {
    if (isDeviceLocalSettingKey(key)) return false;
    if (key == kAdminRemoteCommandsSettingKey) return value == 'false';
    if (key.startsWith(kMobileAdminUserSettingPrefix)) return value == '';
    return true;
  }

  @visibleForTesting
  Future<int> syncTableForTest(
    AppDatabase localDb,
    AppDatabase pgDb,
    String tableName,
    DateTime offlineStart,
  ) => _syncTable(localDb, pgDb, tableName, offlineStart);

  /// Sync a single table: SELECT from SQLite WHERE created_at >= offlineStart,
  /// then UPSERT into PostgreSQL using batch operations inside a single transaction.
  Future<int> _syncTable(
    AppDatabase localDb,
    AppDatabase pgDb,
    String tableName,
    DateTime offlineStart, {
    bool checkOnly = false,
  }) async {
    // 1. Quick existence check — skip if table doesn't exist in SQLite
    final tableCheck = await localDb.customSelect(
      "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
      variables: [Variable.withString(tableName)],
    ).get();
    if (tableCheck.isEmpty) return 0;

    // 2. Get column metadata
    final pragma = await localDb.customSelect(
      'PRAGMA table_info($tableName)',
    ).get();
    if (pragma.isEmpty) return 0;

    final columns = pragma.map((r) => r.read<String>('name')).toList();
    final hasCreatedAt = columns.contains('created_at');
    final columnList = columns.join(', ');

    // 3. COUNT-first check — skip tables with 0 new rows (instant)
    final epochSeconds = offlineStart.millisecondsSinceEpoch ~/ 1000;
    final hasUpdatedAt = columns.contains('updated_at');

    if (hasCreatedAt) {
      String countSql = 'SELECT COUNT(*) as cnt FROM $tableName WHERE created_at >= ?';
      if (hasUpdatedAt) {
        countSql += ' OR updated_at >= ?';
      }
      final countVars = hasUpdatedAt
          ? [Variable.withInt(epochSeconds), Variable.withInt(epochSeconds)]
          : [Variable.withInt(epochSeconds)];

      final countResult = await localDb.customSelect(
        countSql,
        variables: countVars,
      ).getSingle();

      if ((countResult.read<int>('cnt')) == 0) return 0;
    }

    // 4. Fetch the rows to sync
    List<QueryRow> rows;
    if (hasCreatedAt) {
      String fetchSql = 'SELECT $columnList FROM $tableName WHERE created_at >= ?';
      if (hasUpdatedAt) {
        fetchSql += ' OR updated_at >= ?';
      }
      final fetchVars = hasUpdatedAt
          ? [Variable.withInt(epochSeconds), Variable.withInt(epochSeconds)]
          : [Variable.withInt(epochSeconds)];

      rows = await localDb.customSelect(
        fetchSql,
        variables: fetchVars,
      ).get();
    } else {
      // For tables without created_at (settings, document_sequences)
      rows = await localDb.customSelect(
        'SELECT $columnList FROM $tableName',
      ).get();
    }

    // ── ما لا يُرفَع من `settings` ────────────────────────────────────────
    //
    // 🔴 جدولُ `settings` بلا `created_at`، فالفرعُ أعلاه يقرؤه **كاملاً بلا
    // أيِّ شرط** ثمّ يرفعه بـ`ON CONFLICT (key) DO UPDATE` — أي أنّ كلَّ
    // مفتاحٍ على هذا الجهاز يدهس نظيرَه على الخادم. وفي الجدول نوعان لا
    // يجوز رفعُهما أبداً:
    //
    //   • `_watermark__<table>` — علاماتُ السحب. رفعُها يُقدِّم مؤشِّرَ
    //     الخادم فوق صفوفٍ لم تُسحَب ⇒ **فجوةُ سحبٍ دائمةٌ صامتة**.
    //   • `network_mode` / `deployment_mode` — هذا الجهازُ عميل، فرفعُ
    //     `'client'` يجعل الخادمَ يقلع عميلاً في المرّة التالية ⇒ تعمى كلُّ
    //     الأجهزة دفعةً واحدة.
    //
    // والمرجعُ واحدٌ للطرفَين: [isDeviceLocalSettingKey] — نفسُ الدالّة التي
    // تمنع الكتابةَ الهابطة، فلا ينفصل الحارسان.
    if (tableName == 'settings') {
      final before = rows.length;
      rows = rows.where((r) {
        final key = r.data['key'];
        return key is! String || shouldUploadSetting(key, r.data['value']);
      }).toList();
      final skipped = before - rows.length;
      if (skipped > 0) {
        debugPrint('[OfflineFallbackSync] settings: تُخُطِّي $skipped '
            'مفتاحاً يخصُّ الجهاز (علاماتٌ مائيّةٌ/وضعُ شبكة)');
      }
    }

    if (rows.isEmpty) return 0;

    // 5. Build UPSERT template once (reused for all rows)
    final hasId = columns.contains('id');
    final isDocSequence = tableName == 'document_sequences';
    final isSettings = tableName == 'settings';

    if (hasId) await _refuseIdClash(pgDb, tableName, columns, rows);
    if (checkOnly) return 0;

    // Determine conflict clause
    String conflictClause;
    if (isDocSequence) {
      conflictClause = 'ON CONFLICT (prefix) DO UPDATE SET next_value = '
          'GREATEST($tableName.next_value, EXCLUDED.next_value)';
    } else if (isSettings) {
      // Settings uses key as PK
      final updateCols = columns.where((c) => c != 'key').map((c) => '$c = EXCLUDED.$c').join(', ');
      conflictClause = 'ON CONFLICT (key) DO UPDATE SET $updateCols';
    } else if (hasId) {
      final updateCols = columns.where((c) => c != 'id').map((c) => '$c = EXCLUDED.$c').join(', ');
      conflictClause = 'ON CONFLICT (id) DO UPDATE SET $updateCols';
    } else {
      conflictClause = 'ON CONFLICT DO NOTHING';
    }

    // 6. Execute all upserts inside a single PostgreSQL transaction
    int synced = 0;
    Object? rowError;
    await pgDb.transaction(() async {
      for (final row in rows) {
        final values = <String>[];
        final variables = <Variable>[];

        for (final col in columns) {
          final val = row.data[col];
          if (val == null) {
            values.add('NULL');
          } else if (val is int) {
            values.add('?');
            variables.add(Variable.withInt(val));
          } else if (val is double) {
            values.add('?');
            variables.add(Variable.withReal(val));
          } else if (val is String) {
            values.add('?');
            variables.add(Variable.withString(val));
          } else {
            values.add('?');
            variables.add(Variable.withString(val.toString()));
          }
        }

        final placeholders = values.join(', ');
        final sql = 'INSERT INTO $tableName ($columnList) '
            'VALUES ($placeholders) $conflictClause';

        try {
          // `customStatement` takes plain values; drift's `Variable` wrappers
          // are rejected by both drift_postgres and the SQLite executor.
          final args = [for (final v in variables) v.value];
          await pgDb.transaction(() => pgDb.customStatement(sql, args));
          synced++;
        } catch (e) {
          rowError ??= e;
          debugPrint('[OfflineSync] Row error in $tableName: $e');
        }
      }
    });
    if (rowError != null) throw StateError('$tableName: $rowError');

    return synced;
  }

  /// Throws [OfflineIdClash] when a row of [rows] would land on another row: the
  /// ids of the local file start from 1 again. Only the global id proves that
  /// two rows are the same; without one, a taken id counts as another row.
  Future<void> _refuseIdClash(AppDatabase pgDb, String table,
      List<String> columns, List<QueryRow> rows) async {
    final hasGid = columns.contains('global_id');
    for (final row in rows) {
      final id = row.data['id'];
      if (id is! int) continue;
      final there = await pgDb.customSelect(
        'SELECT ${hasGid ? 'global_id' : 'id'} AS k FROM $table WHERE id = ?',
        variables: [Variable.withInt(id)],
      ).getSingleOrNull();
      if (there == null) continue;
      final gid = hasGid ? row.data['global_id'] : null;
      if (gid == null || '${there.data['k']}' != '$gid') {
        throw OfflineIdClash(table, id);
      }
    }
  }
}

