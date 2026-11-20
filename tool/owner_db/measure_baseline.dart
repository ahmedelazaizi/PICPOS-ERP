// قياس ثوابت قاعدة المالك (قبل/بعد الترقية) — قراءة فقط، JSON قابل للمقارنة بـcompare_baselines.ps1.
//
//   $env:QA_SQLCIPHER_KEY = 'recovery:<رمز الاسترداد>'   # أو raw:<64 hex> أو pass:<عبارة> — لا يُطبع ولا يُكتب
//   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\owner_db\measure_baseline.ps1 `
//        -DbFile D:\qa\owner_db_copy\<stamp>\work\picpos_unified.db -OutFile D:\qa\owner_db_copy\<stamp>\measure\before.json -Label before
//
// ما تفعله: ترفض أي مسار خارج D:\qa\ أو داخل original\ ؛ تحسب SHA-256 للملف (و-wal) قبل وبعد؛ تنسخ db+wal+shm إلى مجلد
// مؤقت شقيق وتفتح **النسخة المؤقتة** فقط (فتح WAL ثم الإغلاق يدمجه في الملف، فلا يُمسّ ملف work)؛ PRAGMA key ثم فحص
// cipher_version ثم query_only=ON؛ وتحذف المؤقت. أسماء الجداول والأعمدة من lib/data/database/tables؛ كل عمود غائب
// (قاعدة أقدم) يُسجَّل «غائب» بدل أن يفشل. لا أسماء أطراف ولا قيم إعدادات في الناتج (بصمات فقط).
// ignore_for_file: avoid_print, avoid_dynamic_calls
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'owner_db_key.dart';

typedef RowSelect = Future<List<Map<String, Object?>>> Function(String sql);

const _toolVersion = 1;
const _mapCap = 20000;

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
String _sha(Object? v) => sha256.convert(utf8.encode(jsonEncode(v))).toString();

/// أعمدة الجمع لكل جدول (+ تجميع حسب عمود). مصدر الأسماء: lib/data/database/tables/*.dart.
const _aggregateSpecs = <String, ({List<String> sums, String? groupBy})>{
  'sales_invoices': (sums: ['total', 'paid'], groupBy: 'status'),
  'purchase_invoices': (sums: ['total', 'paid'], groupBy: 'status'),
  'sales_invoice_items': (sums: ['total', 'quantity'], groupBy: null),
  'purchase_invoice_items': (sums: ['total', 'quantity'], groupBy: null),
  'purchase_returns': (sums: ['total'], groupBy: null),
  'payments': (sums: ['amount'], groupBy: null),
  'payment_allocations': (sums: ['amount'], groupBy: null),
  'journal_entries': (sums: <String>[], groupBy: null),
  'journal_entry_lines': (sums: ['debit', 'credit'], groupBy: null),
  'safes': (sums: ['balance'], groupBy: 'safe_type'),
  'safe_transactions': (sums: ['amount', 'discount'], groupBy: 'transaction_type'),
  'parties': (sums: ['balance'], groupBy: null),
  'products': (sums: ['current_stock', 'cost_price', 'sale_price'], groupBy: null),
  'inventory_balances': (sums: ['quantity', 'reserved_quantity'], groupBy: null),
  'stock_movements': (sums: ['quantity'], groupBy: 'movement_type'),
  'shifts': (sums: ['opening_balance', 'expected_cash', 'actual_cash', 'variance'], groupBy: 'status'),
  'accounts': (sums: ['balance'], groupBy: null),
  'bookings': (sums: ['deposit_amount'], groupBy: 'status'),
  'users': (sums: <String>[], groupBy: null),
  'customer_advances': (sums: <String>[], groupBy: null),
};

/// بصمات الصفوف (I10): أعمدة ثابتة مرتّبة بـid. البادئة r: تعني ROUND(...,3). أعمدة التواريخ مستبعدة عمداً.
const _rowHashSpecs = <String, List<String>>{
  'journal_entries': ['id', 'entry_number', 'reference_type', 'reference_id', 'is_posted', 'is_deleted'],
  'journal_entry_lines': ['id', 'entry_id', 'account_id', 'r:debit', 'r:credit'],
  'sales_invoices': ['id', 'invoice_number', 'customer_id', 'r:total', 'r:paid', 'status', 'is_deleted'],
  'purchase_invoices': ['id', 'invoice_number', 'supplier_id', 'r:total', 'r:paid', 'status', 'is_deleted'],
  'parties': ['id', 'r:balance'],
  'safes': ['id', 'r:balance'],
  'stock_movements': ['id', 'product_id', 'warehouse_id', 'r:quantity', 'movement_type'],
  'bookings': ['id', 'status', 'r:deposit_amount', 'deposit_status'],
};

/// يجمع كل الثوابت عبر [select] (قراءة فقط). [warnings] تُملأ بما تعذّر قياسه.
Future<Map<String, Object?>> collectBaseline(RowSelect select, {List<String>? warnings}) async {
  final warn = warnings ?? <String>[];
  Future<List<Map<String, Object?>>?> tryQ(String sql, [String? what]) async {
    try {
      return await select(sql);
    } catch (e) {
      warn.add('${what ?? sql}: ${e.toString().split('\n').first}');
      return null;
    }
  }

  // ───── المخطط ─────
  final master = await select(
      "SELECT type, name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type, name");
  final tableNames = [for (final r in master) if (r['type'] == 'table') '${r['name']}'];
  final cols = <String, List<String>>{};
  for (final t in tableNames) {
    cols[t] = [for (final r in await select('PRAGMA table_info("$t")')) '${r['name']}'];
  }
  bool has(String t, String c) => cols[t]?.contains(c) ?? false;
  String live(String t, String a) {
    final p = [
      if (has(t, 'deleted_at')) '$a.deleted_at IS NULL',
      if (has(t, 'is_deleted')) '$a.is_deleted = 0',
    ];
    return p.isEmpty ? '' : p.join(' AND ');
  }

  final tables = <String, Object?>{};
  for (final t in tableNames) {
    final r = await tryQ(
        has(t, 'id') ? 'SELECT count(*) AS n, max(id) AS m FROM "$t"' : 'SELECT count(*) AS n, NULL AS m FROM "$t"',
        'count $t');
    tables[t] = {
      'count': r == null ? null : _i(r.first['n']),
      'maxId': r?.first['m'],
      'columns': cols[t],
    };
  }
  final schema = {
    'tables': tables,
    'indexes': [for (final r in master) if (r['type'] == 'index') '${r['name']}'],
    'triggers': [for (final r in master) if (r['type'] == 'trigger') '${r['name']}'],
    'views': [for (final r in master) if (r['type'] == 'view') '${r['name']}'],
  };

  // ───── PRAGMAs ─────
  final uv = _i((await select('PRAGMA user_version')).first.values.first);
  final integ = [for (final r in await select('PRAGMA integrity_check')) '${r.values.first}'];
  final fkRows = await select('PRAGMA foreign_key_check');
  final fkBy = <String, int>{};
  for (final r in fkRows) {
    final k = '${r['table']}->${r['parent']}';
    fkBy[k] = (fkBy[k] ?? 0) + 1;
  }
  final cic = await tryQ('PRAGMA cipher_integrity_check', 'cipher_integrity_check');
  final pragmas = {
    'user_version': uv,
    'schemaVersion': uv,
    'integrity_check': integ.length > 20 ? integ.sublist(0, 20) : integ,
    'integrity_ok': integ.length == 1 && integ.first == 'ok',
    'foreign_key_check': {'total': fkRows.length, 'byTableParent': fkBy},
    'cipher_integrity_check_rows': cic?.length,
  };

  // ───── مجاميع الجداول (الفواتير/الأصناف/الأطراف/الورديات/...) ─────
  final aggregates = <String, Object?>{};
  for (final e in _aggregateSpecs.entries) {
    final t = e.key;
    if (!cols.containsKey(t)) {
      aggregates[t] = {'absent': true};
      continue;
    }
    final sums = [for (final c in e.value.sums) if (has(t, c)) c];
    final missing = [for (final c in e.value.sums) if (!has(t, c)) c];
    final lw = live(t, 't');
    final sel = StringBuffer(
        "count(*) AS n, ${lw.isEmpty ? 'count(*)' : 'sum(CASE WHEN $lw THEN 1 ELSE 0 END)'} AS l");
    for (final c in sums) {
      sel.write(', ROUND(COALESCE(SUM(t.$c),0),3) AS s_$c');
    }
    final r = await tryQ('SELECT $sel FROM "$t" t', 'aggregate $t');
    if (r == null) continue;
    final row = r.first;
    final entry = <String, Object?>{
      'total': _i(row['n']),
      'live': _i(row['l']),
      'sums': {for (final c in sums) c: _d(row['s_$c'])},
      if (missing.isNotEmpty) 'missingColumns': missing,
    };
    final g = e.value.groupBy;
    if (g != null && has(t, g)) {
      final gs = StringBuffer('t.$g AS g, count(*) AS n');
      for (final c in sums) {
        gs.write(', ROUND(COALESCE(SUM(t.$c),0),3) AS s_$c');
      }
      final gr = await tryQ('SELECT $gs FROM "$t" t GROUP BY t.$g ORDER BY t.$g', 'group $t.$g');
      if (gr != null) {
        entry['groups'] = {
          for (final x in gr)
            '${x['g']}': {'count': _i(x['n']), 'sums': {for (final c in sums) c: _d(x['s_$c'])}},
        };
      }
    }
    aggregates[t] = entry;
  }

  // ───── القيود ─────
  final journal = <String, Object?>{};
  if (cols.containsKey('journal_entries') && cols.containsKey('journal_entry_lines')) {
    final liveE = [for (final p in [live('journal_entries', 'e')]) if (p.isNotEmpty) p].followedBy([
      if (has('journal_entries', 'is_posted')) 'e.is_posted = 1',
    ]).join(' AND ');
    final w = liveE.isEmpty ? '1=1' : liveE;
    final totals = await tryQ(
        'SELECT count(*) AS n, ROUND(COALESCE(SUM(l.debit),0),3) AS dr, ROUND(COALESCE(SUM(l.credit),0),3) AS cr '
        'FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id WHERE $w',
        'journal totals');
    if (totals != null) {
      journal['postedLiveLines'] = _i(totals.first['n']);
      journal['debitSum'] = _d(totals.first['dr']);
      journal['creditSum'] = _d(totals.first['cr']);
      journal['debitMinusCredit'] = double.parse((_d(totals.first['dr']) - _d(totals.first['cr'])).toStringAsFixed(3));
    }
    final allLines = await tryQ(
        'SELECT ROUND(COALESCE(SUM(debit),0),3) AS dr, ROUND(COALESCE(SUM(credit),0),3) AS cr FROM journal_entry_lines',
        'journal all lines');
    if (allLines != null) {
      journal['allLinesDebitSum'] = _d(allLines.first['dr']);
      journal['allLinesCreditSum'] = _d(allLines.first['cr']);
    }
    final unb = await tryQ(
        'SELECT e.id AS id FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id = e.id '
        '${live('journal_entries', 'e').isEmpty ? '' : 'WHERE ${live('journal_entries', 'e')}'} '
        'GROUP BY e.id HAVING ABS(SUM(l.debit) - SUM(l.credit)) > 0.005 ORDER BY e.id',
        'unbalanced entries');
    if (unb != null) {
      journal['unbalancedEntries'] = unb.length;
      journal['unbalancedEntryIds'] = [for (final r in unb.take(50)) _i(r['id'])];
    }
    final orph = await tryQ(
        'SELECT count(*) AS n FROM journal_entry_lines WHERE entry_id NOT IN (SELECT id FROM journal_entries) '
        '${cols.containsKey('accounts') ? 'OR account_id NOT IN (SELECT id FROM accounts)' : ''}',
        'orphan lines');
    if (orph != null) journal['orphanLines'] = _i(orph.first['n']);
  } else {
    journal['absent'] = true;
  }

  // ───── ميزان المراجعة (I4) ─────
  final trial = <String, Object?>{};
  if (cols.containsKey('accounts') && cols.containsKey('journal_entry_lines') && cols.containsKey('journal_entries')) {
    final lw = [
      if (live('journal_entries', 'e').isNotEmpty) live('journal_entries', 'e'),
      if (has('journal_entries', 'is_posted')) 'e.is_posted = 1',
    ].join(' AND ');
    final r = await tryQ(
        'SELECT a.id AS id, ${has('accounts', 'code') ? 'a.code' : 'NULL'} AS code, '
        'ROUND(COALESCE(SUM(CASE WHEN e.id IS NOT NULL THEN l.debit ELSE 0 END),0),3) AS dr, '
        'ROUND(COALESCE(SUM(CASE WHEN e.id IS NOT NULL THEN l.credit ELSE 0 END),0),3) AS cr, '
        '${has('accounts', 'balance') ? 'ROUND(a.balance,3)' : 'NULL'} AS cached '
        'FROM accounts a LEFT JOIN journal_entry_lines l ON l.account_id = a.id '
        'LEFT JOIN journal_entries e ON e.id = l.entry_id${lw.isEmpty ? '' : ' AND $lw'} '
        'GROUP BY a.id ORDER BY a.id',
        'trial balance');
    if (r != null) {
      for (final x in r) {
        trial['${x['id']}'] = {'code': x['code'], 'dr': _d(x['dr']), 'cr': _d(x['cr']), 'cached': x['cached'] == null ? null : _d(x['cached'])};
      }
    }
  }

  // ───── أرصدة فردية: الخزن/الأطراف + المخزون ─────
  Map<String, Object?> capMap(String name, Map<String, Object?> m) =>
      m.length <= _mapCap ? {'entries': m.length, 'hash': _sha(m), 'values': m} : {'entries': m.length, 'hash': _sha(m)};
  final entities = <String, Object?>{};
  if (has('safes', 'balance')) {
    final lw = live('safes', 's');
    final r = await tryQ('SELECT s.id AS id, ROUND(s.balance,3) AS b FROM safes s ${lw.isEmpty ? '' : 'WHERE $lw'} ORDER BY s.id', 'safes');
    if (r != null) entities['safes'] = capMap('safes', {for (final x in r) '${x['id']}': _d(x['b'])});
  }
  if (has('parties', 'balance')) {
    final lw = live('parties', 'p');
    final r = await tryQ('SELECT p.id AS id, ROUND(p.balance,3) AS b FROM parties p ${lw.isEmpty ? '' : 'WHERE $lw'} ORDER BY p.id', 'parties');
    if (r != null) entities['parties'] = capMap('parties', {for (final x in r) '${x['id']}': _d(x['b'])});
    if (has('parties', 'is_customer') && has('parties', 'is_supplier')) {
      final s = await tryQ(
          'SELECT ROUND(COALESCE(SUM(CASE WHEN is_customer=1 THEN balance END),0),3) AS c, '
          'ROUND(COALESCE(SUM(CASE WHEN is_supplier=1 THEN balance END),0),3) AS s, '
          'sum(is_customer) AS nc, sum(is_supplier) AS ns FROM parties ${lw.isEmpty ? '' : 'p WHERE $lw'}',
          'parties by role');
      if (s != null) {
        entities['partyTotals'] = {
          'customersBalance': _d(s.first['c']), 'suppliersBalance': _d(s.first['s']),
          'customers': _i(s.first['nc']), 'suppliers': _i(s.first['ns']),
        };
      }
    }
  }
  if (cols.containsKey('safe_transactions') && has('safe_transactions', 'safe_id') && has('safe_transactions', 'balance_after')) {
    final r = await tryQ(
        'SELECT safe_id AS sid, ROUND(balance_after,3) AS b FROM safe_transactions '
        'WHERE id IN (SELECT MAX(id) FROM safe_transactions GROUP BY safe_id) ORDER BY safe_id',
        'last safe balance_after');
    if (r != null) entities['safeLastBalanceAfter'] = capMap('x', {for (final x in r) '${x['sid']}': _d(x['b'])});
  }
  // المخزون: القيمة = مجموع (المخزون × سعر التكلفة) — products.costPrice هو مصدر التقييم (inventory_tables.dart).
  final inventory = <String, Object?>{};
  if (has('products', 'current_stock')) {
    final lw = live('products', 'p');
    final r = await tryQ(
        'SELECT count(*) AS n, ROUND(COALESCE(SUM(p.current_stock),0),3) AS q'
        '${has('products', 'cost_price') ? ', ROUND(COALESCE(SUM(p.current_stock * p.cost_price),0),3) AS v' : ''} '
        'FROM products p ${lw.isEmpty ? '' : 'WHERE $lw'}',
        'inventory valuation');
    if (r != null) {
      inventory['liveProducts'] = _i(r.first['n']);
      inventory['stockSum'] = _d(r.first['q']);
      if (has('products', 'cost_price')) inventory['valueAtCost'] = _d(r.first['v']);
    }
    if (cols.containsKey('inventory_balances')) {
      final m = await tryQ(
          'SELECT count(*) AS n FROM (SELECT p.id FROM products p LEFT JOIN inventory_balances b ON b.product_id = p.id '
          'GROUP BY p.id HAVING ABS(p.current_stock - COALESCE(SUM(b.quantity),0)) > 0.005)',
          'stock vs balances');
      if (m != null) inventory['stockVsBalancesMismatch'] = _i(m.first['n']);
    }
  }
  if (cols.containsKey('inventory_balances') && has('inventory_balances', 'quantity')) {
    final r = await tryQ(
        'SELECT product_id AS p, warehouse_id AS w, ROUND(quantity,3) AS q FROM inventory_balances ORDER BY 1,2',
        'inventory_balances');
    if (r != null) inventory['balancesByProductWarehouse'] = capMap('b', {for (final x in r) '${x['p']}|${x['w']}': _d(x['q'])});
  }
  if (cols.containsKey('stock_movements') && has('stock_movements', 'quantity')) {
    final lw = live('stock_movements', 'm');
    final r = await tryQ(
        'SELECT m.product_id AS p, m.warehouse_id AS w, ROUND(SUM(m.quantity),3) AS q FROM stock_movements m '
        '${lw.isEmpty ? '' : 'WHERE $lw'} GROUP BY 1,2 ORDER BY 1,2',
        'stock_movements');
    if (r != null) inventory['movementsByProductWarehouse'] = capMap('m', {for (final x in r) '${x['p']}|${x['w']}': _d(x['q'])});
  }
  entities['inventory'] = inventory;

  // ───── تكرارات أرقام الفواتير ─────
  final duplicates = <String, Object?>{};
  for (final t in const ['sales_invoices', 'purchase_invoices']) {
    if (!has(t, 'invoice_number')) continue;
    final r = await tryQ(
        'SELECT count(*) AS n FROM (SELECT invoice_number FROM $t GROUP BY invoice_number HAVING count(*) > 1)', 'dup $t');
    if (r != null) duplicates[t] = _i(r.first['n']);
  }

  // ───── global_id ─────
  final globalIds = <String, Object?>{};
  for (final t in tableNames) {
    if (!has(t, 'global_id')) continue;
    final n = await tryQ('SELECT sum(CASE WHEN global_id IS NULL THEN 1 ELSE 0 END) AS nl FROM "$t"', 'global_id null $t');
    final d = await tryQ(
        'SELECT count(*) AS n FROM (SELECT global_id FROM "$t" WHERE global_id IS NOT NULL GROUP BY global_id HAVING count(*) > 1)',
        'global_id dup $t');
    globalIds[t] = {'nullCount': _i(n?.first['nl']), 'dupCount': _i(d?.first['n'])};
  }

  // ───── بصمات الصفوف (I10) + بصمة integrity_hash ─────
  final rowHashes = <String, Object?>{};
  for (final e in _rowHashSpecs.entries) {
    final t = e.key;
    if (!cols.containsKey(t)) continue;
    final present = [
      for (final c in e.value)
        if (has(t, c.startsWith('r:') ? c.substring(2) : c)) c,
    ];
    if (!present.contains('id')) continue;
    final exprs = [for (final c in present) c.startsWith('r:') ? 'ROUND(${c.substring(2)},3)' : c];
    final r = await tryQ('SELECT ${exprs.join(', ')} FROM "$t" ORDER BY id', 'rowhash $t');
    if (r == null) continue;
    final rows = [for (final x in r) x.values.toList()];
    rowHashes[t] = {'cols': present, 'rows': rows.length, 'hash': _sha(rows)};
  }
  final integrityHashes = <String, Object?>{};
  if (has('sales_invoices', 'integrity_hash')) {
    final r = await tryQ('SELECT id, integrity_hash FROM sales_invoices ORDER BY id', 'integrity_hash');
    if (r != null) {
      integrityHashes['sales_invoices'] = {
        'rows': r.length,
        'nonNull': r.where((x) => x['integrity_hash'] != null).length,
        'hash': _sha([for (final x in r) [x['id'], x['integrity_hash']]]),
      };
    }
  }

  // ───── settings (بصمات القيم فقط) + sqlite_sequence ─────
  final settings = <String, Object?>{};
  if (has('settings', 'key') && has('settings', 'value')) {
    final r = await tryQ('SELECT key AS k, value AS v FROM settings ORDER BY key', 'settings');
    if (r != null) {
      for (final x in r) {
        settings['${x['k']}'] = _sha('${x['v']}').substring(0, 16);
      }
    }
  }
  final seqRows = await tryQ('SELECT name, seq FROM sqlite_sequence ORDER BY name', 'sqlite_sequence');
  final sequences = {for (final x in seqRows ?? const <Map<String, Object?>>[]) '${x['name']}': _i(x['seq'])};

  return {
    'pragmas': pragmas,
    'schema': schema,
    'aggregates': aggregates,
    'journal': journal,
    'trialBalance': trial,
    'entities': entities,
    'duplicates': duplicates,
    'globalIds': globalIds,
    'rowHashes': rowHashes,
    'integrityHashes': integrityHashes,
    'settings': settings,
    'sqliteSequence': sequences,
  };
}

Object? _sortKeys(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return {for (final k in keys) k: _sortKeys(v[k])};
  }
  if (v is List) return [for (final x in v) _sortKeys(x)];
  return v;
}

String _fileSha(File f) => sha256.convert(f.readAsBytesSync()).toString();

/// نقطة الدخول: `--db <ملف> --out <json> [--label ...] [--verify-only] [--force]`. المفتاح من QA_SQLCIPHER_KEY.
/// رموز الخروج: 0 نجاح، 1 استعمال، 2 مفتاح/محرّك، 3 ملف/مسار، 4 تغيّر الملف الأصل أثناء القياس.
Future<int> runCli(List<String> args, Map<String, String> env, {DateTime? now}) async {
  String? opt(String n) {
    final i = args.indexOf(n);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final dbPath = opt('--db');
  final outPath = opt('--out');
  final verifyOnly = args.contains('--verify-only');
  if (dbPath == null || (outPath == null && !verifyOnly)) {
    stderr.writeln('usage: --db <work\\picpos_unified.db> --out <baseline.json> [--label before|after] [--verify-only] [--force]  (QA_SQLCIPHER_KEY مطلوب)');
    return 1;
  }
  Directory? tmp;
  try {
    final db = File(dbPath);
    requireLabPath(db);
    if (!db.existsSync()) throw OwnerDbException('ملف القاعدة غير موجود: $dbPath', code: 3);
    File? out;
    if (outPath != null) {
      out = File(outPath);
      requireLabPath(out);
      if (out.existsSync() && !args.contains('--force')) {
        throw OwnerDbException('الناتج موجود (لا كتابة فوقه دون --force): $outPath', code: 3);
      }
    }
    final candidates = await resolveKeyCandidates(env['QA_SQLCIPHER_KEY'], db);

    final wal = File('$dbPath-wal');
    final shm = File('$dbPath-shm');
    final shaBefore = {'db': _fileSha(db), if (wal.existsSync()) 'wal': _fileSha(wal)};
    // نسخة مؤقتة شقيقة لمجلد work (لا داخله): فتح WAL ثم الإغلاق يدمجه في الملف، فلا نلمس work.
    final parent = db.absolute.parent.parent.path;
    tmp = Directory('$parent${Platform.pathSeparator}.measure_tmp_${DateTime.now().microsecondsSinceEpoch}')
      ..createSync(recursive: true);
    final copy = File('${tmp.path}${Platform.pathSeparator}${db.uri.pathSegments.last}');
    db.copySync(copy.path);
    if (wal.existsSync()) wal.copySync('${copy.path}-wal');
    if (shm.existsSync()) shm.copySync('${copy.path}-shm');

    final opened = await openOwnerDb(copy, candidates);
    try {
      if (verifyOnly) {
        print('KEY OK: source=${opened.key.kind}'
            '${opened.key.fingerprint == null ? '' : ' fingerprint=${opened.key.fingerprint}'} '
            'cipher_version=${opened.cipherVersion} user_version=${opened.userVersion}');
        return 0;
      }
      final warnings = <String>[];
      final data = await collectBaseline(opened.select, warnings: warnings);
      final shaAfter = {'db': _fileSha(db), if (wal.existsSync()) 'wal': _fileSha(wal)};
      final unchanged = shaBefore.length == shaAfter.length &&
          shaBefore.entries.every((e) => shaAfter[e.key] == e.value);
      final result = {
        'meta': {
          'tool': 'tool/owner_db/measure_baseline.dart',
          'toolVersion': _toolVersion,
          'label': opt('--label') ?? '',
          'measuredAtUtc': (now ?? DateTime.now()).toUtc().toIso8601String(),
          'dbFile': db.uri.pathSegments.last,
          'cipherVersion': opened.cipherVersion,
          'keySource': opened.key.kind,
          'keyFingerprint': opened.key.fingerprint,
          'walIncluded': wal.existsSync(),
          'sourceSha256Before': shaBefore,
          'sourceSha256After': shaAfter,
          'sourceUnchanged': unchanged,
          'warnings': warnings,
        },
        ...data,
      };
      out!.parent.createSync(recursive: true);
      out.writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(_sortKeys(result))}\n', encoding: utf8);
      final p = data['pragmas']! as Map;
      print('BASELINE OK: ${out.path}');
      print('  user_version=${p['user_version']} integrity_ok=${p['integrity_ok']} '
          'fk_violations=${(p['foreign_key_check']! as Map)['total']} warnings=${warnings.length}');
      if (!unchanged) {
        stderr.writeln('الملف الأصل تغيّر أثناء القياس (SHA-256 قبل != بعد).');
        return 4;
      }
      return 0;
    } finally {
      await opened.close();
    }
  } on OwnerDbException catch (e) {
    stderr.writeln('رُفض التشغيل: ${e.message}');
    return e.code;
  } on FileSystemException catch (e) {
    stderr.writeln('ملف: ${e.message} ${e.path ?? ''}');
    return 3;
  } finally {
    if (tmp != null) {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    }
  }
}

Future<void> main(List<String> args) async {
  exitCode = await runCli(args, Platform.environment);
}
