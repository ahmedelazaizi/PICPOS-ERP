// م-ح-47 (ب) / ج2-02 — تعبئة الأرصدة المفقودة عند الإقلاع لا تترك رصيداً بلا قيد.
// مشتركة بين SQLite وPostgreSQL.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import 'atomic_scenarios.dart' show injectJournalFailure, removeJournalFailure;

Future<int> _c(AppDatabase db, String sql) async =>
    ((await db.customSelect(sql).getSingle()).data.values.first as num).toInt();

Future<int> _orphan(AppDatabase db, {double cost = 5}) async {
  final wh = (await db.getDefaultWarehouse())!.id;
  return db.into(db.products).insert(ProductsCompanion.insert(
      code: 'BF-${DateTime.now().microsecondsSinceEpoch}',
      name: 'صنف بلا رصيد',
      trackInventory: const Value(true),
      currentStock: const Value(10),
      costPrice: Value(cost),
      warehouseId: Value(wh)));
}

Future<void> _expectNothing(AppDatabase db) async {
  expect(await _c(db, 'SELECT COUNT(*) FROM inventory_balances'), 0);
  expect(await _c(db, "SELECT COUNT(*) FROM stock_movements WHERE movement_type='opening_stock'"), 0);
  expect(await _c(db, "SELECT COUNT(*) FROM journal_entries WHERE reference_type='opening_inventory'"), 0);
}

final Map<String, Future<void> Function(AppDatabase)> kBackfillChecks = {
  'الربط الكامل ⇒ رصيد وحركة وقيد متوازن': (db) async {
    await db.syncDefaultAccounts();
    await _orphan(db);
    expect(await db.backfillMissingInventoryBalances(), 1);
    expect(await _c(db, 'SELECT COUNT(*) FROM inventory_balances'), 1);
    expect(await _c(db, "SELECT COUNT(*) FROM journal_entries WHERE reference_type='opening_inventory'"), 1);
    final s = await db
        .customSelect("SELECT COALESCE(SUM(l.debit),0) AS d, COALESCE(SUM(l.credit),0) AS c FROM journal_entry_lines l "
            "JOIN journal_entries e ON e.id=l.entry_id WHERE e.reference_type='opening_inventory'")
        .getSingle();
    expect((s.data['d'] as num).toDouble(), 50);
    expect((s.data['c'] as num).toDouble(), 50);
    expect(await db.backfillMissingInventoryBalances(), 0, reason: 'idempotent');
  },
  'غياب «الأرصدة الافتتاحية» ⇒ لا رصيد ولا حركة ولا قيد (يتراجع الصنف كله)': (db) async {
    await db.syncDefaultAccounts();
    await _orphan(db);
    await db.customStatement("DELETE FROM account_mappings WHERE purpose = 'opening_equity'");
    await db.customStatement("UPDATE accounts SET code = '318-x' WHERE code = '318'");
    expect(await db.backfillMissingInventoryBalances(), 0);
    await _expectNothing(db);
  },
  'فشل القيد ⇒ لا رصيد ولا حركة (لا رصيد بلا قيد) ولا يُوقف الإقلاع': (db) async {
    await db.syncDefaultAccounts();
    await _orphan(db);
    await injectJournalFailure(db);
    try {
      expect(await db.backfillMissingInventoryBalances(), 0);
    } finally {
      await removeJournalFailure(db);
    }
    await _expectNothing(db);
    expect(await db.backfillMissingInventoryBalances(), 1, reason: 'يُعاد في الإقلاع التالي');
  },
  'صنف بتكلفة صفرية (بلا قيمة) يُعبَّأ بلا قيد وبجانبه صنف مقيَّد': (db) async {
    await db.syncDefaultAccounts();
    await _orphan(db);
    await _orphan(db, cost: 0); // بلا قيمة ⇒ لا قيد مطلوب فيمرّ
    expect(await db.backfillMissingInventoryBalances(), 2);
    expect(await _c(db, "SELECT COUNT(*) FROM journal_entries WHERE reference_type='opening_inventory'"), 1);
  },
};
