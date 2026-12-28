// أداة الثوابت المالية (ت-1): الثابتان اللذان يلزمهما مصدران — C18 (فرعي ← رئيسي) وC24 (قبل الرفض ← بعده).
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'cert_db.dart';

const _documentTables = ['sales_invoices', 'purchase_invoices'];

/// مستندات القاعدة لمقارنة C18: لكل جدول قائمة `{gid, number, total, tax}`.
Future<Map<String, Object?>> exportDocuments(CertDb db) async => {
      for (final t in _documentTables)
        t: await db.select('SELECT id, global_id AS gid, invoice_number AS number, total, tax'
            ' FROM $t WHERE NOT is_deleted ORDER BY id'),
    };

/// C18: كل مستند على الفرعي صفٌّ واحد على الرئيسي بالإجمالي والضريبة نفسيهما.
/// المدخلان من [exportDocuments] (أو من JSON كتبته الأداة).
List<CertViolation> compareDevice(Map<String, Object?> main, Map<String, Object?> branch, {String device = 'branch'}) {
  final out = <CertViolation>[];
  void add(String part, String title, String table, Map<String, Object?> doc, [Map<String, Object?> extra = const {}]) =>
      out.add(CertViolation(part, title, {
        'k': '$device/$table/${doc['gid'] ?? 'id=${doc['id']}'}',
        'number': doc['number'],
        'total': doc['total'],
        'tax': doc['tax'],
        ...extra,
      }));

  for (final table in _documentTables) {
    final onMain = <Object?, List<Map<String, Object?>>>{};
    for (final d in _rows(main[table])) {
      onMain.putIfAbsent(d['gid'], () => []).add(d);
    }
    final seen = <Object?>{};
    for (final d in _rows(branch[table])) {
      final gid = d['gid'];
      if (gid == null || gid == '') {
        add('C18a', 'مستند على الفرعي بلا معرّف عالمي', table, d);
        continue;
      }
      if (!seen.add(gid)) {
        add('C18b', 'مستند مكرر على الفرعي', table, d);
        continue;
      }
      final matches = onMain[gid] ?? const [];
      if (matches.isEmpty) {
        add('C18c', 'مستند على الفرعي ليس على الرئيسي', table, d);
      } else if (matches.length > 1) {
        add('C18d', 'مستند الفرعي مكرر على الرئيسي', table, d, {'copies': matches.length});
      } else if (_differs(d['total'], matches.single['total']) || _differs(d['tax'], matches.single['tax'])) {
        add('C18e', 'إجمالي المستند أو ضريبته يختلف عن الرئيسي', table, d,
            {'main_total': matches.single['total'], 'main_tax': matches.single['tax']});
      }
    }
  }
  return out;
}

List<Map<String, Object?>> _rows(Object? v) {
  if (v is! List) throw const FormatException('ملف المقارنة بلا قسم documents: أعد تشغيل الأداة بـ--out');
  return [for (final r in v) (r as Map).cast<String, Object?>()];
}

bool _differs(Object? a, Object? b) => ((a as num) - (b as num)).abs() >= 0.0005;

/// الجداول التي لا يجوز لعملية مرفوضة أن تمسّها. خارجها عمداً: `sync_outbox` و`activity_logs`
/// (تسجيل الرفض نفسه) و`document_sequences` (رقم محجوز لا يُعاد).
const Map<String, String> kSnapshotTables = {
  'accounts': 'id, code, balance',
  'journal_entries': '*',
  'journal_entry_lines': '*',
  'safes': 'id, balance, linked_account_id, deleted_at',
  'safe_transactions': '*',
  'sales_invoices': '*',
  'sales_invoice_items': '*',
  'purchase_invoices': '*',
  'purchase_invoice_items': '*',
  'purchase_returns': '*',
  'payments': '*',
  'payment_allocations': '*',
  'products': 'id, current_stock, cost_price, sale_price, deleted_at',
  'inventory_balances': 'id, product_id, warehouse_id, quantity, reserved_quantity, average_cost',
  'stock_movements': '*',
  'parties': 'id, name, balance, account_id, deleted_at',
  'shifts': '*',
  'table_order_payments': '*',
};

/// بصمة كل جدول وعدد صفوفه.
Future<Map<String, Object?>> takeSnapshot(CertDb db) async {
  final out = <String, Object?>{};
  for (final MapEntry(key: table, value: columns) in kSnapshotTables.entries) {
    final rows = await db.select('SELECT $columns FROM $table ORDER BY id');
    final digest = sha256.convert(utf8.encode([
      for (final r in rows) jsonEncode([for (final k in r.keys.toList()..sort()) '$k=${r[k]}']),
    ].join('\n')));
    out[table] = {'rows': rows.length, 'digest': '$digest'};
  }
  return out;
}

/// C24: لا جدول تغيّر بين لقطتين.
List<CertViolation> compareSnapshots(Map<String, Object?> before, Map<String, Object?> after) => [
      for (final t in kSnapshotTables.keys)
        if (_digest(before, t) != _digest(after, t))
          CertViolation('C24a', 'عملية مرفوضة تركت أثراً', {
            'k': 'table=$t',
            'rows_before': (before[t]! as Map)['rows'],
            'rows_after': (after[t]! as Map)['rows'],
          }),
    ];

Object? _digest(Map<String, Object?> snapshot, String table) {
  final t = snapshot[table];
  if (t is! Map) throw FormatException('اللقطة بلا جدول $table: أعد أخذها بـ--snapshot');
  return t['digest'];
}
