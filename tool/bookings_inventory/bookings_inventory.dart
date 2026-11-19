// أداة جرد وتصدير الحجوزات والعرابين المحتجزة (S1) — قراءةٌ فقط.
//
// تأخذ **نسخةً** من ملف قاعدة SQLCipher (لا تفتح الأصل)، وتتأكد من المفتاح و
// `cipher_version` قبل أي قراءة، وتفتح النسخة بـ`PRAGMA query_only=ON`، ثم تكتب
// في `<out>\bookings_archive_<التاريخ>\` ملفات CSV (UTF-8 مع BOM) و`summary.md`.
// لا تُعدّل أي بيانات، وتسجّل بصمة SHA-256 للأصل قبل التشغيل وبعده.
//
//   $env:QA_SQLCIPHER_KEY = 'raw:<64 hex>'   # أو 'pass:<عبارة المرور>' (لا يُطبع أبداً)
//   powershell -File tool\bookings_inventory\run_bookings_inventory.ps1 -Db <picpos.db> -Out <مجلد>
//
// الأعمدة والجداول من lib/data/database/tables: booking_tables.dart،
// restaurant_tables.dart (table_reservations)، treasury_settings_tables.dart
// (safe_transactions)، accounting_tables.dart، sales_purchase_tables.dart.
// ignore_for_file: avoid_print, avoid_dynamic_calls  (setup يستلم Database من sqlite3 بلا استيراده)
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';

/// مفتاح غائب/غير صالح/لا يفتح الملف، أو محرّك غير SQLCipher. رسالتها بلا المفتاح.
class InventoryKeyException implements Exception {
  const InventoryKeyException(this.message);
  final String message;
  @override
  String toString() => 'InventoryKeyException: $message';
}

typedef RowSelect = Future<List<Map<String, Object?>>> Function(String sql);

/// `PRAGMA cipher_version` الفارغ يعني أن المحرّك المحمَّل sqlite عادية فكان
/// `PRAGMA key` تجاهُلاً صامتاً — يُرفض قبل أي قراءة (نمط bulk_support.dart).
void requireCipherVersion(String? v) {
  if (v == null || v.trim().isEmpty) {
    throw const InventoryKeyException(
        'cipher_version فارغ: المحرّك المحمَّل ليس SQLCipher (شغّل عبر tool/qa/with_sqlcipher.ps1)');
  }
}

/// حرفية `PRAGMA key` من قيمة QA_SQLCIPHER_KEY: `raw:<64 hex>` أو `pass:<نص>`.
String keyLiteral(String? value) {
  final v = value?.trim() ?? '';
  if (v.isEmpty) {
    throw const InventoryKeyException('QA_SQLCIPHER_KEY غير مضبوط: لا فتح بلا مفتاح');
  }
  if (v.startsWith('raw:')) {
    final hex = v.substring(4);
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(hex)) {
      throw const InventoryKeyException('المفتاح الخام يجب أن يكون raw: متبوعاً بـ64 خانة hex');
    }
    return "\"x'$hex'\"";
  }
  if (v.startsWith('pass:') && v.length > 5) {
    return "'${v.substring(5).replaceAll("'", "''")}'";
  }
  throw const InventoryKeyException('صيغة المفتاح غير مدعومة: raw:<64 hex> أو pass:<عبارة>');
}

class _Opener extends QueryExecutorUser {
  int version = 0;
  @override
  int get schemaVersion => version;
  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}

/// اتصال الأداة بالنسخة: للقراءة فقط (`query_only=ON`).
class InventoryDb {
  InventoryDb._(this.exec);
  final QueryExecutor exec;

  Future<List<Map<String, Object?>>> select(String sql) async =>
      [for (final r in await exec.runSelect(sql, const [])) Map<String, Object?>.from(r)];

  Future<void> close() => exec.close();
}

/// يفتح [dbCopy] (نسخةٌ لا الأصل) بالمفتاح: `PRAGMA key` ثم فحص `cipher_version`
/// ثم قراءة `sqlite_master` (تفشل بمفتاح خاطئ أو بملف نصٍّ صريح) ثم `query_only=ON`.
/// [cipherVersionOverride] للاختبار فقط (يحاكي محرّكاً بلا SQLCipher).
Future<InventoryDb> openInventoryDatabase(
  File dbCopy,
  String? keyEnv, {
  String? cipherVersionOverride,
}) async {
  final literal = keyLiteral(keyEnv);
  final user = _Opener();
  final exec = NativeDatabase(dbCopy, setup: (dynamic raw) {
    raw.execute('PRAGMA key = $literal;');
    final r = raw.select('PRAGMA cipher_version;');
    final probed = r.isEmpty ? '' : (r.first.values.first?.toString() ?? '');
    requireCipherVersion(cipherVersionOverride ?? probed);
    try {
      raw.select('SELECT count(*) FROM sqlite_master;');
    } catch (_) {
      throw const InventoryKeyException(
          'المفتاح لا يفتح الملف (مفتاح خاطئ، أو الملف غير مشفَّر، أو ليس قاعدة بيانات)');
    }
    raw.execute('PRAGMA query_only = ON;');
    user.version = (raw.select('PRAGMA user_version;').first.values.first as num).toInt();
  });
  try {
    await exec.ensureOpen(user);
  } catch (_) {
    try {
      await exec.close();
    } catch (_) {}
    rethrow;
  }
  return InventoryDb._(exec);
}

// ───────────────────────────── CSV ─────────────────────────────

String csvField(Object? v) {
  if (v == null) return '';
  final s = '$v';
  return s.contains(RegExp(r'[",\r\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
}

String csvText(List<String> header, Iterable<List<Object?>> rows) {
  final b = StringBuffer()..write('${header.map(csvField).join(',')}\r\n');
  for (final r in rows) {
    b.write('${r.map(csvField).join(',')}\r\n');
  }
  return b.toString();
}

// ───────────────────────────── الجرد ─────────────────────────────

/// التواريخ أعداد صحيحة (ثوانٍ منذ epoch، UTC) في SQLite؛ تُكتب ISO-8601 بـZ.
String ts(String col) =>
    "CASE WHEN typeof($col)='integer' THEN strftime('%Y-%m-%dT%H:%M:%SZ', $col, 'unixepoch') ELSE $col END";

final _dateCol = RegExp(r'(_at|_time)$');
final _depositDesc = RegExp(r'^عربون حجز #(\d+)(?:\s|$)');

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
String _m(double v) => v.toStringAsFixed(2);

class _Table {
  _Table(this.name, this.cols);
  final String name;
  final List<String> cols; // فارغ = الجدول غير موجود
  bool get exists => cols.isNotEmpty;
  bool has(String c) => cols.contains(c);
}

class InventoryData {
  InventoryData(this.csvFiles, this._summary);
  final Map<String, String> csvFiles; // الاسم → نص CSV (بلا BOM)
  final String Function(String before, String after) _summary;
  String summaryMd({required String before, required String after}) => _summary(before, after);
}

/// يقرأ كل شيء عبر [select] (قراءة فقط) ويبني نصوص الملفات والملخص.
Future<InventoryData> collectInventory(RowSelect select, {required DateTime now}) async {
  final meta = <String, _Table>{};
  Future<_Table> table(String n) async => meta[n] ??= _Table(
      n, [for (final r in await select('PRAGMA table_info($n)')) '${r['name']}']);
  for (final n in [
    'bookings', 'booking_services', 'booking_resources', 'booking_reminders',
    'table_reservations', 'restaurant_tables', 'parties', 'products',
    'safe_transactions', 'accounts', 'journal_entries', 'journal_entry_lines',
    'sales_invoices',
  ]) {
    await table(n);
  }
  String live(String t, String alias) {
    final m = meta[t]!;
    return [
      if (m.has('deleted_at')) '$alias.deleted_at IS NULL',
      if (m.has('is_deleted')) '$alias.is_deleted = 0',
    ].join(' AND ');
  }

  // ── الملفات الخام: كل أعمدة الجدول + أعمدة الأسماء المربوطة ──
  final files = <String, String>{};
  final counts = <String, List<int>>{}; // جدول → [الكل، غير المحذوف]
  Future<void> raw(String t, List<List<String>> extras, List<String> joins) async {
    final m = meta[t]!;
    if (!m.exists) {
      files['$t.csv'] = csvText(['table_missing'], [[t]]);
      counts[t] = [0, 0];
      return;
    }
    final sel = [
      for (final c in m.cols) _dateCol.hasMatch(c) ? '${ts('t.$c')} AS $c' : 't.$c AS $c',
      for (final e in extras) '${e[1]} AS ${e[0]}',
    ];
    final rows = await select('SELECT ${sel.join(', ')} FROM $t t ${joins.join(' ')} ORDER BY t.id');
    final head = [for (final c in m.cols) c, for (final e in extras) e[0]];
    files['$t.csv'] =
        csvText(head, [for (final r in rows) [for (final h in head) r[h]]]);
    final liveW = live(t, 't');
    final c = await select(
        'SELECT count(*) AS n, ${liveW.isEmpty ? 'count(*)' : 'sum(CASE WHEN $liveW THEN 1 ELSE 0 END)'} AS l FROM $t t');
    counts[t] = [_i(c.first['n']), _i(c.first['l'])];
  }

  final bk = meta['bookings']!;
  final bookingsJoins = <String>[
    if (meta['parties']!.exists && bk.has('party_id')) 'LEFT JOIN parties p ON p.id = t.party_id',
    if (meta['booking_services']!.exists) 'LEFT JOIN booking_services s ON s.id = t.service_id',
    if (meta['booking_resources']!.exists) 'LEFT JOIN booking_resources r ON r.id = t.resource_id',
  ];
  final hasP = bookingsJoins.any((j) => j.contains(' p '));
  final hasS = bookingsJoins.any((j) => j.contains(' s '));
  final hasR = bookingsJoins.any((j) => j.contains(' r '));
  await raw('bookings', [
    ['party_name', hasP ? 'p.name' : 'NULL'],
    ['party_phone', hasP ? 'p.phone' : 'NULL'],
    ['service_name', hasS ? 's.name' : 'NULL'],
    ['resource_name', hasR ? 'r.name' : 'NULL'],
  ], bookingsJoins);
  final bs = meta['booking_services']!;
  await raw('booking_services', [
    ['product_name', bs.has('product_id') && meta['products']!.exists ? 'pr.name' : 'NULL'],
  ], [if (bs.has('product_id') && meta['products']!.exists) 'LEFT JOIN products pr ON pr.id = t.product_id']);
  await raw('booking_resources', const [], const []);
  final canRem = bk.exists && meta['booking_reminders']!.has('booking_id');
  await raw('booking_reminders', [
    ['customer_name', canRem ? 'b.customer_name' : 'NULL'],
    ['customer_phone', canRem ? 'b.customer_phone' : 'NULL'],
    ['service_name', canRem && meta['booking_services']!.exists ? 'sv.name' : 'NULL'],
  ], [
    if (canRem) 'LEFT JOIN bookings b ON b.id = t.booking_id',
    if (canRem && meta['booking_services']!.exists) 'LEFT JOIN booking_services sv ON sv.id = b.service_id',
  ]);
  final tr = meta['table_reservations']!;
  final trParty = tr.has('party_id') && meta['parties']!.exists; // party_id من v196
  await raw('table_reservations', [
    ['table_name', meta['restaurant_tables']!.exists ? 'rt.name' : 'NULL'],
    ['party_name', trParty ? 'pp.name' : 'NULL'],
  ], [
    if (meta['restaurant_tables']!.exists) 'LEFT JOIN restaurant_tables rt ON rt.id = t.table_id',
    if (trParty) 'LEFT JOIN parties pp ON pp.id = t.party_id',
  ]);

  if (meta['restaurant_tables']!.exists) {
    final lw = live('restaurant_tables', 't');
    final c = await select(
        'SELECT count(*) AS n, ${lw.isEmpty ? 'count(*)' : 'sum(CASE WHEN $lw THEN 1 ELSE 0 END)'} AS l FROM restaurant_tables t');
    counts['restaurant_tables'] = [_i(c.first['n']), _i(c.first['l'])];
  }

  // ── held_deposits ──
  final held = <Map<String, Object?>>[];
  final vouchers = <Map<String, Object?>>[];
  if (bk.exists) {
    held.addAll(await select('''
SELECT b.id AS booking_id, b.global_id AS global_id, b.party_id AS party_id,
  COALESCE(${hasP ? 'p.name' : 'NULL'}, b.customer_name) AS customer_name,
  COALESCE(${hasP ? 'p.phone' : 'NULL'}, b.customer_phone) AS customer_phone,
  b.deposit_amount AS amount, b.status AS booking_status,
  ${ts('b.starts_at')} AS starts_at, b.deposit_status AS deposit_status
FROM bookings b ${hasP ? 'LEFT JOIN parties p ON p.id = b.party_id' : ''}
WHERE b.deposit_amount > 0 AND b.deposit_status = 'held' AND b.invoice_id IS NULL
  ${bk.has('deleted_at') ? 'AND b.deleted_at IS NULL' : ''}
ORDER BY b.id'''));
  }
  final st = meta['safe_transactions']!;
  if (st.exists) {
    vouchers.addAll(await select('''
SELECT id, voucher_number, party_id, amount, description FROM safe_transactions s
WHERE category = 'booking_deposit' ${st.has('deleted_at') ? 'AND deleted_at IS NULL' : ''} ORDER BY id'''));
  }
  final heldRows = <List<Object?>>[];
  var heldTotal = 0.0;
  for (final h in held) {
    final id = _i(h['booking_id']);
    final amount = _d(h['amount']);
    heldTotal += amount;
    final byDesc = [
      for (final v in vouchers)
        if (_depositDesc.firstMatch('${v['description'] ?? ''}')?.group(1) == '$id') v,
    ];
    final strict = [
      for (final v in byDesc)
        if ('${v['party_id']}' == '${h['party_id']}' && (_d(v['amount']) - amount).abs() < 0.005) v,
    ];
    Map<String, Object?>? pick;
    String match;
    String note;
    if (strict.length == 1) {
      match = 'دقيقة';
      pick = strict.single;
      note = '';
    } else {
      match = 'ملتبسة';
      if (byDesc.isEmpty) {
        final guess = [
          for (final v in vouchers)
            if (h['party_id'] != null &&
                '${v['party_id']}' == '${h['party_id']}' &&
                (_d(v['amount']) - amount).abs() < 0.005)
              '${v['voucher_number']}',
        ];
        note = 'لا سند وصفه «عربون حجز #$id»'
            '${guess.isEmpty ? '' : '؛ مرشَّح بالعميل والمبلغ: ${guess.join(' | ')}'}';
      } else if (byDesc.length > 1 && strict.length != 1) {
        note = 'أكثر من سند يطابق الوصف: ${byDesc.map((v) => v['voucher_number']).join(' | ')}';
      } else {
        note = 'سند بالوصف لكن العميل أو المبلغ يختلف: ${byDesc.single['voucher_number']}';
      }
    }
    heldRows.add([
      h['booking_id'], h['global_id'], h['party_id'], h['customer_name'], h['customer_phone'],
      h['amount'], h['booking_status'], h['starts_at'], h['deposit_status'],
      pick?['voucher_number'], pick?['id'], pick?['amount'], match, note,
    ]);
  }
  files['held_deposits.csv'] = csvText([
    'booking_id', 'global_id', 'party_id', 'customer_name', 'customer_phone', 'amount',
    'booking_status', 'starts_at', 'deposit_status', 'voucher_number', 'voucher_id',
    'voucher_amount', 'match', 'match_note',
  ], heldRows);

  // ── حساب 2134: رصيد القيود وسطوره ──
  final ac = meta['accounts']!;
  final je = meta['journal_entries']!;
  final jl = meta['journal_entry_lines']!;
  var accountFound = false;
  var ledger = 0.0;
  var storedBalance = 0.0;
  final ledgerRows = <List<Object?>>[];
  if (ac.exists && je.exists && jl.exists) {
    final a = await select(
        "SELECT id, balance FROM accounts a WHERE code = '2134' ${ac.has('deleted_at') ? 'AND deleted_at IS NULL' : ''}");
    accountFound = a.isNotEmpty;
    for (final r in a) {
      storedBalance += _d(r['balance']);
    }
    if (accountFound) {
      final ids = a.map((r) => _i(r['id'])).join(',');
      final jw = [
        if (je.has('is_posted')) 'e.is_posted = 1',
        live('journal_entries', 'e'),
      ].where((x) => x.isNotEmpty).join(' AND ');
      final lines = await select('''
SELECT e.entry_number AS entry_number, ${ts('e.entry_date')} AS entry_date, e.description AS description,
  e.reference_type AS reference_type, e.reference_id AS reference_id, l.debit AS debit, l.credit AS credit
FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id
WHERE l.account_id IN ($ids) ${jw.isEmpty ? '' : 'AND $jw'} ORDER BY e.entry_date, e.id, l.id''');
      for (final l in lines) {
        ledger += _d(l['credit']) - _d(l['debit']);
        ledgerRows.add([
          l['entry_number'], l['entry_date'], l['description'], l['reference_type'],
          l['reference_id'], l['debit'], l['credit'], _m(ledger),
        ]);
      }
    }
  }
  files['reconciliation_2134.csv'] = csvText(
      ['entry_number', 'entry_date', 'description', 'reference_type', 'reference_id', 'debit', 'credit', 'running_credit_balance'],
      ledgerRows);

  // ── فرق كشف العميل و parties.balance (للعملاء أصحاب عرابين محتجزة) ──
  final nowS = now.toUtc().millisecondsSinceEpoch ~/ 1000;
  final perParty = <int, List<Object?>>{};
  if (meta['parties']!.exists) {
    final heldBy = <int, double>{};
    for (final h in held) {
      if (h['party_id'] != null) {
        heldBy[_i(h['party_id'])] = (heldBy[_i(h['party_id'])] ?? 0) + _d(h['amount']);
      }
    }
    for (final e in heldBy.entries) {
      final p = (await select('SELECT name, balance FROM parties WHERE id = ${e.key}')).firstOrNull;
      final rec = vouchers
          .where((v) => '${v['party_id']}' == '${e.key}')
          .fold<double>(0, (s, v) => s + _d(v['amount']));
      var applied = 0.0;
      if (bk.exists) {
        final r = await select('SELECT COALESCE(SUM(deposit_amount),0) AS s FROM bookings '
            "WHERE party_id = ${e.key} AND deposit_amount > 0 AND invoice_id IS NOT NULL "
            "${bk.has('deleted_at') ? 'AND deleted_at IS NULL' : ''}");
        applied = _d(r.first['s']);
      }
      perParty[e.key] = [e.key, p?['name'], _d(p?['balance']), rec, applied, e.value];
    }
  }

  // ── مقاطع الملخص ──
  Future<List<Map<String, Object?>>> q(String sql) => select(sql);
  final future = bk.exists
      ? await q('SELECT b.id AS id, b.customer_name AS customer_name, ${ts('b.starts_at')} AS starts_at, '
          'b.status AS status, b.deposit_amount AS deposit_amount FROM bookings b '
          "WHERE b.starts_at > $nowS AND b.status <> 'cancelled' "
          "${bk.has('deleted_at') ? 'AND b.deleted_at IS NULL' : ''} ORDER BY b.starts_at")
      : <Map<String, Object?>>[];
  final reserved = meta['restaurant_tables']!.exists
      ? await q("SELECT t.id AS id, t.name AS name FROM restaurant_tables t WHERE t.status = 'reserved' "
          "${live('restaurant_tables', 't').isEmpty ? '' : 'AND ${live('restaurant_tables', 't')}'} ORDER BY t.id")
      : <Map<String, Object?>>[];
  final pendingRes = tr.exists
      ? await q("SELECT count(*) AS n FROM table_reservations t WHERE t.status IN ('pending','confirmed') "
          "${live('table_reservations', 't').isEmpty ? '' : 'AND ${live('table_reservations', 't')}'}")
      : <Map<String, Object?>>[{'n': 0}];
  final si = meta['sales_invoices']!;
  final booked = si.exists
      ? await q("SELECT i.id AS id, i.invoice_number AS invoice_number, i.customer_id AS customer_id, i.total AS total, "
          "i.paid AS paid FROM sales_invoices i WHERE i.status = 'booked' "
          "${live('sales_invoices', 'i').isEmpty ? '' : 'AND ${live('sales_invoices', 'i')}'} ORDER BY i.id")
      : <Map<String, Object?>>[];

  String summary(String before, String after) {
    String esc(Object? v) => '${v ?? ''}'.replaceAll('|', '\\|').replaceAll(RegExp(r'[\r\n]+'), ' ');
    final b = StringBuffer()
      ..writeln('# جرد الحجوزات والعرابين المحتجزة')
      ..writeln()
      ..writeln('- وقت الجرد (UTC): ${now.toUtc().toIso8601String()}')
      ..writeln('- الأداة للقراءة فقط: تعمل على نسخة من الملف، و`query_only=ON`.')
      ..writeln('- كل التواريخ في الملفات UTC بصيغة ISO-8601 (Z).')
      ..writeln()
      ..writeln('## أعداد الصفوف')
      ..writeln()
      ..writeln('| الجدول | كل الصفوف | غير المحذوفة |')
      ..writeln('|---|---|---|');
    for (final t in ['bookings', 'booking_services', 'booking_resources', 'booking_reminders', 'table_reservations', 'restaurant_tables']) {
      final c = counts[t] ?? const [0, 0];
      b.writeln('| $t | ${c[0]} | ${c[1]} |${meta[t]!.exists ? '' : ' (الجدول غير موجود)'}');
    }
    final diff = (accountFound ? ledger : 0) - heldTotal;
    b
      ..writeln()
      ..writeln('## العرابين المحتجزة مقابل الحساب 2134')
      ..writeln()
      ..writeln('- العرابين المحتجزة (عدد): ${held.length}')
      ..writeln('- مجموع العرابين المحتجزة: ${_m(heldTotal)}')
      ..writeln(accountFound
          ? '- رصيد الحساب 2134 من القيود: ${_m(ledger)}'
          : '- رصيد الحساب 2134 من القيود: غير متاح (الحساب 2134 غير موجود)')
      ..writeln('- الفرق (2134 − المحتجزة): ${_m(diff)}')
      ..writeln('- عمود accounts.balance للحساب 2134 (للمقارنة فقط): ${_m(storedBalance)}')
      ..writeln('- مطابقة السند: دقيقة ${heldRows.where((r) => r[12] == 'دقيقة').length}، ملتبسة ${heldRows.where((r) => r[12] == 'ملتبسة').length}')
      ..writeln(diff.abs() < 0.005
          ? '- الفرق صفر.'
          : '- **الفرق غير صفر**: راجع `reconciliation_2134.csv` (كل سطور 2134 بترتيب التاريخ) و`held_deposits.csv`؛ '
              'الحساب 2134 قد يحمل أيضاً دفعات مقدمة ليست عرابين حجز.')
      ..writeln()
      ..writeln('## فرق كشف العميل و`parties.balance`')
      ..writeln()
      ..writeln('سند العربون يُنشأ بـ`skipPartyBalance: true`، فالكشف يُظهر الدائن مبكراً ولا يتحرك `parties.balance` '
          'حتى تطبيق العربون على فاتورة. المتوقع لكل عميل: (الكشف − parties.balance) = −(العرابين المحتجزة). '
          'الأداة لا تُعيد حساب الكشف (منطق التطبيق)، وهذه القيمة مشتقة من الجداول.')
      ..writeln()
      ..writeln('| party_id | العميل | parties.balance | مجموع سندات العربون | المطبَّق على فواتير | المحتجز | الفرق المتوقع (الكشف − الرصيد) |')
      ..writeln('|---|---|---|---|---|---|---|');
    for (final r in perParty.values) {
      b.writeln('| ${r[0]} | ${esc(r[1])} | ${_m(_d(r[2]))} | ${_m(_d(r[3]))} | ${_m(_d(r[4]))} | ${_m(_d(r[5]))} | ${_m(-_d(r[5]))} |');
    }
    if (perParty.isEmpty) b.writeln('| — | لا عملاء بعرابين محتجزة | | | | | |');
    b
      ..writeln()
      ..writeln('## حجوزات المواعيد')
      ..writeln()
      ..writeln('- الحجوزات المستقبلية غير الملغاة: ${future.length}');
    for (final r in future) {
      b.writeln('  - #${r['id']} ${esc(r['customer_name'])} — ${r['starts_at']} — ${r['status']} — عربون ${_m(_d(r['deposit_amount']))}');
    }
    b
      ..writeln()
      ..writeln('## الطاولات والفواتير')
      ..writeln()
      ..writeln('- الطاولات بحالة reserved: ${reserved.length}');
    for (final r in reserved) {
      b.writeln('  - #${r['id']} ${esc(r['name'])}');
    }
    b
      ..writeln('- حجوزات الطاولات المعلّقة أو المؤكدة (pending/confirmed): ${_i(pendingRes.first['n'])}')
      ..writeln("- فواتير status='booked': ${booked.length}");
    for (final r in booked) {
      b.writeln('  - #${r['id']} ${esc(r['invoice_number'])} — عميل ${r['customer_id'] ?? '—'} — الإجمالي ${_m(_d(r['total']))} — المدفوع ${_m(_d(r['paid']))}');
    }
    b
      ..writeln()
      ..writeln('## بصمة ملف القاعدة (الأصل)')
      ..writeln()
      ..writeln('- بصمة SHA-256 قبل التشغيل: $before')
      ..writeln('- بصمة SHA-256 بعد التشغيل: $after')
      ..writeln(before == after ? '- لم يتغير الملف.' : '- **تحذير: البصمتان مختلفتان** (قاعدة حية تُكتب أثناء الجرد؟ أعد على نسخة مجمَّدة).');
    return b.toString();
  }

  return InventoryData(files, summary);
}

// ───────────────────────────── التشغيل ─────────────────────────────

/// SHA-256 للملف (ومعه `-wal` إن وُجد) كسطر واحد يصلح للمقارنة.
String fileFingerprint(File db) {
  String one(File f) => f.existsSync() ? sha256.convert(f.readAsBytesSync()).toString() : '';
  final wal = File('${db.path}-wal');
  final w = one(wal);
  return w.isEmpty ? one(db) : '${one(db)} (+wal $w)';
}

class InventoryReport {
  InventoryReport(this.archiveDir, this.files);
  final Directory archiveDir;
  final List<String> files;
}

String _two(int n) => n.toString().padLeft(2, '0');

/// يشغّل الجرد. يرمي [InventoryKeyException] قبل أي قراءة أو كتابة إن غاب المفتاح.
Future<InventoryReport> runBookingsInventory({
  required File source,
  required Directory outRoot,
  required String? keyEnv,
  DateTime? now,
  String? stamp,
  String? cipherVersionOverride,
}) async {
  keyLiteral(keyEnv); // يرفض قبل لمس أي ملف
  if (!source.existsSync()) {
    throw FileSystemException('ملف القاعدة غير موجود', source.path);
  }
  final when = now ?? DateTime.now();
  final before = fileFingerprint(source);
  final work = Directory.systemTemp.createTempSync('bookings_inventory_');
  InventoryData data;
  try {
    final copy = File('${work.path}${Platform.pathSeparator}work.db');
    source.copySync(copy.path);
    for (final s in ['-wal', '-shm']) {
      final f = File('${source.path}$s');
      if (f.existsSync()) f.copySync('${copy.path}$s');
    }
    final db = await openInventoryDatabase(copy, keyEnv, cipherVersionOverride: cipherVersionOverride);
    try {
      data = await collectInventory(db.select, now: when);
    } finally {
      await db.close();
    }
  } finally {
    try {
      work.deleteSync(recursive: true);
    } catch (_) {}
  }
  final after = fileFingerprint(source);

  final day = stamp ?? '${when.year}${_two(when.month)}${_two(when.day)}';
  var dir = Directory('${outRoot.path}${Platform.pathSeparator}bookings_archive_$day');
  for (var n = 2; dir.existsSync(); n++) {
    dir = Directory('${outRoot.path}${Platform.pathSeparator}bookings_archive_${day}_$n');
  }
  dir.createSync(recursive: true);
  const bom = [0xEF, 0xBB, 0xBF];
  for (final e in data.csvFiles.entries) {
    File('${dir.path}${Platform.pathSeparator}${e.key}')
        .writeAsBytesSync([...bom, ...utf8.encode(e.value)]);
  }
  File('${dir.path}${Platform.pathSeparator}summary.md')
      .writeAsStringSync(data.summaryMd(before: before, after: after), encoding: utf8);
  return InventoryReport(dir, [...data.csvFiles.keys, 'summary.md']);
}

/// نقطة الدخول: `--db <ملف> --out <مجلد> [--stamp yyyyMMdd]`، والمفتاح من
/// `QA_SQLCIPHER_KEY`. رموز الخروج: 0 نجاح، 1 استعمال/خطأ، 2 مفتاح/محرّك، 3 الملف.
Future<int> runCli(List<String> args, Map<String, String> env, {DateTime? now}) async {
  String? opt(String n) {
    final i = args.indexOf(n);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final db = opt('--db');
  final out = opt('--out');
  if (db == null || out == null) {
    stderr.writeln('usage: --db <picpos.db> --out <مجلد النسخ الاحتياطي> [--stamp yyyyMMdd]  (QA_SQLCIPHER_KEY مطلوب)');
    return 1;
  }
  try {
    final r = await runBookingsInventory(
      source: File(db),
      outRoot: Directory(out),
      keyEnv: env['QA_SQLCIPHER_KEY'],
      now: now,
      stamp: opt('--stamp'),
    );
    print('الأرشيف: ${r.archiveDir.path}');
    for (final f in r.files) {
      print('  $f');
    }
    return 0;
  } on InventoryKeyException catch (e) {
    stderr.writeln('رُفض التشغيل: ${e.message}');
    return 2;
  } on FileSystemException catch (e) {
    stderr.writeln('ملف القاعدة: ${e.message} ${e.path ?? ''}');
    return 3;
  }
}

Future<void> main(List<String> args) async {
  exitCode = await runCli(args, Platform.environment);
}
