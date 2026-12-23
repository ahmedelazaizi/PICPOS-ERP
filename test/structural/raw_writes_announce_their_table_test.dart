// AR-1 / B1 — a raw SQL write must announce the table it changed.
//
// drift's `customStatement` never notifies query streams, and `customUpdate`
// notifies only with `updates:`. A silent write to an operational table leaves
// every open tab on the old figure: party balances stayed stale this way until
// the tab was closed.
//
// A write counts as announced when `updates: {…}` (not empty),
// `markTablesUpdated(` or `notifyUpdates(` follows it closely. Table names
// built at run time (`UPDATE $table`) are out of this guard's sight.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _tables = 'parties|safes|safe_transactions|products|inventory_balances|'
    'location_stock|stock_movements|sales_invoices|purchase_invoices|'
    'payments|payment_allocations|commercial_papers';

final _write = RegExp('\\b(?:UPDATE|INSERT INTO|DELETE FROM)\\s+(?:$_tables)\\b');
final _announced = RegExp(r'updates:\s*\{\s*[^}\s]|markTablesUpdated\(|'
    r'notifyUpdates\(|_locationStockChanged\(');

/// Lines after the SQL in which the announcement must appear.
const _window = 22;

/// Schema and startup code runs while the database opens, before any screen
/// can hold a stream.
const _runsBeforeAnyScreen = [
  'lib/data/database/migrations/',
  'lib/data/database/database_startup_data_repairs.dart',
  'lib/data/database/schema_v201.dart',
  'lib/data/database/schema_v202.dart',
  'lib/data/database/system_parties_schema.dart',
  'lib/data/database/warehouse_locations_schema.dart',
];

List<int> silentWrites(List<String> lines) {
  final hits = <int>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.trimLeft().startsWith('//') || !_write.hasMatch(line)) continue;
    final end = i + _window < lines.length ? i + _window : lines.length;
    if (!_announced.hasMatch(lines.sublist(i, end).join('\n'))) hits.add(i + 1);
  }
  return hits;
}

void main() {
  test('no silent raw write to an operational table', () {
    final offenders = <String>[];
    var writes = 0;
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll(r'\', '/');
      if (path.endsWith('.g.dart') ||
          _runsBeforeAnyScreen.any(path.startsWith)) {
        continue;
      }
      final lines = f.readAsLinesSync();
      writes += lines.where(_write.hasMatch).length;
      offenders.addAll(silentWrites(lines).map((n) => '$path:$n'));
    }
    expect(writes, greaterThan(20), reason: 'the scan found almost nothing');
    expect(offenders, isEmpty,
        reason: 'Add `updates: {table}` to customUpdate, or call '
            'markTablesUpdated / notifyUpdates after the write:\n'
            '${offenders.join('\n')}');
  });

  test('the guard tells silent writes from announced ones', () {
    const sql = "  'UPDATE parties SET balance = balance + ? WHERE id = ?',";
    expect(silentWrites(['await customStatement(', sql, ');']), [2]);
    expect(silentWrites(['await customUpdate(', sql, 'updates: {},']), [2]);
    expect(silentWrites(['await customUpdate(', sql, 'updates: {parties},']),
        isEmpty);
    expect(
        silentWrites(
            ['await customStatement(', sql, ');', 'markTablesUpdated({parties});']),
        isEmpty);
    expect(silentWrites(['/// UPDATE parties SET balance']), isEmpty);
  });
}
