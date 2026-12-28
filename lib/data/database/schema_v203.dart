part of 'database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// SCHEMA v203 — قوائم الأسعار والإضافات والكومبو والطاولات والتقارير (دفعة واحدة)
// ═══════════════════════════════════════════════════════════════════════════
//
// 9 جداول جديدة (132 عموداً) + 24 عموداً على 9 جداول Drift قائمة = 156، و3 أعمدة
// خام على `modifier_items`. كله إضافة: **بلا ملء بيانات**، وبلا مفاتيح أجنبية
// على الأعمدة المضافة، وبلا CHECK. كل عمود قابل للفراغ أو افتراضيه سلوك اليوم.
//
// ⚠️ القائمة أدناه **يجب أن تطابق** أصناف الجداول التسعة؛ يحرس ذلك
// `test/structural/schema_v203_columns_guard_test.dart`.

/// أعمدة `ALTER TABLE ... ADD COLUMN` على جداول قائمة: **24** عموداً.
///
/// بلا `REFERENCES`: مطابقة PostgreSQL تضيف العمود ولا تنشئ المفتاح، فلو صُرّح
/// به لاختلفت القاعدة المرقّاة عن الجديدة. التحقق في طبقة البيانات.
const Map<String, List<String>> kV203AddedColumns = {
  'price_lists': [
    'channel TEXT',
    'branch_id INTEGER',
    'priority INTEGER NOT NULL DEFAULT 0',
  ],
  'price_list_items': ['product_unit_id INTEGER'],
  'offers': ['priority INTEGER NOT NULL DEFAULT 0'],
  'sales_invoice_items': [
    'price_list_id INTEGER',
    'offer_id INTEGER',
    'config_json TEXT',
    'parent_line_global_id TEXT',
    'original_line_global_id TEXT',
  ],
  'sales_invoices': ['service_amount REAL NOT NULL DEFAULT 0'],
  'table_order_items': [
    'unit_name TEXT',
    'quantity_in_base REAL NOT NULL DEFAULT 1',
    'config_json TEXT',
    'price_list_id INTEGER',
    'offer_id INTEGER',
  ],
  'table_orders': [
    'session_no TEXT',
    'customer_id INTEGER',
    'customer_name TEXT',
    'cancel_reason TEXT',
    'service_rate REAL NOT NULL DEFAULT 0',
  ],
  'table_order_payments': ['source_table_order_id INTEGER'],
  'parties': ['email TEXT', 'customer_kind TEXT'],
};

/// أعمدة `modifier_items` الثلاثة (جدول خام خارج Drift).
const Set<String> kV203ModifierItemColumns = {
  'max_quantity',
  'linked_product_id',
  'stock_quantity',
};

extension SchemaV203 on AppDatabase {
  /// الجداول التسعة، الآباء قبل الأبناء.
  List<TableInfo> get _v203NewTables => [
    comboGroups,
    comboItems,
    productChannels,
    productStations,
    tableBookings,
    reportViews,
    reportUserState,
    reportSchedules,
    reportRuns,
  ];

  List<Index> get _v203NewIndexes => [
    idxComboItemsGroup,
    uxProductChannelsScope,
    uxProductStationsPair,
    idxTableBookingsTableStart,
    idxReportViewsUserKey,
    uxReportUserStateKey,
    idxReportSchedulesDue,
    uxReportRunsScheduleDue,
    idxReportRunsStatus,
  ];

  // ───────────────────────────────────────────────────────────────────────
  // خطوة 203 (SQLite؛ PG لا يمرّ بـ`onUpgrade` وجداوله وأعمدته من المطابقة)
  // ───────────────────────────────────────────────────────────────────────

  /// ينشئ الجداول ثم فهارسها؛ «موجود» يُتجاهل فالتكرار بلا أثر.
  Future<void> createV203Tables(Migrator m) async {
    for (final entity in <DatabaseSchemaEntity>[
      ..._v203NewTables,
      ..._v203NewIndexes,
    ]) {
      try {
        await m.create(entity);
      } catch (e) {
        if (!isIdempotentMigrationError(e.toString())) rethrow;
      }
    }
  }

  /// الأعمدة الـ24 بفحص وجود. على PG لا تُنفَّذ: تمريرة المطابقة تضيفها بأنواع
  /// Drift.
  Future<void> addV203Columns() async {
    if (_isPostgres) return;
    for (final e in kV203AddedColumns.entries) {
      await _dmAddColumns(e.key, e.value);
    }
  }

  /// أعمدة `modifier_items` الثلاثة، للمحركين. تناديها [ensureModifierTables]
  /// بعد إنشاء الجدول (وهي مسار PG في كل إقلاع)، وخطوة 203 على SQLite.
  ///
  /// خطوة الترحيل تسبق الإقلاع: قاعدة لم تُفتح فيها الإضافات قط لا تملك الجدول
  /// حينها، فلا شيء يُضاف هنا وتأخذ الأعمدة حين ينشئه الإقلاع بعدها.
  Future<void> addV203ModifierColumns() async {
    if (!_isPostgres) {
      final table = await customSelect(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' "
        "AND name = 'modifier_items'",
      ).get();
      if (table.isEmpty) return;
    }
    final real = _isPostgres ? 'DOUBLE PRECISION' : 'REAL';
    await _dmAddColumns('modifier_items', [
      'max_quantity INTEGER NOT NULL DEFAULT 1',
      'linked_product_id INTEGER',
      'stock_quantity $real NOT NULL DEFAULT 0',
    ]);
  }

  // ───────────────────────────────────────────────────────────────────────
  // كل إقلاع (من `beforeOpen` بعد `runBeforeOpen`)
  // ───────────────────────────────────────────────────────────────────────

  /// يشفي الأعمدة الناقصة على SQLite. على PG تفعل ذلك المطابقة و
  /// [ensureModifierTables] في الإقلاع نفسه. لا يوقف الإقلاع: يُسجَّل ويمضي.
  Future<void> ensureSchemaV203() async {
    if (_isPostgres) return;
    for (final (what, action) in <(String, Future<void> Function())>[
      ('columns', addV203Columns),
      ('modifier columns', addV203ModifierColumns),
    ]) {
      try {
        await action();
      } catch (e) {
        debugPrint('[Schema v203] $what: $e');
        await DiagnosticLogger.log('SCHEMA-V203', '$what: $e');
      }
    }
  }
}
