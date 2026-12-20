import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('pre-v134 branch backfill accepts only ASCII alphanumeric prefixes', () {
    final source = File('lib/data/database/migrations/epoch_3_v134_v147.dart')
        .readAsStringSync();
    const startMarker = '"""UPDATE branches SET code = CASE';
    final start = source.indexOf(startMarker);
    expect(start, greaterThanOrEqualTo(0));
    final end = source.indexOf('"""', start + 3);
    expect(end, greaterThan(start));
    final sql = source.substring(start + 3, end);
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    db.execute('CREATE TABLE branches (id INTEGER PRIMARY KEY, name TEXT, code TEXT)');
    db.execute("INSERT INTO branches VALUES (1, 'فرع رئيسي', NULL), "
        "(2, 'Main Branch', ''), (3, '   ', NULL), "
        "(4, 'English', 'عربي'), (5, 'A-branch', NULL), "
        "(6, 'a9', NULL), (7, 'abع', NULL)");
    db.execute(sql);
    final rows = db.select('SELECT code FROM branches ORDER BY id');
    expect(rows.map((row) => row['code']).toList(),
        ['B1', 'MAI', 'B3', 'عربي', 'B5', 'A9', 'B7']);
  });
}
