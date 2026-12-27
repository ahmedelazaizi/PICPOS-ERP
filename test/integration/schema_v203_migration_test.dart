// ترحيل 202 ← 203 على ملف SQLite حقيقي (`D:\qa\schema203\design.md` §2-أ و§6
// «ب0-أ»): الجداول والأعمدة موجودة، وإعادة الخطوة مرتين بلا خطأ ولا تغيير،
// وعدد صفوف كل جدول قائم كما هو.
//
// التوأم على PostgreSQL (بلا `onUpgrade`، من المطابقة):
// test/integration_pg/pg_schema_v203_upgrade_pg_test.dart.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/v202_shape_db.dart';

Future<Set<String>> _names(AppDatabase db, String type) async => (await db
        .customSelect('SELECT name FROM sqlite_master WHERE type = ?',
            variables: [Variable<String>(type)])
        .get())
    .map((r) => r.data['name'] as String)
    .toSet();

/// `عمود ← نوع|إلزامي|افتراضي` كما يراه SQLite؛ الأعداد بقيمتها (`1` = `1.0`).
Future<Map<String, String>> _shape(AppDatabase db, String table) async => {
      for (final r in await db.customSelect('PRAGMA table_info($table)').get())
        r.data['name'] as String: [
          r.data['type'],
          r.data['notnull'],
          num.tryParse('${r.data['dflt_value']}')?.toDouble() ??
              r.data['dflt_value'],
        ].join('|'),
    };

Future<int> _userVersion(AppDatabase db) async =>
    (await db.customSelect('PRAGMA user_version').getSingle())
        .data
        .values
        .first as int;

void main() {
  late Directory dir;
  late File file;

  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    preMigrationBackupOverride = () async => 'test-no-backup';
  });
  tearDownAll(() => preMigrationBackupOverride = null);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('schema_v203_');
    file = File('${dir.path}/picpos.db');
  });
  tearDown(() async {
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  AppDatabase open() => AppDatabase.withExecutor(NativeDatabase(file));

  /// صفٌّ في كل جدول من التسعة وفي `modifier_items`.
  Future<void> seed(AppDatabase db) async {
    await db.ensureModifierTables();
    final wh = (await db.getDefaultWarehouse())!.id;
    final party = await db
        .into(db.parties)
        .insert(PartiesCompanion.insert(name: 'عميل 203'));
    final product = await db.insertProduct(
        ProductsCompanion.insert(code: 'V203-1', name: 'صنف'));
    final list = await db.into(db.priceLists).insert(
        PriceListsCompanion.insert(name: 'جملة', code: 'WS'));
    await db.into(db.priceListItems).insert(PriceListItemsCompanion.insert(
        priceListId: list, productId: product, price: 0.9));
    await db
        .into(db.offers)
        .insert(OffersCompanion.insert(name: 'عرض', offerPrice: 1));
    final invoice = await db.into(db.salesInvoices).insert(
        SalesInvoicesCompanion.insert(
            invoiceNumber: 'V203-INV',
            warehouseId: wh,
            userId: 1,
            invoiceDate: DateTime(2026, 12, 1),
            customerId: Value(party),
            total: const Value(15.11)));
    await db.into(db.salesInvoiceItems).insert(
        SalesInvoiceItemsCompanion.insert(
            invoiceId: invoice,
            productId: product,
            quantity: 1,
            unitPrice: 15.11,
            total: 15.11));
    final table = await db
        .into(db.restaurantTables)
        .insert(RestaurantTablesCompanion.insert(name: 'ط1'));
    final order = await db
        .into(db.tableOrders)
        .insert(TableOrdersCompanion.insert(tableId: table));
    await db.into(db.tableOrderItems).insert(TableOrderItemsCompanion.insert(
        tableOrderId: order,
        productId: product,
        quantity: 2,
        unitPrice: 3,
        total: 6));
    await db.into(db.tableOrderPayments).insert(
        TableOrderPaymentsCompanion.insert(
            tableOrderId: order, invoiceId: Value(invoice), amount: 6));
    final group = await db.createModifierGroup(name: 'حجم');
    await db.customStatement(
        "INSERT INTO modifier_items (group_id, name, extra_price) "
        "VALUES ($group, 'كبير', 1)");
  }

  /// يبني الملف بشكل 202 ويعيد عدد صفوف كل جدول فيه.
  Future<Map<String, int>> buildV202File() async {
    var db = open();
    await db.customSelect('SELECT 1').get();
    await seed(db);
    await db.close();
    // إقلاع ثانٍ: تستقر إصلاحات الإقلاع قبل العدّ، فلا يُنسب أثرها للترحيل.
    db = open();
    final counts = await rowCounts(db, preV203Tables(db));
    await stripToV202(db);
    await db.close();
    return counts;
  }

  Future<void> expectV203(AppDatabase db) async {
    final fresh = AppDatabase.forTesting();
    try {
      await fresh.ensureModifierTables();
      for (final t in [
        ...kV203AddedColumns.keys,
        ...kV203TablesChildFirst,
        'modifier_items',
      ]) {
        // المجموعة لا الترتيب: `ALTER` يضيف في آخر الجدول.
        expect(await _shape(db, t), await _shape(fresh, t), reason: t);
      }
    } finally {
      await fresh.close();
    }
    expect(await _names(db, 'table'), containsAll(kV203TablesChildFirst));
    expect(await _names(db, 'index'), containsAll(kV203Indexes));
  }

  test('مرساة: الملف بشكل 202 فعلاً', () async {
    await buildV202File();
    final plain = NativeDatabase(file);
    await plain.ensureOpen(_At202());
    Future<Set<Object?>> col(String sql, String key) async =>
        (await plain.runSelect(sql, const [])).map((r) => r[key]).toSet();
    final version = await col('PRAGMA user_version', 'user_version');
    final tables = await col(
        "SELECT name FROM sqlite_master WHERE type = 'table'", 'name');
    final leftover = <String>[
      for (final e in {
        for (final e in kV203AddedColumns.entries)
          e.key: e.value.map(columnName),
        'modifier_items': kV203ModifierItemColumns,
      }.entries)
        for (final c in (await col('PRAGMA table_info(${e.key})', 'name'))
            .intersection(e.value.toSet()))
          '${e.key}.$c',
    ];
    await plain.close();
    expect(version, {202});
    expect(tables.intersection(kV203TablesChildFirst.toSet()), isEmpty);
    expect(leftover, isEmpty);
  });

  test('202 ← 203: الشكل = تنصيبة جديدة، وصفوف كل جدول قائم كما هي، '
      'والإعادة مرتين بلا أثر', () async {
    final before = await buildV202File();
    final db = open();
    addTearDown(db.close);
    expect(await _userVersion(db), 203);
    await expectV203(db);
    expect(await rowCounts(db, before.keys), before);
    expect(
        (await rowCounts(db, kV203TablesChildFirst)).values.toSet(), {0},
        reason: 'بلا ملء بيانات');

    // الصفوف القائمة تُقرأ من Drift بالافتراضيات.
    final list = await db.select(db.priceLists).get();
    final wholesale = list.singleWhere((l) => l.code == 'WS');
    expect((wholesale.channel, wholesale.branchId, wholesale.priority),
        (null, null, 0));
    final invoice = await (db.select(db.salesInvoices)
          ..where((i) => i.invoiceNumber.equals('V203-INV')))
        .getSingle();
    expect((invoice.total, invoice.serviceAmount), (15.11, 0));
    final item = await db.select(db.tableOrderItems).getSingle();
    expect((item.total, item.quantityInBase, item.unitName), (6, 1, null));
    expect((await db.select(db.tableOrders).getSingle()).sessionNo, isNull);
    final modifier =
        await db.customSelect('SELECT * FROM modifier_items').getSingle();
    expect(
        (
          modifier.data['max_quantity'],
          modifier.data['linked_product_id'],
          modifier.data['stock_quantity'],
        ),
        (1, null, 0.0));

    // قيمة كُتبت بعد الترقية لا تدهسها إعادة الخطوة.
    await db.customStatement(
        "UPDATE price_lists SET channel = 'delivery', priority = 7 "
        "WHERE code = 'WS'");
    await db.runOnUpgrade(db.createMigrator(), 202, 203);
    await db.runOnUpgrade(db.createMigrator(), 202, 203);
    await expectV203(db);
    expect(await rowCounts(db, before.keys), before);
    final again = await (db.select(db.priceLists)
          ..where((l) => l.code.equals('WS')))
        .getSingle();
    expect((again.channel, again.priority), ('delivery', 7));
    expect(
        (await db.customSelect('PRAGMA integrity_check').getSingle())
            .data
            .values
            .first,
        'ok');
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
  });

  test('ترقية انقطعت في منتصفها تكتمل في الإقلاع التالي', () async {
    final before = await buildV202File();
    final plain = NativeDatabase(file);
    await plain.ensureOpen(_At202());
    // كما يتركها انقطاع: بعض الجداول وبعض الأعمدة، والختم ما زال 202.
    await plain.runCustom(
        'ALTER TABLE price_lists ADD COLUMN channel TEXT', const []);
    await plain.runCustom(
        'ALTER TABLE modifier_items ADD COLUMN max_quantity INTEGER NOT NULL '
        'DEFAULT 1',
        const []);
    await plain.close();
    final db = open();
    addTearDown(db.close);
    expect(await _userVersion(db), 203);
    await expectV203(db);
    expect(await rowCounts(db, before.keys), before);
  });

  test('قاعدة بلا جداول الإضافات: الترقية تمر، والأعمدة تأتي مع إنشاء الجدول',
      () async {
    await buildV202File();
    final plain = NativeDatabase(file);
    await plain.ensureOpen(_At202());
    for (final t in const [
      'product_modifier_groups',
      'modifier_items',
      'modifier_groups',
    ]) {
      await plain.runCustom('DROP TABLE $t', const []);
    }
    await plain.close();
    final db = open();
    addTearDown(db.close);
    expect(await _userVersion(db), 203);
    expect(await _names(db, 'table'), isNot(contains('modifier_items')));
    await db.ensureModifierTables();
    expect((await _shape(db, 'modifier_items')).keys,
        containsAll(kV203ModifierItemColumns));
  });

  test('عمود ناقص على قاعدة مختومة 203 يُشفى في الإقلاع', () async {
    await buildV202File();
    var db = open();
    await db.customSelect('SELECT 1').get();
    await db.customStatement('ALTER TABLE parties DROP COLUMN email');
    await db
        .customStatement('ALTER TABLE modifier_items DROP COLUMN stock_quantity');
    await db.close();
    db = open();
    addTearDown(db.close);
    await expectV203(db);
  });
}

class _At202 extends QueryExecutorUser {
  @override
  int get schemaVersion => 202;
  @override
  Future<void> beforeOpen(QueryExecutor e, OpeningDetails d) async {}
}
