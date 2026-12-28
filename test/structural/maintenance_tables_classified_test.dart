// MTOOL: «zero data» must know every table. A table in neither set would keep its
// rows after the operation, or stop it on a foreign key.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/raw_tables_registry.dart';
import 'package:picpos_erp/services/maintenance/maintenance_tables.dart';
import 'package:picpos_erp/services/maintenance/maintenance_tx.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  test('every table is either emptied or kept by zero data', () async {
    final all = {
      for (final t in db.allTables) t.actualTableName,
      for (final t in kRawTableRegistry)
        if (t.status == RawStatus.active) t.name,
      ...(await MaintenanceTx.open(db)).tables,
    }.difference({
      for (final t in kRawTableRegistry)
        if (t.status == RawStatus.retired) t.name,
    });
    const known = {...kZeroDataWipedTables, ...kZeroDataKeptTables};
    expect(all.difference(known), isEmpty,
        reason: 'Add the table to kZeroDataWipedTables or kZeroDataKeptTables.');
    expect(kZeroDataWipedTables.intersection(kZeroDataKeptTables), isEmpty);
    expect(known.difference(all), isEmpty, reason: 'no longer a table');
  });

  test('no kept table needs a row that zero data deletes', () async {
    final links = (await MaintenanceTx.open(db)).links;
    expect(links.length, greaterThan(150), reason: 'the scan found the keys');
    final blocking = [
      for (final k in links)
        if (kZeroDataWipedTables.contains(k.parent) &&
            kZeroDataKeptTables.contains(k.child) &&
            !k.nullable)
          '${k.child}.${k.column}',
    ];
    expect(blocking, isEmpty);
  });
}
