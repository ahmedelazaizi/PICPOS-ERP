// INV-07 وINV-07s يقرآن من دالة واحدة (ledgerBalanceMismatches في tool/synthetic_db/sd_invariants.dart) بتعريف التطبيق الصارم:
// القيد المحتسَب = is_posted=1 AND is_deleted=0 (بلا deleted_at)، والمقارنة عند 3 خانات وبالإشارة نفسها.
// قبل التوحيد كان INV-07: لا يفحص is_posted، يستثني deleted_at، سماحيته 0.01، ويقبل أي إشارة (b+g) فيمرّ رصيد معكوس.
// كل حالة هنا كان INV-07 القديم يُمرّرها (أو يرفضها خطأً) وهي الآن تُلتقط/تُقبل بأرقام ثلاث خانات.
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../tool/synthetic_db/sd_invariants.dart';

void main() {
  late Database db;
  setUp(() {
    db = sqlite3.openInMemory();
    db.execute('''
      CREATE TABLE accounts (id INTEGER PRIMARY KEY, code TEXT, balance REAL, normal_balance TEXT, deleted_at INTEGER);
      CREATE TABLE journal_entries (id INTEGER PRIMARY KEY, is_posted INTEGER NOT NULL DEFAULT 1, is_deleted INTEGER NOT NULL DEFAULT 0, deleted_at INTEGER);
      CREATE TABLE journal_entry_lines (id INTEGER PRIMARY KEY, entry_id INTEGER NOT NULL, account_id INTEGER NOT NULL, debit REAL NOT NULL DEFAULT 0, credit REAL NOT NULL DEFAULT 0);
    ''');
  });
  tearDown(() => db.dispose());

  void account(int id, double balance) =>
      db.execute("INSERT INTO accounts (id, code, balance, normal_balance) VALUES (?, 'A$id', ?, 'debit')", [id, balance]);
  void entry(int id, {int posted = 1, int deleted = 0, int? deletedAt, required int account, double debit = 0, double credit = 0}) {
    db.execute('INSERT INTO journal_entries (id, is_posted, is_deleted, deleted_at) VALUES (?, ?, ?, ?)', [id, posted, deleted, deletedAt]);
    db.execute('INSERT INTO journal_entry_lines (entry_id, account_id, debit, credit) VALUES (?, ?, ?, ?)', [id, account, debit, credit]);
  }

  test('نظيف: رصيد = مجموع القيود المحتسَبة', () {
    account(1, 100.0);
    entry(1, account: 1, debit: 100.0);
    final m = ledgerBalanceMismatches(db);
    expect(m.bad, isEmpty);
    expect(m.maxDiff, 0);
  });

  test('إشارة معكوسة: -100.000 مقابل +100.000 تُلتقط (القديم كان يقبل b+g)', () {
    account(1, -100.0);
    entry(1, account: 1, debit: 100.0);
    expect(ledgerBalanceMismatches(db).bad.length, 1);
    expect(checkLedgerBalanceInvariants(db).firstWhere((r) => r.id == 'INV-07s').ok, isFalse);
  });

  test('مسودة محتسَبة في المخزَّن: 50.000 مقابل قيد is_posted=0 تُلتقط (القديم لا يفحص is_posted)', () {
    account(1, 50.0);
    entry(1, posted: 0, account: 1, debit: 50.0);
    expect(ledgerBalanceMismatches(db).bad.length, 1);
  });

  test('فرق 0.009 يُلتقط (القديم سماحيته 0.01)، وفرق 0.0004 يُقبل (3 خانات)', () {
    account(1, 100.009);
    entry(1, account: 1, debit: 100.0);
    expect(ledgerBalanceMismatches(db).bad.length, 1);
    db.execute('UPDATE accounts SET balance = 100.0004 WHERE id = 1');
    final m = ledgerBalanceMismatches(db);
    expect(m.bad, isEmpty);
    expect(m.maxDiff, lessThan(0.0005));
  });

  test('is_deleted=1 يستبعد القيد، بينما deleted_at وحدها لا تستبعده (تعريف التطبيق)', () {
    account(1, 0.0);
    account(2, 30.0);
    entry(1, deleted: 1, account: 1, debit: 77.777);
    entry(2, deletedAt: 1700000000, account: 2, debit: 30.0); // deleted_at بلا is_deleted: يُحتسَب
    final m = ledgerBalanceMismatches(db);
    expect(m.bad, isEmpty, reason: 'المحذوف is_deleted مستبعد؛ وdeleted_at وحدها لا تستبعد في التطبيق');
  });

  test('البنية: INV-07 وINV-07s يقرآن من الدالة الواحدة نفسها (لا نسخة ثانية من التعريف)', () {
    final src = File('tool/synthetic_db/sd_invariants.dart').readAsStringSync();
    expect(RegExp(r'ledgerBalanceMismatches\(db\)').allMatches(src).length, 2, reason: 'INV-07 وINV-07s كلاهما يستدعيها');
    expect(src.contains('badAcc'), isFalse, reason: 'لا قائمة منفصلة لمخالفي INV-07 بالصيغة القديمة (b+g)');
  });
}
