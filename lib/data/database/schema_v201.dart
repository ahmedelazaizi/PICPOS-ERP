part of 'database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// SCHEMA v201 — المستندات والأذون والتحويل الجزئي والصلاحيات الفردية لكل فرع
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع الملزم الوحيد: `.agents/qa/schema_201_spec_v2.md` (مغلقة — النسخة 2)،
// §9-أ. كلُّ خطوة متساوية الأثر (`IF NOT EXISTS`، فحص `PRAGMA table_info`،
// ملء مشروط) فانقطاع الترحيل في المنتصف يُستأنف عند الإقلاع التالي.
//
// ⚠️ قائمة الأعمدة أدناه **يجب أن تتطابق حرفياً** مع الأصناف: `sales_order_tables.dart`
// و`quotation_tables.dart` و`sales_purchase_tables.dart` (`SalesInvoices`) و
// `auth_tables.dart` (`UserBranchAccess`)؛ يحرس ذلك
// `test/structural/schema_v201_columns_guard_test.dart` (3 جداول و50 + 39 = 89).

/// أعمدة `ALTER TABLE ... ADD COLUMN` على جداول قائمة (39 عموداً، §9-أ الخطوة 3).
const Map<String, List<String>> kV201AddedColumns = {
  'sales_invoices': [
    'source TEXT',
    'sales_order_id INTEGER',
    'original_invoice_id INTEGER',
  ],
  'sales_orders': [
    'rep_employee_id INTEGER',
    'payment_method TEXT',
    'currency_id INTEGER REFERENCES currencies(id)',
    'exchange_rate REAL',
    'price_list_id INTEGER REFERENCES price_lists(id)',
    'delivery_address TEXT',
    'delivery_terms TEXT',
    'customer_ref TEXT',
    'user_id INTEGER REFERENCES users(id)',
    'branch_id INTEGER REFERENCES branches(id)',
    'prices_include_tax INTEGER NOT NULL DEFAULT 0',
    'cancel_reason TEXT',
    'approved_at INTEGER',
    'approved_by INTEGER',
    'quotation_id INTEGER',
    'cancelled_at INTEGER',
    'cancelled_by INTEGER',
  ],
  'sales_order_items': [
    'unit_name TEXT',
    'quantity_in_base REAL NOT NULL DEFAULT 1',
    'line_no INTEGER NOT NULL DEFAULT 0',
    'invoiced_qty REAL NOT NULL DEFAULT 0',
  ],
  'quotations': [
    'currency_id INTEGER REFERENCES currencies(id)',
    'exchange_rate REAL',
    'branch_id INTEGER REFERENCES branches(id)',
    'prices_valid_until_expiry INTEGER NOT NULL DEFAULT 1',
    'prices_include_tax INTEGER NOT NULL DEFAULT 0',
    'rep_employee_id INTEGER',
    'customer_ref TEXT',
    'cancel_reason TEXT',
    'followup_status TEXT',
    'cancelled_at INTEGER',
    'cancelled_by INTEGER',
  ],
  'quotation_items': [
    'unit_name TEXT',
    'quantity_in_base REAL NOT NULL DEFAULT 1',
    'converted_qty REAL NOT NULL DEFAULT 0',
  ],
  'user_branch_access': [
    'role_id INTEGER REFERENCES roles(id)',
  ],
};

/// الأكواد المحذوفة (§8): `pos_booking` والأحد عشر `bookings_*` و`tables_reserve`.
const Set<String> kV201RetiredPermissionCodes = {
  'pos_booking',
  'tables_reserve',
  'bookings_view',
  'bookings_add',
  'bookings_edit',
  'bookings_cancel',
  'bookings_status',
  'bookings_assign',
  'bookings_deposit',
  'bookings_services_manage',
  'bookings_resources_manage',
  'bookings_reports',
  'bookings_settings',
};

/// جداول الحجوزات الخمسة: أصنافها أُزيلت من Drift وهي **باقية فعلياً** (§7).
const List<String> kV201RetiredBookingTables = [
  'booking_reminders',
  'bookings',
  'booking_services',
  'booking_resources',
  'table_reservations',
];

/// مفاتيح `settings` للحالة المحلية للجهاز (§7-ب)، وتُدرج في
/// `kDeviceLocalSettingKeys` فلا تُزامَن.
const String kV201PendingDropKey = 'v201_retired_tables_pending_drop';
const String kV201DepositsBaselineKey = 'v201_legacy_deposits_baseline';
const String kV201KnownPermissionCodesKey = 'v201_known_permission_codes';
const String kV201FinanceManagerLinkKey =
    'v201_finance_manager_branch_link_done';

extension SchemaV201 on AppDatabase {
  // ───────────────────────────────────────────────────────────────────────
  // الخطوة 3: أعمدة الجداول القائمة (فحص PRAGMA يجعل التكرار بلا أثر)
  // ───────────────────────────────────────────────────────────────────────

  Future<void> addV201Columns() async {
    for (final e in kV201AddedColumns.entries) {
      await _dmAddColumns(e.key, e.value);
    }
  }

  // ───────────────────────────────────────────────────────────────────────
  // الخطوة 4: ensureSchemaV201 (كل إقلاع)
  // ───────────────────────────────────────────────────────────────────────

  /// يُعاد عند كل إقلاع وعند `onCreate`: الأعمدة الناقصة (SQLite فقط؛ أعمدة PG
  /// تأتي من المطابقة بأنواع Drift)، والفهارس الخام العادية والفريدة بعد فحص
  /// التكرارات، وملء البيانات الشرطي، وعمود `lan_paired_devices.last_client_schema`.
  /// لا تُوقف الإقلاع: كل مجموعة في `try` مستقل وتُسجَّل.
  Future<void> ensureSchemaV201() async {
    if (!_isPostgres) {
      await _v201Guard('columns', addV201Columns);
    }
    for (final sql in _v201PlainIndexes) {
      await _v201Guard('index', () => customStatement(sql));
    }
    for (final u in _v201UniqueIndexes) {
      await _v201Guard('unique ${u.name}', () => _v201EnsureUnique(u));
    }
    await _v201Guard('data fill', _v201FillData);
    await _v201Guard('last_client_schema', () async {
      await _dmAddColumns('lan_paired_devices', const [
        'last_client_schema INTEGER',
      ]);
    });
  }

  Future<void> _v201Guard(String what, Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      debugPrint('[Schema v201] $what: $e');
      await DiagnosticLogger.log('SCHEMA-V201', '$what: $e');
    }
  }

  /// فهرس فريد جزئي لا يُنشأ إن وُجد تكرار (يُسجَّل ويُعاد عند الإقلاع التالي).
  Future<void> _v201EnsureUnique(_V201UniqueIndex u) async {
    final dup = await customSelect(
      'SELECT 1 AS x FROM ${u.table} WHERE deleted_at IS NULL '
      'GROUP BY ${u.columns} HAVING COUNT(*) > 1 LIMIT 1',
    ).get();
    if (dup.isNotEmpty) {
      debugPrint('[Schema v201] ${u.name} skipped: duplicates in ${u.table}');
      await DiagnosticLogger.log(
        'SCHEMA-V201',
        '${u.name} not created: duplicate (${u.columns}) in ${u.table}',
      );
      return;
    }
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS ${u.name} '
      'ON ${u.table}(${u.columns}) WHERE deleted_at IS NULL',
    );
  }

  /// ملء البيانات: كلُّه `WHERE col IS NULL`/شرطي فتساوي أثرُ التكرار.
  /// لا ملء لـ`sales_orders.quotation_id` (لا رابط قائم من العرض إلى الطلب).
  Future<void> _v201FillData() async {
    // branch_id من المستودع.
    for (final t in const ['sales_orders', 'quotations']) {
      await customStatement(
        'UPDATE $t SET branch_id = (SELECT w.branch_id FROM warehouses w '
        'WHERE w.id = $t.warehouse_id) WHERE branch_id IS NULL',
      );
    }
    // المفوتر كلياً اليوم: طلب `delivered` وعرض `converted`.
    await customStatement(
      'UPDATE sales_order_items SET invoiced_qty = quantity '
      'WHERE invoiced_qty = 0 AND order_id IN '
      "(SELECT id FROM sales_orders WHERE status = 'delivered')",
    );
    await customStatement(
      'UPDATE quotation_items SET converted_qty = quantity '
      'WHERE converted_qty = 0 AND quotation_id IN '
      "(SELECT id FROM quotations WHERE status = 'converted')",
    );
    // رقم طلب البيع على الفاتورة من الرابط القائم على الطلب.
    await customStatement(
      'UPDATE sales_invoices SET sales_order_id = (SELECT so.id FROM '
      'sales_orders so WHERE so.converted_to_invoice_id = sales_invoices.id '
      'AND so.deleted_at IS NULL ORDER BY so.id LIMIT 1) '
      'WHERE sales_order_id IS NULL AND id IN (SELECT converted_to_invoice_id '
      'FROM sales_orders WHERE converted_to_invoice_id IS NOT NULL '
      'AND deleted_at IS NULL)',
    );
    await _v201FillOriginalInvoice();
  }

  /// `original_invoice_id` من نص `notes` (`Return for invoice #<id>|gid:<uuid>`)
  /// **حيث أمكن التحليل بتطابق وحيد**، وإلا يبقى فارغاً. المعرّف العالمي أولاً.
  Future<void> _v201FillOriginalInvoice() async {
    final rows = await customSelect(
      'SELECT id, notes FROM sales_invoices WHERE original_invoice_id IS NULL '
      "AND notes LIKE 'Return for invoice #%'",
    ).get();
    for (final r in rows) {
      final id = (r.data['id'] as num).toInt();
      final notes = r.data['notes'] as String?;
      int? target;
      final gid = returnOriginalGidFromNote(notes);
      if (gid != null) {
        final m = await customSelect(
          'SELECT id FROM sales_invoices WHERE global_id = ?',
          variables: [Variable<String>(gid)],
        ).get();
        if (m.length == 1) target = (m.first.data['id'] as num).toInt();
      }
      final numeric = returnOriginalIdFromNote(notes);
      if (target == null && gid == null && numeric != null) {
        final m = await customSelect(
          'SELECT id FROM sales_invoices WHERE id = ?',
          variables: [Variable<int>(numeric)],
        ).get();
        if (m.length == 1) target = numeric;
      }
      if (target == null || target == id) continue;
      await customStatement(
        'UPDATE sales_invoices SET original_invoice_id = ? '
        'WHERE id = ? AND original_invoice_id IS NULL',
        [target, id],
      );
    }
  }

  // ───────────────────────────────────────────────────────────────────────
  // الخطوة 5: الصلاحيات
  // ───────────────────────────────────────────────────────────────────────

  /// يحذف أكواد الحجز (`role_permissions` قبل `permissions`)، ثم **يمنح الأكواد
  /// الجديدة وحدها** (فرق قائمة الأكواد المعروفة) بالافتراضي المحسوم، ثم يحفظ
  /// `v201_known_permission_codes` ويختم بصمة المصفوفة — **بلا إعادة منح ما
  /// نزعه المشغّل** (م-17). تُنفَّذ مرة واحدة: بعد حفظ القائمة المعروفة لا تعود.
  /// [includeExisting] (مسار الترقية من 200 فقط): يضم الأكواد القائمة صفوفاً
  /// ([kV201GrantsOnUpgradeAlso]) إلى المنح لمرة واحدة.
  Future<void> applyV201Permissions({bool includeExisting = false}) async {
    final codes = kV201RetiredPermissionCodes.toList();
    final marks = List.filled(codes.length, '?').join(',');
    await customStatement(
      'DELETE FROM role_permissions WHERE permission_id IN '
      '(SELECT id FROM permissions WHERE code IN ($marks))',
      codes,
    );
    await customStatement(
      'DELETE FROM permissions WHERE code IN ($marks)',
      codes,
    );
    if (await _isClientMode()) return; // الخادم هو المرجع في وضع العميل
    if (await getSettingValue(kV201KnownPermissionCodesKey) != null) return;

    final existing = await customSelect('SELECT code FROM permissions').get();
    if (existing.isEmpty) return; // تنصيبة جديدة: البذرة تمنح بنفسها.
    final known = {for (final r in existing) r.data['code'] as String};

    final master = {for (final p in PermissionCodes.masterList) p['code']!};
    final fresh = <String>{
      ...master.difference(known),
      if (includeExisting) ...kV201GrantsOnUpgradeAlso,
    };
    await syncAllPermissions(); // يُدرج الأكواد الناقصة ويمنح مدير النظام
    await grantV201RolePermissions(only: fresh);
    await setSetting(
      kV201KnownPermissionCodesKey,
      jsonEncode((master.toList()..sort())),
    );
    await setSetting(
      kRoleGrantMatrixFingerprint,
      computeRoleGrantMatrixFingerprint(),
    );
  }

  /// تنصيبة جديدة: الأكواد كلها «معروفة» من أول بذرة فتُختم القائمة بلا منح،
  /// كي لا يعامل الإقلاع الثاني بذرتها كترقية (يُستدعى بعد مزامنة الصلاحيات).
  Future<void> stampV201KnownPermissionCodesIfAbsent() async {
    if (await _isClientMode()) return;
    if (await getSettingValue(kV201KnownPermissionCodesKey) != null) return;
    final n = await customSelect('SELECT COUNT(*) AS c FROM permissions').get();
    if ((n.first.data['c'] as num).toInt() == 0) return;
    final master = {for (final p in PermissionCodes.masterList) p['code']!};
    await setSetting(
      kV201KnownPermissionCodesKey,
      jsonEncode((master.toList()..sort())),
    );
  }
  // ───────────────────────────────────────────────────────────────────────
  // الخطوة 6 (م-3): ربط «المدير المالي» بفروعه
  // ───────────────────────────────────────────────────────────────────────

  /// لكل مستخدم نشط دوره «مدير مالي» وليس له صفوف `user_branch_access`: صف لكل
  /// فرع قائم (`role_id` فارغ)، إبقاءً لوصوله الحالي بعد حذف تجاوز الاسم.
  /// على المضيف والمستقل فقط (العميل يستلم اللقطة). علمٌ يمنع التكرار.
  Future<void> linkFinanceManagersToBranches() async {
    if (await _isClientMode()) return;
    if (await getSettingValue(kV201FinanceManagerLinkKey) == 'true') return;
    await customStatement(
      'INSERT INTO user_branch_access (user_id, branch_id) '
      'SELECT u.id, b.id FROM users u '
      'JOIN roles r ON r.id = u.role_id AND r.name = ? '
      'CROSS JOIN branches b '
      'WHERE u.is_active = ${sqlBool(true)} AND u.deleted_at IS NULL '
      'AND b.deleted_at IS NULL '
      'AND NOT EXISTS (SELECT 1 FROM user_branch_access a '
      'WHERE a.user_id = u.id) '
      'ON CONFLICT DO NOTHING',
      ['مدير مالي'],
    );
    await setSetting(kV201FinanceManagerLinkKey, 'true');
  }

  // ───────────────────────────────────────────────────────────────────────
  // الخطوة 7: علامة الجداول المتقاعدة وجرد العرابين المحتجزة (قراءة فقط)
  // ───────────────────────────────────────────────────────────────────────

  /// يكتب `v201_retired_tables_pending_drop = 1` إن وُجد أي جدول من الخمسة،
  /// ويجرد العرابين المحتجزة (شرط S1) في `v201_legacy_deposits_baseline`.
  /// **بلا DROP، وبلا نسخ عرابين، وبلا مساس بـ`parties.balance` ولا بحساب 2134.**
  Future<void> markRetiredBookingTables() async {
    var any = false;
    for (final t in kV201RetiredBookingTables) {
      if (await _retiredTableExists(t)) any = true;
    }
    if (!any) return;
    if (await getSettingValue(kV201PendingDropKey) == null) {
      await setSetting(kV201PendingDropKey, '1');
    }
    if (await getSettingValue(kV201DepositsBaselineKey) != null) return;
    if (!await _retiredTableExists('bookings')) return;
    final rows = await customSelect(
      'SELECT COUNT(*) AS c, COALESCE(SUM(deposit_amount), 0) AS s '
      'FROM bookings WHERE deposit_amount > 0 AND deposit_status = ? '
      'AND invoice_id IS NULL AND deleted_at IS NULL',
      variables: [const Variable<String>('held')],
    ).get();
    final r = rows.first.data;
    await setSetting(
      kV201DepositsBaselineKey,
      jsonEncode({
        'count': (r['c'] as num).toInt(),
        'sum': (r['s'] as num).toDouble(),
      }),
    );
  }
}

class _V201UniqueIndex {
  const _V201UniqueIndex(this.name, this.table, this.columns);
  final String name;
  final String table;
  final String columns;
}

const _v201PlainIndexes = <String>[
  // @TableIndex للجداول الجديدة (دفاعاً، IF NOT EXISTS)
  'CREATE INDEX IF NOT EXISTS idx_delivery_notes_invoice '
      'ON delivery_notes(invoice_id)',
  'CREATE INDEX IF NOT EXISTS idx_delivery_notes_date '
      'ON delivery_notes(note_date)',
  'CREATE INDEX IF NOT EXISTS idx_delivery_notes_party '
      'ON delivery_notes(party_id)',
  'CREATE INDEX IF NOT EXISTS idx_dni_note ON delivery_note_items(note_id)',
  'CREATE INDEX IF NOT EXISTS idx_dni_invoice_item '
      'ON delivery_note_items(invoice_item_id)',
  'CREATE INDEX IF NOT EXISTS idx_ubp_user ON user_branch_permissions(user_id)',
  // الفهارس الخام العادية على الجداول القائمة (§9-أ الخطوة 4)
  'CREATE INDEX IF NOT EXISTS idx_si_sales_order '
      'ON sales_invoices(sales_order_id)',
  'CREATE INDEX IF NOT EXISTS idx_si_original_invoice '
      'ON sales_invoices(original_invoice_id)',
  'CREATE INDEX IF NOT EXISTS idx_so_quotation ON sales_orders(quotation_id)',
  'CREATE INDEX IF NOT EXISTS idx_so_converted_invoice '
      'ON sales_orders(converted_to_invoice_id)',
  'CREATE INDEX IF NOT EXISTS idx_quot_converted_inv '
      'ON quotations(converted_to_invoice_id)',
];

const _v201UniqueIndexes = <_V201UniqueIndex>[
  _V201UniqueIndex('ux_delivery_notes_number', 'delivery_notes', 'note_number'),
  _V201UniqueIndex(
    'ux_dni_note_item',
    'delivery_note_items',
    'note_id, invoice_item_id',
  ),
  _V201UniqueIndex(
    'ux_ubp_user_branch_code',
    'user_branch_permissions',
    'user_id, branch_id, permission_code',
  ),
  // و-4: `accounts.code` بلا قيد فريد اليوم.
  _V201UniqueIndex('ux_accounts_code', 'accounts', 'code'),
];
