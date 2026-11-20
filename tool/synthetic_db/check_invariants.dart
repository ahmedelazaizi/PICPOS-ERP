// فحص الثوابت على قاعدة ناتجة: dart run tool/synthetic_db/check_invariants.dart --file <file> [--report <generation_report.json>] [--json <json>]
// المفتاح من QA_SQLCIPHER_KEY=raw:<64hex> (يُشغَّل عبر check_invariants.ps1 تحت with_sqlcipher.ps1).
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'sd_invariants.dart';

Future<void> main(List<String> args) async {
  String? arg(String n) {
    final i = args.indexOf(n);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final db = arg('--file');
  final key = Platform.environment['QA_SQLCIPHER_KEY'] ?? '';
  if (db == null || !key.startsWith('raw:')) {
    stderr.writeln('usage: --file <file> [--report <json>] [--json <json>]; QA_SQLCIPHER_KEY=raw:<64hex>');
    exit(1);
  }
  final low = db.replaceAll('/', r'\').toLowerCase();
  if (!low.startsWith(r'd:\qa\') || low.contains(r'\original\') || low.contains(r'\downloads\') || low.contains(r'\documents\')) {
    stderr.writeln('REFUSED: path guard');
    exit(3);
  }
  final expected = <String, int>{};
  final rp = arg('--report');
  if (rp != null) {
    final c = (jsonDecode(File(rp).readAsStringSync()) as Map)['counts'] as Map;
    expected['sales_invoices'] = c['sales_invoices'] as int;
    expected['purchase_invoices'] = c['purchase_invoices'] as int;
  }
  // قراءة فقط: نسخة مؤقتة من الملف حتى لا نلمس الأصل (WAL).
  final tmp = '$db.check_tmp';
  var code = 1;
  File(db).copySync(tmp);
  try {
    final d = openEncrypted(tmp, key.substring(4));
    final res = checkInvariants(d, expected: expected);
    d.dispose();
    var bad = 0;
    for (final r in res) {
      print('${r.ok ? 'PASS' : 'FAIL'} ${r.id} ${r.title}: ${r.detail}');
      for (final s in r.samples) {
        print('      · $s');
      }
      if (!r.ok) bad++;
    }
    final o = arg('--json');
    if (o != null) {
      File(o).writeAsStringSync(const JsonEncoder.withIndent('  ').convert({'failed': bad, 'results': [for (final r in res) r.toJson()]}), encoding: utf8);
    }
    print('INVARIANTS failed=$bad of ${res.length}');
    code = bad == 0 ? 0 : 5;
  } finally {
    try {
      File(tmp).deleteSync();
    } catch (_) {}
  }
  exit(code);
}




