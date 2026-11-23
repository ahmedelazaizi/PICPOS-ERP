// أداة قياس مؤقتة (DEFECT-106): تفصيل INV-11 على قاعدة اصطناعية محفوظة (SYNTH_KEEP=1 → INV11_DIR).
// تشغيل: INV11_DIR=<dir> ثم run_full_gate.ps1 -Target tool/synthetic_db/inv11_probe_test.dart
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'sd_invariants.dart';
import '../../test/helpers/sqlcipher_real.dart';

void main() {
  test('inv11 probe', () async {
    if (!await requireSqlCipher()) return;
    final dir = Platform.environment['INV11_DIR'];
    if (dir == null) return;
    final secure = jsonDecode(File(p.join(dir, 'support', 'secure_storage.json')).readAsStringSync()) as Map;
    final dbFile = Directory(dir).listSync().whereType<File>().firstWhere((f) => f.path.endsWith('.db'));
    final key = secure['db_key_v2__${p.basename(dbFile.path)}'] as String;
    final copy = File('${dbFile.path}.probe_tmp')..writeAsBytesSync(dbFile.readAsBytesSync());
    final db = openEncrypted(copy.path, key);
    try {
      void rows(String title, String sql) {
        print('--- $title');
        for (final r in db.select(sql)) {
          print(r.entries.map((e) => '${e.key}=${e.value}').join(' | '));
        }
      }

      final rawCond = "p.product_type='raw_material' AND p.track_inventory=1 AND p.deleted_at IS NULL";
      rows('type totals', "SELECT product_type, count(*) n, ROUND(SUM(current_stock*cost_price),3) v FROM products WHERE deleted_at IS NULL AND track_inventory=1 GROUP BY product_type");
      rows('GL 1131 by reference_type', '''SELECT e.reference_type rt, count(*) n, ROUND(SUM(l.debit-l.credit),3) net FROM journal_entry_lines l
        JOIN journal_entries e ON e.id=l.entry_id JOIN accounts a ON a.id=l.account_id
        WHERE e.is_deleted=0 AND e.deleted_at IS NULL AND a.code='1131' GROUP BY e.reference_type ORDER BY 1''');
      rows('raw movements by reference_type/movement_type', '''SELECT m.reference_type rt, m.movement_type mt, count(*) n, ROUND(SUM(m.quantity),3) q, ROUND(SUM(m.quantity*m.unit_cost),3) v
        FROM stock_movements m JOIN products p ON p.id=m.product_id WHERE m.deleted_at IS NULL AND $rawCond GROUP BY 1,2 ORDER BY 1,2''');
      rows('raw products with stock!=0 or movements: value vs movement-value', '''SELECT p.id, p.code, p.current_stock cs, p.cost_price cp, ROUND(p.current_stock*p.cost_price,3) v,
        ROUND((SELECT SUM(m.quantity*m.unit_cost) FROM stock_movements m WHERE m.product_id=p.id AND m.deleted_at IS NULL),3) mv,
        (SELECT count(*) FROM stock_movements m WHERE m.product_id=p.id AND m.deleted_at IS NULL) nm
        FROM products p WHERE $rawCond AND (p.current_stock<0 OR ABS(p.current_stock*p.cost_price - COALESCE((SELECT SUM(m.quantity*m.unit_cost) FROM stock_movements m WHERE m.product_id=p.id AND m.deleted_at IS NULL),0))>0.01)
        ORDER BY ABS(p.current_stock*p.cost_price - COALESCE((SELECT SUM(m.quantity*m.unit_cost) FROM stock_movements m WHERE m.product_id=p.id AND m.deleted_at IS NULL),0)) DESC LIMIT 25''');
      rows('suspect movements', '''SELECT m.id mid, p.code, p.product_type pt, m.movement_type mt, m.quantity q, m.unit_cost uc, p.cost_price cp, m.reference_type rt, m.reference_id rid,
        datetime(m.created_at,'unixepoch') dt, strftime('%w',m.created_at,'unixepoch') wd, m.notes FROM stock_movements m JOIN products p ON p.id=m.product_id
        WHERE m.deleted_at IS NULL AND $rawCond AND m.movement_type IN ('return','audit_surplus')''');
      rows('entries for suspect movements (any ref type, same ref id)', '''SELECT e.id eid, e.reference_type ert, e.reference_id erid, datetime(e.entry_date,'unixepoch') ed, a.code ac, l.debit d, l.credit c, e.description
        FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id JOIN accounts a ON a.id=l.account_id
        WHERE e.is_deleted=0 AND e.deleted_at IS NULL AND (e.reference_type, e.reference_id) IN
          (SELECT CASE m.reference_type WHEN 'sales_return' THEN 'sales_return' ELSE m.reference_type END, m.reference_id FROM stock_movements m JOIN products p ON p.id=m.product_id
           WHERE m.deleted_at IS NULL AND $rawCond AND m.movement_type IN ('return','audit_surplus'))
        ORDER BY e.id, l.id''');
      rows('audit entries', '''SELECT e.id eid, e.reference_type rt, e.reference_id rid, datetime(e.entry_date,'unixepoch') ed, a.code ac, ROUND(l.debit,3) d, ROUND(l.credit,3) c, l.description FROM journal_entries e
        JOIN journal_entry_lines l ON l.entry_id=e.id JOIN accounts a ON a.id=l.account_id WHERE e.reference_type='inventory_audit' AND e.is_deleted=0 ORDER BY e.id,l.id''');
      rows('audit movements', '''SELECT m.id mid, p.code, p.product_type pt, m.movement_type mt, m.quantity q, ROUND(m.unit_cost,4) uc, ROUND(p.cost_price,4) cp, m.warehouse_id wh, datetime(m.created_at,'unixepoch') dt
        FROM stock_movements m JOIN products p ON p.id=m.product_id WHERE m.reference_type='inventory_audit' AND m.deleted_at IS NULL ORDER BY m.id''');
      rows('mappings', "SELECT m.purpose, a.code, m.cost_center_id cc FROM account_mappings m JOIN accounts a ON a.id=m.account_id WHERE m.purpose IN ('raw_materials','inventory','finished_goods','packaging','semi_finished')");
      rows('items of return invoices 24,203,363', '''SELECT i.invoice_id inv, p.code, p.product_type pt, i.quantity q, i.quantity_in_base qb, i.cost_price cp FROM sales_invoice_items i JOIN products p ON p.id=i.product_id WHERE i.invoice_id IN (24,203,363) ORDER BY 1''');
      rows('sale entries lines inv 24', '''SELECT e.id eid, e.reference_type rt, e.reference_id rid, a.code ac, l.debit d, l.credit c FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id JOIN accounts a ON a.id=l.account_id WHERE e.reference_id=24 AND e.reference_type LIKE 'sale%' ORDER BY e.id,l.id''');
      rows('entries touching 1136 by reference_type', '''SELECT e.reference_type rt, count(*) n, ROUND(SUM(l.debit-l.credit),3) net FROM journal_entry_lines l
        JOIN journal_entries e ON e.id=l.entry_id JOIN accounts a ON a.id=l.account_id WHERE e.is_deleted=0 AND e.deleted_at IS NULL AND a.code='1136' GROUP BY 1 ORDER BY 1''');
      rows('GL 1131 by month (net)', '''SELECT strftime('%Y-%m', e.entry_date,'unixepoch') ym, ROUND(SUM(l.debit-l.credit),3) net FROM journal_entry_lines l
        JOIN journal_entries e ON e.id=l.entry_id JOIN accounts a ON a.id=l.account_id
        WHERE e.is_deleted=0 AND e.deleted_at IS NULL AND a.code='1131' GROUP BY 1 ORDER BY 1''');
      rows('raw movement value by month', '''SELECT strftime('%Y-%m', m.created_at,'unixepoch') ym, ROUND(SUM(m.quantity*m.unit_cost),3) v FROM stock_movements m JOIN products p ON p.id=m.product_id
        WHERE m.deleted_at IS NULL AND $rawCond GROUP BY 1 ORDER BY 1''');
    } finally {
      db.dispose();
      try {
        copy.deleteSync();
      } catch (_) {}
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
