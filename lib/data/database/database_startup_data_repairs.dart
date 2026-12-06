// Startup data-repair helpers (legacy date strings, stock-movement unit cost)
// split out of database_startup.dart (file-size ratchet). Pure extraction —
// same AppDatabase extension pattern, no behaviour change.
part of 'database.dart';

extension DatabaseStartupDataRepairs on AppDatabase {
  /// C-PERF-1 + F-DB-1: repair text-typed date columns so Drift's int cast can't
  /// crash the boot. Originally 8×6 = 48 full-table UPDATEs on EVERY boot. The
  /// maintenance made it a permanent one-shot flag, which disabled the guard
  /// forever after the first clean boot — a text date injected later (e.g. a
  /// manual backend DB edit) then re-crashed boot with no self-heal. Now: a
  /// cheap per-table detection probe runs every boot (one LIMIT-1 scan per
  /// table, ~6× cheaper than the old per-column UPDATEs), and the expensive
  /// per-column repair only fires for a table that actually holds a text date.
  /// Keeps the fast clean common case AND restores the corruption self-heal.
  /// Returns rows fixed. Table/column names are hardcoded constants (no user
  /// input) so the string-built SQL is injection-safe.
  Future<int> fixLegacyDateTimeStrings() async {
    if (_isPostgres) return -1;
    const tables = [
      'products',
      'categories',
      'parties',
      'sales_invoices',
      'purchase_invoices',
      'stock_movements',
      'table_orders',
      'users',
    ];
    const candidateCols = [
      'created_at',
      'updated_at',
      'deleted_at',
      'invoice_date',
      'order_date',
      'payment_date',
    ];
    int fixed = 0;
    for (final t in tables) {
      // Which candidate date columns actually exist on this table.
      List<String> cols;
      try {
        final info = await customSelect(
          "SELECT name FROM pragma_table_info('$t')",
        ).get();
        final present = info.map((r) => r.data['name'] as String).toSet();
        cols = candidateCols.where(present.contains).toList();
      } catch (e) {
        debugPrint('[Startup] fixDateTime pragma $t (safe-skip): $e');
        continue;
      }
      if (cols.isEmpty) continue;
      // Cheap probe: does ANY of this table's date columns hold a text value?
      final orClause = cols.map((c) => "typeof($c) = 'text'").join(' OR ');
      bool hasText;
      try {
        final hit = await customSelect(
          'SELECT 1 FROM $t WHERE $orClause LIMIT 1',
        ).get();
        hasText = hit.isNotEmpty;
      } catch (e) {
        debugPrint('[Startup] fixDateTime probe $t (safe-skip): $e');
        continue;
      }
      if (!hasText) continue; // fast path — clean table, no repair scan needed
      // Repair only the tripped table's columns.
      for (final col in cols) {
        try {
          fixed += await customUpdate(
            "UPDATE $t SET $col = CAST(strftime('%s','now') AS INTEGER) "
            "WHERE typeof($col) = 'text'",
            updates: {},
          );
        } catch (e) {
          debugPrint('[Startup] fixDateTime $t.$col (safe-skip): $e');
        }
      }
    }
    return fixed;
  }

  /// C-PERF-2: backfill historical `stock_movements.unit_cost = 0/null` from
  /// `products.cost_price`. One-shot: the WHERE only matches rows that can
  /// actually be improved (product has a positive cost), so once none remain
  /// the `startup_unit_cost_backfill_done` flag is set and later boots skip it.
  /// Returns rows fixed, or -1 when skipped.
  ///
  /// DISABLED at boot (DEFECT-225): NOT called by the startup path any more.
  /// Kept only as an explicit manual tool; it rewrites history with the
  /// current cost and must not be wired back without an approved decision.
  Future<int> backfillStockMovementUnitCost() async {
    if (_isPostgres) return -1;
    const flag = 'startup_unit_cost_backfill_done';
    if (await getSettingValue(flag) == 'true') return -1;
    int fixed = 0;
    try {
      fixed = await customUpdate(
        'UPDATE stock_movements SET unit_cost = '
        '(SELECT p.cost_price FROM products p WHERE p.id = stock_movements.product_id) '
        'WHERE (unit_cost = 0 OR unit_cost IS NULL) '
        'AND EXISTS (SELECT 1 FROM products p WHERE p.id = stock_movements.product_id '
        'AND COALESCE(p.cost_price, 0) > 0)',
        updates: {},
      );
    } catch (e) {
      debugPrint('[Startup] fixStockMovementsCost: $e');
      return 0;
    }
    // F-ACCT-2: arm the one-shot flag only once NO zero/null-cost movement
    // remains whose product still EXISTS. `fixed == 0` also occurs when the
    // remaining rows point at currently-uncosted products (cost_price = 0);
    // those gain a WAC on a later purchase and must still be backfilled, or the
    // period's COGS/inventory valuation stays understated. Orphan rows (product
    // deleted) can never be improved, so they must not pin the scan on forever.
    // Consistent with the sales-COGS backfill (F-ACCT-1). The expensive UPDATE
    // still only runs while candidates exist, preserving the C-PERF-2 win.
    int remaining = 0;
    try {
      final rows = await customSelect(
        'SELECT COUNT(*) AS c FROM stock_movements sm '
        'WHERE (sm.unit_cost = 0 OR sm.unit_cost IS NULL) '
        'AND EXISTS (SELECT 1 FROM products p WHERE p.id = sm.product_id)',
      ).get();
      remaining = (rows.first.data['c'] as int?) ?? 0;
    } catch (e) {
      debugPrint('[Startup] fixStockMovementsCost probe: $e');
      remaining = 1; // on probe failure, do NOT arm the flag — retry next boot
    }
    if (remaining == 0) await setSetting(flag, 'true');
    return fixed;
  }

  /// Staged warehouse transfers post Dr/Cr `goods_in_transit` / `inventory`
  /// (WhTransferService) and fail with `accounts_not_mapped` otherwise.
  /// Idempotent startup step; "mapped" = a global `account_mappings` row:
  ///  * `inventory` unmapped -> map the default inventory account (1136), else the
  ///    single detail account under 113 that is clearly the goods-for-sale stock;
  ///  * `goods_in_transit` unmapped -> reuse an active «بضاعة بالطريق» account or
  ///    create it (asset/detail/debit) next to the inventory account at the next
  ///    free code, then map it.
  /// Never touches a purpose that already has a mapping. Returns what it did.
  Future<List<String>> ensureStagedTransferAccounts() async {
    const gitName = 'بضاعة بالطريق';
    final did = <String>[];
    Future<bool> mapped(String p) async => (await (select(accountMappings)
              ..where((m) => m.purpose.equals(p) & m.costCenterId.isNull())
              ..limit(1))
            .get())
        .isNotEmpty;
    Future<void> map(String p, Account a) async {
      await into(accountMappings).insert(AccountMappingsCompanion.insert(
        purpose: p,
        accountId: a.id,
        description: Value('Staged transfers: $p'),
      ));
      did.add('mapped $p -> ${a.code} ${a.name}');
    }

    bool postable(Account? a) =>
        a != null && a.isActive && a.deletedAt == null && a.accountNature == 'detail';

    await transaction(() async {
      if (!await mapped('inventory')) {
        var inv = await getAccountByCode(AccountingDao.accountPurposes['inventory']!);
        if (!postable(inv)) {
          final parent = await getAccountByCode('113');
          final cands = parent == null
              ? <Account>[]
              : await (select(accounts)
                    ..where((a) =>
                        a.parentId.equals(parent.id) &
                        a.isActive.equals(true) &
                        a.accountNature.equals('detail') &
                        a.name.like('مخزون البضاعة للبيع%')))
                  .get();
          inv = cands.length == 1 ? cands.single : null;
        }
        if (postable(inv)) {
          await map('inventory', inv!);
        } else {
          did.add('inventory purpose unmapped and no clear inventory account: skipped');
        }
      }

      // «بضاعة بالطريق»: reuse the active account or create it at the next free code.
      Future<Account?> resolveGit() async {
        var git = await (select(accounts)
              ..where((a) =>
                  a.name.equals(gitName) &
                  a.accountType.equals('asset') &
                  a.accountNature.equals('detail') &
                  a.isActive.equals(true) &
                  a.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
        if (git != null) return git;
        final inv = await getAccountByPurpose('inventory');
        var parent = inv?.parentId == null ? null : await getAccountById(inv!.parentId!);
        parent ??= await getAccountByCode('113');
        if (parent == null) {
          did.add('goods_in_transit unmapped and no inventory parent account: skipped');
          return null;
        }
        final sibs = await (select(accounts)..where((a) => a.parentId.equals(parent!.id))).get();
        var n = 0;
        for (final s in sibs) {
          final v = int.tryParse(s.code);
          if (v != null && v > n) n = v;
        }
        var code = n > 0 ? n + 1 : (int.tryParse('${parent.code}1') ?? 0);
        if (code == 0) {
          did.add('goods_in_transit: no numeric code available under ${parent.code}: skipped');
          return null;
        }
        // WP3b: prefer the registry default (1138) when free — 1139 is now taken
        // by the semi-finished inventory account, so max+1 would skip it.
        final pref = AccountingDao.accountPurposes['goods_in_transit']!;
        if (await getAccountByCode(pref) == null) code = int.parse(pref);
        while (await getAccountByCode('$code') != null) {
          code++;
        }
        await _acct('$code', gitName, 'Goods in Transit', 'asset', 'detail', 'debit',
            parent.level + 1, parent.code);
        git = await getAccountByCode('$code');
        if (git != null) did.add('created account $code $gitName under ${parent.code}');
        return git;
      }

      if (!await mapped('goods_in_transit')) {
        final git = await resolveGit();
        if (git != null) await map('goods_in_transit', git);
      } else {
        await _remapAutoDefaultGit(did, resolveGit);
      }    });
    for (final m in did) {
      debugPrint('[Startup] staged-transfer accounts: $m');
    }
    return did;
  }

  /// One-time fix for installs where syncDefaultAccounts auto-mapped
  /// `goods_in_transit` to 1134 (Finished Goods). Remaps ONLY when: exactly one
  /// global mapping row exists, it points at code 1134 and still carries the
  /// auto description `Default mapping for goods_in_transit` (user edits are
  /// never touched), no `wh_transfer*` journal entry has a line on that account
  /// and no transfer doc in wh_mobile_docs has left requested/approved. After the
  /// remap the row no longer points at 1134, so a second run is a no-op.
  Future<void> _remapAutoDefaultGit(List<String> did, Future<Account?> Function() resolveGit) async {
    const purpose = 'goods_in_transit';
    final rows = await (select(accountMappings)..where((m) => m.purpose.equals(purpose))).get();
    final global = rows.where((m) => m.costCenterId == null).toList();
    if (global.length != 1) return;
    final row = global.single;
    final acc = await getAccountById(row.accountId);
    if (acc == null || acc.code != '1134') return;
    if (row.description != 'Default mapping for $purpose') {
      did.add('goods_in_transit remap skipped: 1134 mapping was edited by the user');
      return;
    }
    try {
      final used = await transaction(() => customSelect(
        'SELECT COUNT(*) AS c FROM journal_entry_lines jl '
        'JOIN journal_entries je ON je.id = jl.entry_id '
        "WHERE jl.account_id = ? AND je.reference_type LIKE 'wh_transfer%'",
        variables: [Variable.withInt(acc.id)],
      ).getSingle());
      if (((used.data['c'] as num?) ?? 1) != 0) {
        did.add('goods_in_transit remap skipped: staged-transfer entries already posted to 1134');
        return;
      }
      try {
        final docs = await transaction(() => customSelect(
          "SELECT COUNT(*) AS c FROM wh_mobile_docs WHERE kind = 'transfer' "
          "AND state NOT IN ('requested', 'approved', 'rejected', 'cancelled')",
        ).getSingle());
        if (((docs.data['c'] as num?) ?? 1) != 0) {
          did.add('goods_in_transit remap skipped: a transfer document already reached in_transit');
          return;
        }
      } catch (e) {
        final msg = '$e'.toLowerCase();
        if (!msg.contains('no such table') && !msg.contains('does not exist')) rethrow;
      }
    } catch (e) {
      did.add('goods_in_transit remap skipped: cannot verify safety ($e)');
      return;
    }
    final git = await resolveGit();
    if (git == null || git.id == acc.id) return;
    await (update(accountMappings)..where((m) => m.id.equals(row.id))).write(
      AccountMappingsCompanion(
        accountId: Value(git.id),
        description: const Value('Staged transfers: goods_in_transit'),
      ),
    );
    did.add('remapped goods_in_transit 1134 -> ${git.code} ${git.name}');
  }

  /// قرار الشركة 24/11/2026 (ب-1): طلب البيع **لا يحجز الكميات مطلقاً**.
  ///
  /// الحجز كان يكتب `inventory_balances.reserved_quantity` (ومرآته
  /// `location_stock.reserved_quantity` للموقع الافتراضي) عند اعتماد الطلب. أُزيل
  /// الحجز من الكود، لكن قواعد قائمة فيها طلبات معتمدة ما زال محجوزها > 0، وشرط خصم
  /// البيع `(quantity - reserved_quantity) + delta >= 0` سيظل يطرحه من المتاح.
  /// هذه الخطوة **مرّة واحدة** تصفّر ما تبقّى. العمودان يبقيان في المخطط (لا حذف
  /// ولا ترحيل مخطط)، وعروض «المحجوز» تعرض القيمة (صفراً).
  ///
  /// - تعمل على المضيف/المستقل فقط: في وضع عميل الشبكة والمرآة المضيف هو صاحب
  ///   الأرصدة والتصفير يصلهما بالمزامنة (`inventory_balance_sync_strategy`).
  /// - علم `so_reservation_zeroed_done` يمنع التكرار؛ لا يُضبط إلا بعد نجاح التصفير.
  /// - السجلّ يحمل **أعداد الصفوف فقط** (بلا أسماء ولا كميات ولا أرقام أطراف).
  static const _soReservationZeroedFlag = 'so_reservation_zeroed_done';

  /// يعيد عدد صفوف `inventory_balances` المصفَّرة، أو `-1` إن تُخطّيت
  /// (علم «تم» مضبوط أو عميل/مرآة).
  Future<int> zeroSalesOrderReservationsOnce() async {
    final mode = await getSettingValue('network_mode');
    if (mode == 'client' || mode == 'mirror') return -1;
    if (await getSettingValue(_soReservationZeroedFlag) == 'true') return -1;

    int balances = 0;
    int bins = 0;
    try {
      balances = await customUpdate(
        'UPDATE inventory_balances SET reserved_quantity = 0 '
        'WHERE reserved_quantity <> 0',
        updates: {},
      );
    } catch (e) {
      // لا نضبط العلم: تُعاد المحاولة في الإقلاع التالي.
      debugPrint('[Startup] zeroSalesOrderReservations balances: $e');
      return 0;
    }
    try {
      bins = await customUpdate(
        'UPDATE location_stock SET reserved_quantity = 0 '
        'WHERE reserved_quantity <> 0',
        updates: {},
      );
    } catch (e) {
      // الجدول اختياري (مواقع التخزين) وقد لا يكون منشأً: ليس خطأً.
      debugPrint('[Startup] zeroSalesOrderReservations location_stock '
          '(safe-skip): $e');
    }
    await setSetting(_soReservationZeroedFlag, 'true');
    await DiagnosticLogger.log(
      'SO-RESERVATION-ZEROED',
      'inventory_balances rows zeroed: $balances; location_stock rows '
          'zeroed: $bins (sales-order reservation removed, company decision '
          '2026-11-24)',
    );
    return balances;
  }
}
