// Real application services on the disposable PostgreSQL database only.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/connection_io.dart';
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/data/repositories/treasury_repository_impl.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:postgres/postgres.dart' as pg;

import '../helpers/shift_drawer_fixture.dart';

export 'package:picpos_erp/data/database/database.dart';
export 'package:picpos_erp/data/providers/providers.dart';
export 'package:picpos_erp/domain/entities/cart_item_entity.dart';
export 'package:picpos_erp/domain/repositories/sales_repository.dart';

PostgresConfig safePgConfig() {
  final uri = Uri.parse(Platform.environment['PG_TEST_DSN'] ?? '');
  if (uri.host != '127.0.0.1' ||
      uri.port != 55432 ||
      uri.pathSegments.length != 1 ||
      !RegExp(r'^picpos_qa_[a-z0-9_]+$').hasMatch(uri.pathSegments.single)) {
    throw StateError(
      'PG_TEST_DSN must target 127.0.0.1:55432/picpos_qa_<suite>',
    );
  }
  final auth = uri.userInfo.split(':');
  return PostgresConfig(
    host: uri.host,
    port: uri.port,
    database: uri.pathSegments.single,
    username: auth.first,
    password: auth.length > 1 ? auth[1] : '',
  );
}

Future<pg.Connection> rawPg() {
  final c = safePgConfig();
  return pg.Connection.open(
    pg.Endpoint(
      host: c.host,
      port: c.port,
      database: c.database,
      username: c.username,
      password: c.password,
    ),
    settings: const pg.ConnectionSettings(
      sslMode: pg.SslMode.disable,
      applicationName: 'PicPos-QA-PG',
      queryTimeout: Duration(seconds: 30),
    ),
  );
}

AppDatabase extraPg() => AppDatabase.withExecutor(
  openPostgresConnection(safePgConfig()),
  isPostgres: true,
);

Future<AppDatabase> freshPg() async {
  final admin = await rawPg();
  try {
    await admin.execute('DROP SCHEMA public CASCADE');
    await admin.execute('CREATE SCHEMA public');
  } finally {
    await admin.close();
  }
  final db = extraPg();
  addTearDown(db.close);
  await db.customSelect('SELECT 1').get();
  expect(db.isPostgres, isTrue);
  return db;
}

class PgWorld {
  PgWorld(
    this.db,
    this.container,
    this.user,
    this.warehouse,
    this.safe,
    this.bank,
    this.product,
    this.customer,
    this.supplier,
  );
  final AppDatabase db;
  final ProviderContainer container;
  final int user, warehouse, safe, bank, product, customer, supplier;
  SalesTransactionOrchestrator get sales => SalesTransactionOrchestrator(
    db,
    container.read(accountingServiceProvider),
  );

  static ProviderContainer services(AppDatabase db) => ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      accountingServiceProvider.overrideWith(
        (ref) => AccountingService(
          ref.watch(accountingRepositoryProvider),
          ref.watch(partiesRepositoryProvider),
          TreasuryRepositoryImpl(db, ref),
          ref.watch(productRepositoryProvider),
          ref.watch(inventoryRepositoryProvider),
          ref.watch(settingsRepositoryProvider),
          ref.watch(auditRepositoryProvider),
        ),
      ),
    ],
  );

  static Future<PgWorld> seed(AppDatabase db, {double stock = 2000}) async {
    await db.syncDefaultAccounts();
    final container = services(db);
    addTearDown(container.dispose);
    final role = await db
        .into(db.roles)
        .insert(RolesCompanion.insert(name: 'PG QA operator'));
    for (final p in await db.select(db.permissions).get()) {
      await db.addPermissionToRole(role, p.id);
    }
    final user = await db.createUser(
      username: 'pg_qa_operator',
      password: 'qa-only-password',
      displayName: 'PG QA',
      roleId: role,
    );
    final warehouse = (await db.getDefaultWarehouse())!.id;
    final safe = (await db.getDefaultSafeByType('cash'))!.id;
    final bank = (await db.getDefaultSafeByType('bank'))!.id;
    final product = await db.insertProduct(
      ProductsCompanion.insert(
        code: 'PG-QA',
        name: 'PG QA product',
        salePrice: const Value(100),
        costPrice: const Value(60),
        trackInventory: const Value(true),
      ),
    );
    final customer = await db.insertParty(
      PartiesCompanion.insert(
        name: 'PG QA customer',
        isCustomer: const Value(true),
      ),
    );
    final supplier = await db.insertParty(
      PartiesCompanion.insert(
        name: 'PG QA supplier',
        isCustomer: const Value(false),
        isSupplier: const Value(true),
      ),
    );
    await container
        .read(inventoryServiceProvider)
        .createOpeningBalanceBond(
          warehouseId: warehouse,
          userId: user,
          items: [
            InventoryBondItemsCompanion.insert(
              bondId: 0,
              productId: product,
              quantity: stock,
              unitCost: const Value(60),
            ),
          ],
        );
    await giveTill(db, user);
    await db.openShift(user, 0);
    return PgWorld(
      db,
      container,
      user,
      warehouse,
      safe,
      bank,
      product,
      customer,
      supplier,
    );
  }

  CartItemEntity line({double qty = 1}) => CartItemEntity(
    productId: product,
    productName: 'PG QA product',
    productCode: 'PG-QA',
    quantity: qty,
    unitPrice: 100,
  );

  Future<SaleResult> sell({String method = 'cash', int? actor}) =>
      sales.completeSalesTransaction(
        SaleRequest(
          items: [line()],
          customerId: method == 'credit' ? customer : null,
          warehouseId: warehouse,
          userId: actor ?? user,
          paymentMethod: method,
          paidAmount: method == 'credit' ? 0 : 100,
          cashAmount: method == 'cash'
              ? 100
              : method == 'mixed'
              ? 40
              : 0,
          bankAmount: method == 'mixed' ? 60 : 0,
          cashSafeId: safe,
          bankSafeId: bank,
          taxEnabled: false,
        ),
      );

  Future<double> scalar(String sql) async =>
      ((await db.customSelect(sql).getSingle()).data.values.single as num)
          .toDouble();

  Future<void> balanced() async {
    final bad = await db
        .customSelect(
          'SELECT e.id FROM journal_entries e '
          'JOIN journal_entry_lines l ON l.entry_id=e.id WHERE NOT e.is_deleted '
          'GROUP BY e.id HAVING abs(sum(l.debit)-sum(l.credit)) > 0.005',
        )
        .get();
    expect(bad, isEmpty, reason: 'Every journal must balance');
    expect(
      await scalar('SELECT count(*) FROM journal_entries'),
      greaterThan(0),
    );
    expect(
      await scalar(
        'SELECT coalesce(sum(debit-credit),0) FROM journal_entry_lines',
      ),
      closeTo(0, .005),
    );
  }
}
