// BLK-1 (م-2) on a real PostgreSQL: rows of the local file never land on another
// row of the database.
@Tags(['needs_postgres'])
library;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/offline_fallback_sync_service.dart';

import 'pg_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an id taken by another invoice refuses the upload', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final w = await PgWorld.seed(await freshPg());
    final local = AppDatabase.forTesting();
    addTearDown(local.close);
    final start = DateTime(2026, 12, 26, 8);
    Future<int> invoice(
            AppDatabase db, int warehouse, int user, String gid, double total,
            {int? id}) =>
        db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
            id: id == null ? const Value.absent() : Value(id),
            invoiceNumber: 'N-$gid',
            warehouseId: warehouse,
            userId: user,
            invoiceDate: start,
            total: Value(total),
            createdAt: Value(start.add(const Duration(minutes: 5))),
            globalId: Value(gid)));
    final id = await invoice(w.db, w.warehouse, w.user, 'original', 32.160);
    await invoice(
        local,
        (await local.select(local.warehouses).get()).first.id,
        (await local.select(local.users).get()).first.id,
        'during-outage',
        10,
        id: id);
    await expectLater(
        OfflineFallbackSyncService.instance
            .syncTableForTest(local, w.db, 'sales_invoices', start),
        throwsA(isA<OfflineIdClash>()));
    final row = await (w.db.select(w.db.salesInvoices)
          ..where((i) => i.id.equals(id)))
        .getSingle();
    expect((row.globalId, row.total), ('original', 32.160));
  });
}
