// bulk_support.dart — مشترك بين test/qa_e2e/bulk_invoice_load_test.dart (L1/L4)
// و tool/qa/bulk_writer.dart (L3). للقياس فقط؛ لا يمسّ lib/.
//
// ⚠️ بلا SQLCipher: PRAGMA key غير مطبّقة (اختبارات على sqlite3 عادي). باقي
// PRAGMA الإنتاج (connection_io.dart:106-119) مطبّقة كما هي.
// ignore_for_file: avoid_dynamic_calls
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/data/repositories/treasury_repository_impl.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:shelf/shelf.dart' as shelf;

/// نفس PRAGMA الإنتاج (connection_io.dart:106-119) بلا PRAGMA key.
/// دالة top-level لأنها تُرسَل إلى isolate الخلفية.
void prodPragmas(dynamic raw) {
  raw.execute('PRAGMA foreign_keys = ON;');
  raw.execute('PRAGMA journal_mode = WAL;');
  raw.execute('PRAGMA synchronous = NORMAL;');
  raw.execute('PRAGMA busy_timeout = 60000;');
  raw.execute('PRAGMA cache_size = -16000;');
  raw.execute('PRAGMA wal_autocheckpoint = 500;');
  raw.execute('PRAGMA temp_store = memory;');
}

/// جذر مخرجات الحمل. D:\qa\db_corruption\<ts>\ فقط.
String qaRoot() => Platform.environment['QA_ROOT'] ?? r'D:\qa\db_corruption';

String tsNow() {
  final n = DateTime.now();
  String p(int v, [int w = 2]) => v.toString().padLeft(w, '0');
  return '${n.year}${p(n.month)}${p(n.day)}_${p(n.hour)}${p(n.minute)}${p(n.second)}';
}

double pct(List<num> v, double q) {
  if (v.isEmpty) return 0;
  final s = [for (final x in v) x.toDouble()]..sort();
  final i = ((s.length - 1) * q).round();
  return s[i];
}

/// تصنيف خطأ SQLite/Drift إلى رمز: 5=BUSY، 6=LOCKED، 517=BUSY_SNAPSHOT ...
String errCode(Object e) {
  final t = e.toString();
  final m = RegExp(r'SqliteException\((\d+)\)').firstMatch(t);
  if (m != null) return 'sqlite_${m.group(1)}';
  if (t.contains('database is locked')) return 'locked_text';
  if (t.contains('517')) return 'text_517';
  final c = RegExp(r'accounting_post_failed|priceBelowCost|insufficient|stock', caseSensitive: false)
      .firstMatch(t);
  if (c != null) return c.group(0)!.toLowerCase();
  return 'other:${t.length > 90 ? t.substring(0, 90) : t}';
}

void bump(Map<String, int> m, String k) => m[k] = (m[k] ?? 0) + 1;

class BulkWorld {
  BulkWorld._(this.file, this.db, this.container, this.sales, this.userId, this.warehouseId,
      this.cashSafeId, this.productIds);

  final File file;
  final AppDatabase db;
  final ProviderContainer container;
  final SalesTransactionOrchestrator sales;
  final int userId, warehouseId, cashSafeId;
  final List<int> productIds;

  static const username = 'bulk_user';
  int _seq = 0;
  final String _tag = DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  /// يفتح (وينشئ إن لزم) قاعدة ملف بـPRAGMA الإنتاج. [products] يُنشأ عند أول فتح فقط.
  static Future<BulkWorld> open(File file, {int products = 600, double stock = 1e7}) async {
    final exec = NativeDatabase.createInBackground(file, setup: prodPragmas);
    final db = AppDatabase.withExecutor(markTestExecutor(exec));
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    await db.syncDefaultAccounts();
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      accountingServiceProvider.overrideWith((ref) => AccountingService(
            ref.watch(accountingRepositoryProvider),
            ref.watch(partiesRepositoryProvider),
            TreasuryRepositoryImpl(db, ref),
            ref.watch(productRepositoryProvider),
            ref.watch(inventoryRepositoryProvider),
            ref.watch(settingsRepositoryProvider),
            ref.watch(auditRepositoryProvider),
          )),
    ]);
    // مرحلة الإقلاع المؤجلة تنتهي قبل القياس (كما في tx_semantics_test).
    await Future<void>.delayed(const Duration(milliseconds: 400));

    final existing = await db
        .customSelect('SELECT id FROM users WHERE username = ?',
            variables: [Variable<String>(username)])
        .get();
    late int userId;
    if (existing.isEmpty) {
      final roleId = await db
          .into(db.roles)
          .insert(RolesCompanion.insert(name: 'bulk-qa', isSystemRole: const Value(false)));
      for (final code in const [
        PermissionCodes.voidPaidInvoice,
        PermissionCodes.posDiscount,
        PermissionCodes.posPriceEdit,
        PermissionCodes.posReturn,
        PermissionCodes.posExchange,
        PermissionCodes.salesReturnDelete,
        PermissionCodes.posPaymentCredit,
        PermissionCodes.posPaymentCard,
        PermissionCodes.posPaymentTransfer,
        PermissionCodes.posPaymentMultiple,
        PermissionCodes.salesCreate,
        PermissionCodes.salesReturnCreate,
      ]) {
        final p = await (db.select(db.permissions)
              ..where((x) => x.code.equals(code))
              ..limit(1))
            .getSingleOrNull();
        if (p != null) await db.addPermissionToRole(roleId, p.id);
      }
      userId = await db.createUser(
          username: username, password: 'bulk-pw-123', displayName: 'Bulk QA', roleId: roleId);
      await db.openShift(userId, 0);
    } else {
      userId = existing.first.data['id'] as int;
    }
    final wh = (await db.getDefaultWarehouse())!.id;
    final safe = (await db.getDefaultSafeByType('cash'))!.id;

    var ids = [
      for (final r in await db
          .customSelect("SELECT id FROM products WHERE code LIKE 'BLK-%' ORDER BY id")
          .get())
        r.data['id'] as int
    ];
    if (ids.length < products) {
      await db.transaction(() async {
        for (var i = ids.length; i < products; i++) {
          final id = await db.insertProduct(ProductsCompanion.insert(
            code: 'BLK-${i.toString().padLeft(5, '0')}',
            name: 'منتج حمل $i',
            salePrice: const Value(100.0),
            costPrice: const Value(60.0),
            trackInventory: const Value(true),
          ));
          await db.adjustStock(
              productId: id,
              warehouseId: wh,
              quantity: stock,
              type: 'in',
              unitCost: 60.0,
              notes: 'رصيد افتتاحي');
          ids.add(id);
        }
      });
    }
    return BulkWorld._(file, db, container,
        SalesTransactionOrchestrator(db, container.read(accountingServiceProvider)),
        userId, wh, safe, ids.take(products).toList());
  }

  Future<void> close() async {
    container.dispose();
    await db.close();
  }

  /// فاتورة كبيرة عبر المسار الحقيقي completeSalesTransaction (كاش، بلا ضريبة).
  Future<SaleResult> bigSale(int lines, {int start = 0}) {
    final items = [
      for (var i = 0; i < lines; i++)
        CartItemEntity(
          productId: productIds[(start + i) % productIds.length],
          productName: 'p$i',
          productCode: 'c$i',
          quantity: 1,
          unitPrice: 100,
        )
    ];
    final total = lines * 100.0;
    return sales.completeSalesTransaction(SaleRequest(
      items: items,
      warehouseId: warehouseId,
      userId: userId,
      paymentMethod: 'cash',
      paidAmount: total,
      cashAmount: total,
      taxEnabled: false,
      taxPercent: 14,
      cashSafeId: cashSafeId,
    ));
  }

  /// طلب «هاتف» صغير عبر ApiSalesHandler.postSale الحقيقي. يعيد (status, body).
  Future<({int status, String body})> phoneSale({int lines = 5}) async {
    final n = ++_seq;
    final items = [
      for (var i = 0; i < lines; i++)
        {
          'productId': productIds[i % productIds.length],
          'quantity': 1.0,
          'quantityInBase': 1.0,
          'unitPrice': 100.0,
          'total': 100.0,
        }
    ];
    final total = lines * 100.0;
    final payload = {
      'invoiceNumber': 'PH-$_tag-$n',
      'globalId': 'ph-$_tag-$n',
      'warehouseId': warehouseId,
      'userId': userId,
      'subtotal': total,
      'tax': 0,
      'discount': 0,
      'total': total,
      'paid': total,
      'paymentMethod': 'cash',
      'items': items,
    };
    final resp = await ApiSalesHandler(db, {}).postSale(shelf.Request(
      'POST',
      Uri.parse('http://localhost/api/sales'),
      body: jsonEncode(payload),
      headers: {'content-type': 'application/json'},
      context: {ApiUserCtx.userIdKey: userId},
    ));
    return (status: resp.statusCode, body: await resp.readAsString());
  }

  int get walBytes {
    final w = File('${file.path}-wal');
    try {
      return w.existsSync() ? w.lengthSync() : 0;
    } catch (_) {
      return -1;
    }
  }
}

class InvariantReport {
  InvariantReport(this.integrity, this.fkViolations, this.counts, this.violations);
  final String integrity;
  final int fkViolations;
  final Map<String, int> counts;
  final List<String> violations;
  bool get ok => violations.isEmpty;
  Map<String, Object?> toJson() => {
        'integrity_check': integrity,
        'foreign_key_violations': fkViolations,
        'counts': counts,
        'violations': violations,
      };
}

/// الثوابت 1–4 و5 (فرادة الأرقام) من القسم 4. يعمل على أي AppDatabase مفتوح.
Future<InvariantReport> checkInvariants(AppDatabase db) async {
  Future<int> n(String sql) async =>
      ((await db.customSelect(sql).getSingle()).data.values.first as num).toInt();
  final viol = <String>[];
  final counts = <String, int>{};

  final ic = await db.customSelect('PRAGMA integrity_check').get();
  final integrity = ic.map((r) => r.data.values.first.toString()).join(' | ');
  if (integrity != 'ok') viol.add('integrity_check=$integrity');
  final fk = await db.customSelect('PRAGMA foreign_key_check').get();
  if (fk.isNotEmpty) viol.add('foreign_key_check: ${fk.length} صفاً');

  Future<void> rule(String key, String sql, String text) async {
    final c = await n(sql);
    counts[key] = c;
    if (c != 0) viol.add('$text: $c');
  }

  counts['invoices'] = await n('SELECT COUNT(*) FROM sales_invoices WHERE is_deleted = 0');
  counts['invoice_items'] = await n('SELECT COUNT(*) FROM sales_invoice_items');
  await rule(
      'invoice_without_items',
      'SELECT COUNT(*) FROM sales_invoices si WHERE si.is_deleted = 0 AND NOT EXISTS '
          '(SELECT 1 FROM sales_invoice_items i WHERE i.invoice_id = si.id)',
      'فاتورة بلا سطور');
  await rule(
      'header_vs_items_mismatch',
      'SELECT COUNT(*) FROM sales_invoices si JOIN (SELECT invoice_id, SUM(total) t '
          'FROM sales_invoice_items GROUP BY invoice_id) x ON x.invoice_id = si.id '
          'WHERE si.is_deleted = 0 AND ABS(si.subtotal - x.t) > 0.01',
      'subtotal الرأس ≠ مجموع السطور');
  await rule(
      'invoice_je_not_exactly_one',
      "SELECT COUNT(*) FROM sales_invoices si WHERE si.is_deleted = 0 AND (SELECT COUNT(*) "
          "FROM journal_entries e WHERE e.reference_id = si.id AND e.is_deleted = 0 AND "
          "e.reference_type IN ('sale','sales_invoice')) <> 1",
      'فاتورة ليس لها قيد واحد بالضبط');
  await rule(
      'unbalanced_je',
      'SELECT COUNT(*) FROM (SELECT e.id FROM journal_entries e JOIN journal_entry_lines l '
          'ON l.entry_id = e.id WHERE e.is_deleted = 0 GROUP BY e.id '
          'HAVING ABS(SUM(l.debit) - SUM(l.credit)) > 0.005)',
      'قيد غير متوازن');
  await rule(
      'je_without_lines',
      'SELECT COUNT(*) FROM journal_entries e WHERE e.is_deleted = 0 AND NOT EXISTS '
          '(SELECT 1 FROM journal_entry_lines l WHERE l.entry_id = e.id)',
      'قيد بلا أسطر');
  await rule('failed_autoposts', 'SELECT COUNT(*) FROM failed_autoposts',
      'صفوف failed_autoposts');
  await rule(
      'stock_vs_movements',
      'SELECT COUNT(*) FROM products p WHERE ABS(p.current_stock - COALESCE((SELECT SUM(quantity) '
          'FROM stock_movements m WHERE m.product_id = p.id), 0)) > 0.0001',
      'products.current_stock ≠ مجموع stock_movements');
  await rule(
      'stock_vs_balances',
      'SELECT COUNT(*) FROM products p WHERE ABS(p.current_stock - COALESCE((SELECT SUM(quantity) '
          'FROM inventory_balances b WHERE b.product_id = p.id), 0)) > 0.0001',
      'products.current_stock ≠ مجموع inventory_balances');
  await rule(
      'invoice_without_stock_movement',
      "SELECT COUNT(*) FROM sales_invoices si WHERE si.is_deleted = 0 AND NOT EXISTS "
          "(SELECT 1 FROM stock_movements m WHERE m.reference_id = si.id AND "
          "m.reference_type IN ('sales_invoice','sale'))",
      'فاتورة بلا حركات مخزون');
  await rule(
      'dup_invoice_number',
      'SELECT COUNT(*) FROM (SELECT invoice_number FROM sales_invoices GROUP BY invoice_number '
          'HAVING COUNT(*) > 1)',
      'invoice_number مكرر');
  await rule(
      'dup_global_id',
      'SELECT COUNT(*) FROM (SELECT global_id FROM sales_invoices WHERE global_id IS NOT NULL '
          'GROUP BY global_id HAVING COUNT(*) > 1)',
      'global_id مكرر');
  return InvariantReport(integrity, fk.length, counts, viol);
}

/// يطبع جدولاً نصياً بسيطاً.
String table(List<List<String>> rows) {
  if (rows.isEmpty) return '';
  final w = List<int>.filled(rows.first.length, 0);
  for (final r in rows) {
    for (var i = 0; i < r.length; i++) {
      if (r[i].length > w[i]) w[i] = r[i].length;
    }
  }
  return [
    for (final r in rows) '| ${[for (var i = 0; i < r.length; i++) r[i].padRight(w[i])].join(' | ')} |'
  ].join('\n');
}
