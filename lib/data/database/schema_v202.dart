part of 'database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// SCHEMA v202 — نافذة التوليد الواحدة (15 جدولاً و275 عموداً مصرَّحاً)
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع الملزم: `.agents/qa/schema_202_design_v9.md` §3-أ (ومعه v8 §3 وملحق
// الفروع). العدّ: 250 عموداً في 15 جدولاً جديداً + 25 عموداً مصرَّحاً على 10
// جداول قائمة = 275، منها 273 جديدة فعلاً.
//
// ⚠️ القائمة أدناه **يجب أن تطابق حرفياً** أصناف الجداول العشرة؛ يحرس ذلك
// `test/structural/schema_v202_columns_guard_test.dart`.

/// أعمدة `ALTER TABLE ... ADD COLUMN` على جداول قائمة: **23** عموداً (v9 §3-أ).
/// كل إضافة بفحص وجود (`_dmAddColumns`)، ومنها `journal_entry_lines.branch_id`
/// الذي قد يكون ترحيل v92 أنشأه من الصنف الحالي.
const Map<String, List<String>> kV202AddedColumns = {
  'attachments': [
    'version_no INTEGER NOT NULL DEFAULT 1',
    'supersedes_global_id TEXT',
    'locked_at INTEGER',
    'stage_key TEXT',
    'scan_status TEXT',
    'scanned_at INTEGER',
    'deleted_by INTEGER',
    'delete_reason TEXT',
  ],
  'commercial_papers': [
    'current_location_id INTEGER',
    'current_account_id INTEGER',
    'location_since INTEGER',
  ],
  'users': ['refund_limit REAL'],
  'journal_entries': ['voucher_number TEXT'],
  'stock_movements': [
    'effective_at INTEGER',
    'source_line_global_id TEXT',
    'reverses_movement_global_id TEXT',
  ],
  'manufacturing_orders': ['overhead_percent_applied REAL'],
  'purchase_invoices': ['supplier_ref_override_reason TEXT'],
  'safes': [
    'settlement_account_id INTEGER REFERENCES accounts(id)',
    'click_posting_mode TEXT',
  ],
  'products': ['unit_weight REAL', 'unit_volume REAL'],
  'journal_entry_lines': ['branch_id INTEGER'],
};

/// عمودان **يُصرَّح بهما في Drift ولا يُضافان** في خطوة 202: موجودان خاماً
/// (`database_startup.dart` و`database_pg_sync_infra.dart` لـ`created_by`؛
/// `cheque_drawer_schema.dart` منذ v186 لـ`drawer_name`). إضافتهما بـ`addColumn`
/// تفشل بـ«عمود مكرر» على كل قاعدة قائمة.
const Set<String> kV202DeclaredOnlyColumns = {
  'journal_entries.created_by',
  'commercial_papers.drawer_name',
};

extension SchemaV202 on AppDatabase {
  /// الجداول الخمسة عشر، الآباء قبل الأبناء.
  List<TableInfo> get _v202NewTables => [
    wfDefinitions,
    wfDefinitionVersions,
    wfInstances,
    wfTasks,
    wfEvents,
    wfDelegations,
    wfNotifications,
    wfStageMembers,
    treasuryVouchers,
    treasuryVoucherParts,
    chequeLocations,
    paperMovements,
    salesInvoicePaymentParts,
    accountAccessRules,
    costCenterSplits,
  ];

  /// فهارس `@TableIndex` الستة للجداول الجديدة (لا فهارس خام في النافذة).
  List<Index> get _v202NewIndexes => [
    idxWfiDoc,
    idxWfiStatus,
    idxWftInstance,
    idxWftUser,
    idxWftDelegate,
    idxWfsmUser,
  ];

  // ───────────────────────────────────────────────────────────────────────
  // خطوة 202 (SQLite؛ PG لا يمرّ بـ`onUpgrade` وجداوله وأعمدته من المطابقة)
  // ───────────────────────────────────────────────────────────────────────

  /// `CREATE TABLE IF NOT EXISTS` لكل جدول ثم فهارسه؛ التكرار بلا أثر.
  Future<void> createV202Tables(Migrator m) async {
    for (final t in _v202NewTables) {
      try {
        await m.createTable(t);
      } catch (e) {
        if (!isIdempotentMigrationError(e.toString())) rethrow;
      }
    }
    for (final i in _v202NewIndexes) {
      try {
        await m.createIndex(i);
      } catch (e) {
        if (!isIdempotentMigrationError(e.toString())) rethrow;
      }
    }
  }

  /// الأعمدة الـ23 بفحص وجود (`PRAGMA table_info`). **لا شيء** لـ
  /// [kV202DeclaredOnlyColumns]. على PG لا تُنفَّذ: تمريرة المطابقة تضيفها
  /// بأنواع Drift (`ADD COLUMN IF NOT EXISTS`، والتاريخ `BIGINT` لا `INTEGER`).
  Future<void> addV202Columns() async {
    if (_isPostgres) return;
    for (final e in kV202AddedColumns.entries) {
      await _dmAddColumns(e.key, e.value);
    }
  }

  /// ملء البيانات (v7 §3-2 و§3-6-ب): كله `WHERE col IS NULL` فتساوي أثرُ
  /// التكرار. `settlement_account_id` يبقى NULL.
  Future<void> fillV202Data() async {
    // صناديق كليك القائمة: تاريخها كله مرّ بالصندوق.
    await customStatement(
      "UPDATE safes SET click_posting_mode = 'clearing' "
      "WHERE safe_type = 'click' AND click_posting_mode IS NULL",
    );
    const overheadRow = 'FROM mfg_order_costs c '
        'WHERE c.order_id = manufacturing_orders.id '
        "AND c.global_id LIKE 'mfg-overhead-order-%' AND c.deleted_at IS NULL";
    // الأمر المكتمل: النسبة = 100 × صف التحميل ÷ (الإجمالي − الإضافي)؛
    // بلا صف = 0؛ ومقام صفر = NULL (يُسجَّل للمحاسب).
    await customStatement(
      'UPDATE manufacturing_orders SET overhead_percent_applied = CASE '
      'WHEN NOT EXISTS (SELECT 1 $overheadRow) THEN 0 '
      'WHEN (total_cost - additional_costs) = 0 THEN NULL '
      'ELSE 100.0 * (SELECT SUM(c.amount) $overheadRow) '
      '/ (total_cost - additional_costs) END '
      "WHERE overhead_percent_applied IS NULL AND status = 'completed'",
    );
    // الأمر المفتوح: النسبة الحالية من الوصفة.
    await customStatement(
      'UPDATE manufacturing_orders SET overhead_percent_applied = '
      '(SELECT b.overhead_percent FROM bill_of_materials b '
      'WHERE b.id = manufacturing_orders.bom_id) '
      'WHERE overhead_percent_applied IS NULL '
      "AND status NOT IN ('completed', 'cancelled')",
    );
    final undecided = await customSelect(
      'SELECT COUNT(*) AS c FROM manufacturing_orders '
      "WHERE overhead_percent_applied IS NULL AND status = 'completed'",
    ).getSingle();
    final n = (undecided.data['c'] as num).toInt();
    if (n > 0) {
      await DiagnosticLogger.log(
        'SCHEMA-V202',
        'overhead_percent_applied left NULL on $n completed order(s): '
            'materials cost is zero',
      );
    }
  }

  // ───────────────────────────────────────────────────────────────────────
  // كل إقلاع (من `beforeOpen` بعد `runBeforeOpen`، أي بعد مطابقة PG)
  // ───────────────────────────────────────────────────────────────────────

  /// SQLite: شفاء الأعمدة الناقصة. PG: ملء البيانات **في إقلاع الترقية وحده**
  /// (`versionBefore < 202`؛ drift يختم الإصدار بعد `beforeOpen` فيُعاد إن
  /// انقطع). لا تُوقف الإقلاع: كل مجموعة في `try` مستقل وتُسجَّل.
  Future<void> ensureSchemaV202(OpeningDetails details) async {
    await _v202Guard('columns', addV202Columns);
    final before = details.versionBefore;
    if (_isPostgres && before != null && before < 202) {
      await _v202Guard('data fill', fillV202Data);
    }
  }

  Future<void> _v202Guard(String what, Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      debugPrint('[Schema v202] $what: $e');
      await DiagnosticLogger.log('SCHEMA-V202', '$what: $e');
    }
  }
}
