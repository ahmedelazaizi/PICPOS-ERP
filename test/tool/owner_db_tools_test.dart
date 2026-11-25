// اختبار أدوات tool/owner_db (قياس ثوابت قاعدة المالك) على **المخطط الحقيقي** AppDatabase (v200):
//  1) collectBaseline يعمل بلا تحذيرات «عمود/جدول غائب» على المخطط الكامل (مطابقة الأسماء للكود).
//  2) (اختياري) يبني قواعد تجريبية مشفَّرة SQLCipher تحت D:\qa فقط لاختبار السكربتات:
//       before / after_ok (فروق مسموحة) / after_bad (فروق مرفوضة)، مع keyinfo.json وغلاف استرداد حقيقي،
//       ويكتب secrets.txt (مفتاح تجريبي عشوائي لهذا الـfixture فقط).
//     يُفعَّل بمتغير OWNER_DB_FIXTURE_OUT (مثل D:\qa\owner_db_test\fixture)؛ يحتاج SQLCipher الحقيقي:
//       $env:OWNER_DB_FIXTURE_OUT='D:\qa\owner_db_test\fixture'
//       & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 flutter test test/tool/owner_db_tools_test.dart --no-pub
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/db_key_recovery.dart';
import 'package:picpos_erp/services/db_key_types.dart';
import 'package:picpos_erp/services/db_keyinfo_file.dart';

import '../../tool/owner_db/measure_baseline.dart';
import '../helpers/sqlcipher_real.dart';

/// يُدخل صفاً بتعبئة كل عمود NOT NULL بلا افتراضي بقيمة مناسبة لنوعه (المخطط الحقيقي بلا حفظ يدوي لكل عمود).
Future<void> ins(AppDatabase db, String table, Map<String, Object?> v) async {
  final info = await db.customSelect('PRAGMA table_info("$table")').get();
  final row = Map<String, Object?>.from(v);
  for (final c in info) {
    final name = '${c.data['name']}';
    if (row.containsKey(name)) continue;
    final notNull = c.data['notnull'] == 1;
    final hasDefault = c.data['dflt_value'] != null;
    final pk = (c.data['pk'] as int?) != 0;
    if (!notNull || hasDefault || pk) continue;
    final type = '${c.data['type']}'.toUpperCase();
    row[name] = type.contains('INT') || type.contains('BOOL') || type.contains('DATE') || type.contains('REAL')
        ? 0
        : 'x';
  }
  final cols = row.keys.toList();
  await db.customInsert(
    'INSERT INTO "$table" (${cols.map((c) => '"$c"').join(',')}) VALUES (${List.filled(cols.length, '?').join(',')})',
    variables: [for (final c in cols) _var(row[c])],
  );
}

Variable _var(Object? v) => v == null
    ? const Variable<Object>(null)
    : v is int
        ? Variable<int>(v)
        : v is double
            ? Variable<double>(v)
            : Variable<String>('$v');

Future<void> seed(AppDatabase db) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');
  await ins(db, 'accounts', {'id': 9101, 'code': '9101', 'name': 'اختبار مدين', 'balance': 150.0});
  await ins(db, 'accounts', {'id': 9102, 'code': '9102', 'name': 'اختبار دائن', 'balance': -150.0});
  await ins(db, 'parties', {'id': 9101, 'name': 'عميل اختبار', 'is_customer': 1, 'is_supplier': 0, 'balance': 100.0, 'global_id': 'p-1'});
  await ins(db, 'parties', {'id': 9102, 'name': 'مورد اختبار', 'is_customer': 0, 'is_supplier': 1, 'balance': -40.0, 'global_id': 'p-2'});
  await ins(db, 'safes', {'id': 9101, 'name': 'خزنة اختبار', 'balance': 500.5, 'global_id': 's-1'});
  await ins(db, 'products', {'id': 9101, 'code': 'T1', 'name': 'صنف 1', 'current_stock': 10.0, 'cost_price': 2.5, 'sale_price': 4.0, 'global_id': 'pr-1'});
  await ins(db, 'products', {'id': 9102, 'code': 'T2', 'name': 'صنف 2', 'current_stock': 4.0, 'cost_price': 10.0, 'sale_price': 15.0, 'global_id': 'pr-2'});
  await ins(db, 'inventory_balances', {'product_id': 9101, 'warehouse_id': 1, 'quantity': 10.0});
  await ins(db, 'inventory_balances', {'product_id': 9102, 'warehouse_id': 1, 'quantity': 4.0});
  await ins(db, 'stock_movements', {'product_id': 9101, 'warehouse_id': 1, 'movement_type': 'purchase', 'quantity': 10.0, 'balance_after': 10.0, 'global_id': 'sm-1'});
  await ins(db, 'journal_entries', {'id': 9101, 'entry_number': 'JE-T1', 'is_posted': 1, 'is_deleted': 0, 'global_id': 'je-1'});
  await ins(db, 'journal_entries', {'id': 9102, 'entry_number': 'JE-T2', 'is_posted': 1, 'is_deleted': 0, 'global_id': 'je-2'});
  await ins(db, 'journal_entry_lines', {'entry_id': 9101, 'account_id': 9101, 'debit': 150.0, 'credit': 0.0});
  await ins(db, 'journal_entry_lines', {'entry_id': 9101, 'account_id': 9102, 'debit': 0.0, 'credit': 150.0});
  await ins(db, 'journal_entry_lines', {'entry_id': 9102, 'account_id': 9101, 'debit': 20.25, 'credit': 0.0});
  await ins(db, 'journal_entry_lines', {'entry_id': 9102, 'account_id': 9102, 'debit': 0.0, 'credit': 20.25});
  await ins(db, 'sales_invoices', {'id': 9101, 'invoice_number': 'T-1', 'customer_id': 9101, 'total': 100.0, 'paid': 40.0, 'status': 'completed', 'global_id': 'si-1', 'integrity_hash': 'abc123'});
  await ins(db, 'sales_invoices', {'id': 9102, 'invoice_number': 'T-2', 'customer_id': 9101, 'total': 60.0, 'paid': 60.0, 'status': 'completed', 'global_id': 'si-2'});
  await ins(db, 'sales_invoice_items', {'invoice_id': 9101, 'product_id': 9101, 'quantity': 2.0, 'total': 100.0});
  await ins(db, 'purchase_invoices', {'id': 9101, 'invoice_number': 'P-1', 'supplier_id': 9102, 'total': 40.0, 'paid': 0.0, 'status': 'completed', 'global_id': 'pi-1'});
  await ins(db, 'safe_transactions', {'safe_id': 9101, 'transaction_type': 'receipt', 'category': 'sales', 'amount': 40.0, 'balance_after': 540.5, 'voucher_number': 'RV-T1', 'global_id': 'st-1'});
  await ins(db, 'safe_transactions', {'safe_id': 9101, 'transaction_type': 'payment', 'category': 'purchase', 'amount': 5.0, 'balance_after': 500.5, 'voucher_number': 'PV-T1', 'global_id': 'st-2'});
  await ins(db, 'shifts', {'id': 9101, 'user_id': 1, 'status': 'closed', 'opening_balance': 100.0, 'global_id': 'sh-1'});
  await ins(db, 'settings', {'key': 'qa_fixture_marker', 'value': 'v1'});
}

Future<void> exportEncrypted(AppDatabase db, File out, String keyHex, int userVersion) async {
  if (out.existsSync()) out.deleteSync();
  await db.customStatement("ATTACH DATABASE '${out.path.replaceAll("'", "''")}' AS enc KEY \"x'$keyHex'\"");
  await db.customStatement("SELECT sqlcipher_export('enc')");
  await db.customStatement('PRAGMA enc.user_version = $userVersion');
  await db.customStatement('DETACH DATABASE enc');
}

void main() {
  test('collectBaseline على مخطط AppDatabase الكامل: لا جدول/عمود غائب ولا تحذير', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    await seed(db);
    final warnings = <String>[];
    final data = await collectBaseline(
      (sql) async => [for (final r in await db.customSelect(sql).get()) r.data],
      warnings: warnings,
    );
    expect(warnings, isEmpty, reason: warnings.join('\n'));
    final pragmas = data['pragmas']! as Map;
    expect(pragmas['user_version'], db.schemaVersion);
    expect(pragmas['integrity_ok'], isTrue);
    final agg = data['aggregates']! as Map;
    for (final t in [
      'sales_invoices', 'purchase_invoices', 'sales_invoice_items', 'purchase_invoice_items', 'purchase_returns',
      'payments', 'journal_entries', 'journal_entry_lines', 'safes', 'safe_transactions', 'parties', 'products',
      'inventory_balances', 'stock_movements', 'shifts', 'accounts',
    ]) {
      expect((agg[t] as Map).containsKey('absent'), isFalse, reason: 'جدول غائب: $t');
      expect((agg[t] as Map).containsKey('missingColumns'), isFalse, reason: '$t أعمدة غائبة: ${(agg[t] as Map)['missingColumns']}');
    }
    // 201: جداول الحجوزات لا توجد على قاعدة جديدة (§7)؛ الأداة تتسامح مع غيابها.
    expect((agg['bookings'] as Map).containsKey('absent'), isTrue,
        reason: 'bookings يغيب عن قاعدة 201 الجديدة');
    expect((agg['sales_invoices'] as Map)['total'], 2);
    expect(((agg['sales_invoices'] as Map)['sums'] as Map)['total'], 160.0);
    final j = data['journal']! as Map;
    expect(j['debitSum'], 170.25);
    expect(j['creditSum'], 170.25);
    expect(j['unbalancedEntries'], 0);
    expect((data['entities']! as Map)['inventory'], containsPair('valueAtCost', 65.0));
    final rh = data['rowHashes']! as Map;
    for (final t in ['journal_entries', 'journal_entry_lines', 'sales_invoices', 'purchase_invoices', 'parties', 'safes', 'stock_movements']) {
      expect(rh.containsKey(t), isTrue, reason: 'بصمة صفوف غائبة: $t');
      expect(((rh[t] as Map)['cols'] as List).length, greaterThanOrEqualTo(2), reason: t);
    }
    expect(data['settings'], contains('qa_fixture_marker'));
  });

  test('يبني قواعد تجريبية مشفَّرة (before/after_ok/after_bad) تحت OWNER_DB_FIXTURE_OUT', () async {
    final outRoot = Platform.environment['OWNER_DB_FIXTURE_OUT'];
    if (outRoot == null || outRoot.isEmpty) {
      markTestSkipped('OWNER_DB_FIXTURE_OUT غير مضبوط');
      return;
    }
    expect(outRoot.toLowerCase().startsWith(r'd:\qa\'), isTrue, reason: 'الـfixture تحت D:\\qa\\ فقط');
    if (!await requireSqlCipher()) return;

    final key = DbKey.raw(bytesToHex(List<int>.generate(32, (i) => (i * 37 + 11) % 256)));
    // رمز استرداد تجريبي (يُولَّد عشوائياً لهذا الـfixture فقط).
    final code = RecoveryCode.generate();
    final env = await RecoveryEnvelope.wrap(key.value, code);

    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    await seed(db);

    Future<void> emit(String name, int uv) async {
      final dir = Directory('$outRoot${Platform.pathSeparator}$name')..createSync(recursive: true);
      final f = File('${dir.path}${Platform.pathSeparator}picpos_unified.db');
      await exportEncrypted(db, f, key.value, uv);
      await KeyInfoFile.write(
        f,
        KeyInfo(kind: DbKeyKind.rawV2, fingerprint: key.fingerprint, createdAt: '2026-10-01T00:00:00', recoveryEnvelope: env),
      );
      expect(looksPlain(f), isFalse, reason: '$name يجب أن يكون مشفَّراً');
    }

    await emit('before', 200);
    // فروق مسموحة (ما تفعله الترقية 200 -> 201): جدول وعمود وفهرس وإعداد جديدة فقط.
    await db.customStatement('CREATE TABLE customer_advances_fixture (id INTEGER PRIMARY KEY, amount REAL)');
    await db.customStatement('ALTER TABLE parties ADD COLUMN fixture_new_col TEXT');
    await db.customStatement('CREATE INDEX idx_fixture_new ON safes(name)');
    await ins(db, 'settings', {'key': 'retired_tables_pending_drop', 'value': 'x'});
    await emit('after_ok', 201);
    // فروق مرفوضة: رصيد طرف وسطر قيد وحذف حركة مخزون وفاتورة.
    await db.customStatement('UPDATE parties SET balance = balance + 7 WHERE id = 9101');
    await db.customStatement('DELETE FROM journal_entry_lines WHERE entry_id = 9102 AND account_id = 9102');
    await db.customStatement('UPDATE sales_invoices SET total = 61 WHERE id = 9102');
    await emit('after_bad', 201);

    File('$outRoot${Platform.pathSeparator}secrets.txt').writeAsStringSync(
      'FIXTURE-ONLY test secrets (random, not the owner\'s)\nraw:${key.value}\nrecovery:$code\n',
    );
  });
}
