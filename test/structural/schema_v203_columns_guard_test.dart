// حارسٌ بنيويّ يقفل مخطط 203 (`D:\qa\schema203\design.md` §1-ب إلى §1-د و§6،
// وجداول مركز التقارير من `D:\qa\reports_20261227\plan.md` §1).
//
// الأرقام والأنواع هنا **نصُّ التصميم** لا ما في الكود: 9 جداول بـ132 عموداً،
// و24 عموداً مضافاً على 9 جداول قائمة، فالمجموع المصرَّح 156؛ و3 أعمدة خام على
// `modifier_items` تُفحص من القاعدة. أيُّ عمود بعد نافذة التوليد يكلّف دورة
// ثانية وموافقة المالك، فالاختبار يفشل عمداً إن زاد العدد أو نقص.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/schema_version_limit.dart';
import 'package:picpos_erp/services/api/client_schema_gate.dart';

const _syncFive = [
  'global_id TEXT?',
  'last_modified_at INTEGER?',
  'deleted_at INTEGER?',
  'origin_client_id TEXT?',
  'row_version INTEGER =0',
];

/// §1-ب: كل عمود `اسم نوع` ثم `?` للقابل للفراغ و`=قيمة` للافتراضي.
const _newTables = <String, List<String>>{
  'combo_groups': [
    'product_id INTEGER',
    'name TEXT',
    'min_select INTEGER =1',
    'max_select INTEGER =1',
    'sort_order INTEGER =0',
    'is_active INTEGER =1',
    ..._syncFive,
  ],
  'combo_items': [
    'group_id INTEGER',
    'component_product_id INTEGER',
    'quantity REAL =1',
    'extra_price REAL =0',
    'is_default INTEGER =0',
    'sort_order INTEGER =0',
    'is_active INTEGER =1',
    ..._syncFive,
  ],
  'product_channels': [
    'product_id INTEGER',
    'branch_id INTEGER =0',
    "channel TEXT =''",
    'is_available INTEGER =1',
    ..._syncFive,
  ],
  'product_stations': [
    'product_id INTEGER',
    'station_id INTEGER',
    ..._syncFive,
  ],
  'table_bookings': [
    'table_id INTEGER',
    'party_id INTEGER?',
    'guest_name TEXT',
    'phone TEXT?',
    'guest_count INTEGER =1',
    'starts_at INTEGER',
    'duration_min INTEGER =90',
    "status TEXT ='booked'",
    'table_order_id INTEGER?',
    'notes TEXT?',
    'cancel_reason TEXT?',
    'created_by INTEGER?',
    'created_at INTEGER =now',
    ..._syncFive,
  ],
  'report_views': [
    'user_id INTEGER',
    "kind TEXT ='view'",
    'report_key TEXT',
    'name TEXT',
    'config_json TEXT',
    "visibility TEXT ='private'",
    'branch_id INTEGER?',
    'is_default INTEGER =0',
    'created_at INTEGER =now',
    ..._syncFive,
  ],
  'report_user_state': [
    'user_id INTEGER',
    'report_key TEXT',
    'is_favorite INTEGER =0',
    'sort_order INTEGER =0',
    'last_opened_at INTEGER?',
    ..._syncFive,
  ],
  'report_schedules': [
    'owner_user_id INTEGER',
    'name TEXT',
    'report_key TEXT',
    'config_json TEXT',
    'relative_period TEXT',
    'frequency TEXT',
    'run_at_minute INTEGER',
    'weekdays TEXT?',
    'month_day INTEGER?',
    "file_format TEXT ='pdf'",
    'recipients_json TEXT',
    'is_active INTEGER =1',
    'max_attempts INTEGER =3',
    'retry_minutes INTEGER =15',
    'next_run_at INTEGER?',
    'created_at INTEGER =now',
    ..._syncFive,
  ],
  // بلا أعمدة المزامنة الخمسة: `global_id` وحده، وهو ثاني الأعمدة.
  'report_runs': [
    'global_id TEXT?',
    'schedule_id INTEGER?',
    'report_key TEXT',
    "run_source TEXT ='manual'",
    'due_at INTEGER?',
    'user_id INTEGER',
    "status TEXT ='queued'",
    'attempts INTEGER =0',
    'next_retry_at INTEGER?',
    'lease_until INTEGER?',
    'started_at INTEGER?',
    'finished_at INTEGER?',
    'row_count INTEGER?',
    'params_json TEXT?',
    'file_format TEXT?',
    'file_path TEXT?',
    'file_expires_at INTEGER?',
    'deliveries_json TEXT?',
    'error_code TEXT?',
    'error_message TEXT?',
    'created_at INTEGER =now',
  ],
};

const _tableSizes = <String, int>{
  'combo_groups': 12,
  'combo_items': 13,
  'product_channels': 10,
  'product_stations': 8,
  'table_bookings': 19,
  'report_views': 15,
  'report_user_state': 11,
  'report_schedules': 22,
  'report_runs': 22,
};

/// «رقم FK» في §1-ب، ولا مفتاح غيرها.
const _newTableForeignKeys = <String, Map<String, String>>{
  'combo_groups': {'product_id': 'products'},
  'combo_items': {
    'group_id': 'combo_groups',
    'component_product_id': 'products',
  },
  'product_channels': {'product_id': 'products'},
  'product_stations': {
    'product_id': 'products',
    'station_id': 'kitchen_stations',
  },
  'table_bookings': {'table_id': 'restaurant_tables'},
  'report_views': {},
  'report_user_state': {},
  'report_schedules': {},
  'report_runs': {},
};

/// §1-ج: الأعمدة الـ24.
const _added = <String, List<String>>{
  'price_lists': ['channel TEXT?', 'branch_id INTEGER?', 'priority INTEGER =0'],
  'price_list_items': ['product_unit_id INTEGER?'],
  'offers': ['priority INTEGER =0'],
  'sales_invoice_items': [
    'price_list_id INTEGER?',
    'offer_id INTEGER?',
    'config_json TEXT?',
    'parent_line_global_id TEXT?',
    'original_line_global_id TEXT?',
  ],
  'sales_invoices': ['service_amount REAL =0'],
  'table_order_items': [
    'unit_name TEXT?',
    'quantity_in_base REAL =1',
    'config_json TEXT?',
    'price_list_id INTEGER?',
    'offer_id INTEGER?',
  ],
  'table_orders': [
    'session_no TEXT?',
    'customer_id INTEGER?',
    'customer_name TEXT?',
    'cancel_reason TEXT?',
    'service_rate REAL =0',
  ],
  'table_order_payments': ['source_table_order_id INTEGER?'],
  'parties': ['email TEXT?', 'customer_kind TEXT?'],
};

/// §1-د.
const _modifierItems = [
  'max_quantity INTEGER =1',
  'linked_product_id INTEGER?',
  'stock_quantity REAL =0',
];

String _name(String spec) => spec.split(' ').first;

/// صف `PRAGMA table_info` بصيغة المواصفة أعلاه.
String _describe(Map<String, Object?> row) {
  final type = row['type'].toString().toUpperCase();
  final raw = row['dflt_value']?.toString();
  final String suffix;
  if (raw == null) {
    suffix = row['notnull'] == 1 ? '' : '?';
  } else {
    final bare = raw.replaceAll(RegExp(r'^\(|\)$'), '');
    final n = num.tryParse(bare);
    final value = raw.contains('strftime')
        ? 'now'
        : n != null
            ? '${n == n.roundToDouble() ? n.toInt() : n}'
            : bare;
    suffix = ' =$value${row['notnull'] == 1 ? '' : ' NULLABLE'}';
  }
  return '${row['name']} $type$suffix';
}

String _camel(String snake) => snake.replaceAllMapped(
    RegExp(r'_([a-z])'), (m) => m[1]!.toUpperCase());

void main() {
  late AppDatabase db;
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
  });
  tearDownAll(() => db.close());

  Map<String, List<String>> driftColumns() => {
        for (final t in db.allTables)
          t.actualTableName: [for (final c in t.$columns) c.$name],
      };

  Future<Map<String, String>> described(String table) async => {
        for (final r
            in await db.customSelect('PRAGMA table_info($table)').get())
          r.data['name'] as String: _describe(r.data),
      };

  Future<Map<String, String>> foreignKeys(String table) async => {
        for (final r
            in await db.customSelect('PRAGMA foreign_key_list($table)').get())
          r.data['from'] as String: r.data['table'] as String,
      };

  test('أرقام التصميم: 9 جداول بـ132، و24 على 9 جداول، والمجموع 156', () {
    expect(_newTables, hasLength(9));
    expect({
      for (final e in _newTables.entries) e.key: e.value.length + 1, // + id
    }, _tableSizes);
    expect(_tableSizes.values.reduce((a, b) => a + b), 132);
    expect(_added, hasLength(9));
    final added = _added.values.fold<int>(0, (s, l) => s + l.length);
    expect(added, 24);
    expect(132 + added, 156);
  });

  test('schemaVersion = kMaxSupportedSchemaVersion = 203، وأصناف Drift 189', () {
    expect(db.schemaVersion, 203);
    expect(kMaxSupportedSchemaVersion, 203);
    expect(db.allTables, hasLength(189));
  });

  test('الجداول التسعة: الأعمدة بترتيبها وأنواعها وفراغها وافتراضياتها',
      () async {
    final cols = driftColumns();
    for (final e in _newTables.entries) {
      expect(cols[e.key], ['id', ...e.value.map(_name)], reason: e.key);
      final live = await described(e.key);
      expect([for (final s in e.value) live[_name(s)]], e.value,
          reason: e.key);
    }
  });

  test('الجداول التسعة: مفاتيحها الأجنبية هي المذكورة وحدها، وبلا CHECK',
      () async {
    for (final t in _newTables.keys) {
      expect(await foreignKeys(t), _newTableForeignKeys[t], reason: t);
      final ddl = (await db.customSelect(
              "SELECT sql FROM sqlite_master WHERE name = '$t'")
          .getSingle())
          .data['sql'] as String;
      // drift يكتب CHECK ("x" IN (0, 1)) لكل عمود منطقي؛ ولا CHECK سواه.
      final others = ddl.replaceAll(
          RegExp(r'CHECK \("\w+" IN \(0, 1\)\)', caseSensitive: false), '');
      expect(others.toUpperCase(), isNot(contains('CHECK')), reason: t);
    }
  });

  test('الفهارس التسعة: أربعة فريدة على المفتاح الطبيعي وخمسة عادية',
      () async {
    Future<(int, List<String>)> index(String table, String name) async {
      final row = (await db.customSelect('PRAGMA index_list($table)').get())
          .singleWhere((r) => r.data['name'] == name, orElse: () {
        throw TestFailure('$table: الفهرس $name غائب');
      });
      final cols = await db.customSelect("PRAGMA index_info('$name')").get();
      return (
        row.data['unique'] as int,
        [for (final c in cols) c.data['name'] as String],
      );
    }

    final combo = await index('combo_items', 'idx_combo_items_group');
    expect(combo.$1, 0);
    expect(combo.$2, ['group_id']);
    final booking =
        await index('table_bookings', 'idx_table_bookings_table_start');
    expect(booking.$1, 0);
    expect(booking.$2, ['table_id', 'starts_at']);
    final channel =
        await index('product_channels', 'ux_product_channels_scope');
    expect(channel.$1, 1);
    expect(channel.$2, ['product_id', 'branch_id', 'channel']);
    final station = await index('product_stations', 'ux_product_stations_pair');
    expect(station.$1, 1);
    expect(station.$2, ['product_id', 'station_id']);
    for (final (table, name, unique, columns) in [
      ('report_views', 'idx_report_views_user_key', 0,
          ['user_id', 'report_key']),
      ('report_user_state', 'ux_report_user_state_key', 1,
          ['user_id', 'report_key']),
      ('report_schedules', 'idx_report_schedules_due', 0,
          ['is_active', 'next_run_at']),
      ('report_runs', 'ux_report_runs_schedule_due', 1,
          ['schedule_id', 'due_at']),
      ('report_runs', 'idx_report_runs_status', 0,
          ['status', 'next_retry_at']),
    ]) {
      final found = await index(table, name);
      expect(found.$1, unique, reason: name);
      expect(found.$2, columns, reason: name);
    }
  });

  test('القيد الفريد يمنع تكرار «كل الفروع، كل القنوات» الافتراضي', () async {
    final product = await db.insertProduct(
        ProductsCompanion.insert(code: 'V203-U', name: 'صنف القيد'));
    Future<int> insert() => db
        .into(db.productChannels)
        .insert(ProductChannelsCompanion.insert(productId: product));
    await insert();
    await expectLater(insert(), throwsA(anything));
    await db.delete(db.productChannels).go();
  });

  test('الأعمدة الـ24: مصرَّحة، وبنوع §1-ج وفراغه وافتراضيه، وبلا مفتاح أجنبي',
      () async {
    final cols = driftColumns();
    for (final e in _added.entries) {
      expect(cols[e.key], containsAll(e.value.map(_name)), reason: e.key);
      final live = await described(e.key);
      expect([for (final s in e.value) live[_name(s)]], e.value,
          reason: e.key);
      final fk = await foreignKeys(e.key);
      for (final s in e.value) {
        expect(fk, isNot(contains(_name(s))), reason: '${e.key}.${_name(s)}');
      }
    }
  });

  test('kV203AddedColumns = التصميم اسماً وترتيباً ونوعاً وافتراضياً', () {
    String asDdl(String spec) {
      final p = spec.split(' ');
      final type = p[1].replaceAll('?', '');
      return p.length > 2
          ? '${p[0]} $type NOT NULL DEFAULT ${p[2].substring(1)}'
          : '${p[0]} $type';
    }

    expect(kV203AddedColumns, {
      for (final e in _added.entries) e.key: e.value.map(asDdl).toList(),
    });
  });

  test('أعمدة modifier_items الخام الثلاثة من القاعدة، والتكرار بلا أثر',
      () async {
    await db.ensureModifierTables();
    await db.ensureModifierTables();
    final live = await described('modifier_items');
    expect([for (final s in _modifierItems) live[_name(s)]], _modifierItems);
    expect(kV203ModifierItemColumns, _modifierItems.map(_name).toSet());
    expect((await foreignKeys('modifier_items')).keys, ['group_id']);
  });

  test('columnsAddedAt[203] = الـ24 + أعمدة modifier_items الثلاثة، بلا جداول '
      'جديدة', () {
    expect(ClientSchemaGate.columnsAddedAt[203], {
      for (final e in _added.entries) e.key: e.value.map(_name).toSet(),
      'modifier_items': _modifierItems.map(_name).toSet(),
    });
    for (final t in _newTables.keys) {
      expect(ClientSchemaGate.columnsToStrip(t, 202), isEmpty, reason: t);
    }
  });

  test('عميل 202 تُنزع منه أعمدة 203 وحدها، وعميل 203 لا يُنزع منه شيء', () {
    expect(ClientSchemaGate.columnsToStrip('price_lists', 202),
        {'channel', 'branch_id', 'priority'});
    expect(ClientSchemaGate.columnsToStrip('sales_invoices', 202),
        {'service_amount'});
    expect(ClientSchemaGate.columnsToStrip('modifier_items', 202),
        kV203ModifierItemColumns);
    expect(
        ClientSchemaGate.columnsToStrip('sales_invoices', 200),
        containsAll(
            <String>{'source', 'sales_order_id', 'service_amount'}));
    for (final t in [..._added.keys, 'modifier_items']) {
      expect(ClientSchemaGate.columnsToStrip(t, 203), isEmpty, reason: t);
    }
  });

  // `m.alterTable` تنسخ «أعمدة اليوم» من الجدول القديم: خطوة أقدم من 203 لا
  // تصرّح الأعمدة الجديدة في `newColumns` ترمي «no such column»، وتبتلعها
  // `_safeMigrate` فتضيع الخطوة كلها (انظر alter_table_sync_columns_guard_test).
  test('كل إعادة بناء قديمة لجدول من التسعة تصرّح أعمدة 203', () {
    final call = RegExp(
        r'alterTable\(\s*TableMigration\(\s*(\w+)([\s\S]*?)\]\s*\)\s*\)');
    var seen = 0;
    for (final f in Directory('lib/data/database/migrations')
        .listSync()
        .whereType<File>()) {
      for (final m in call.allMatches(f.readAsStringSync())) {
        final table = m[1]!;
        final added = {
          for (final e in _added.entries) _camel(e.key): e.value,
        }[table];
        if (added == null) continue;
        seen++;
        for (final s in added) {
          expect(m[2], contains('$table.${_camel(_name(s))}'),
              reason: '${f.path}: إعادة بناء $table بلا ${_name(s)}');
        }
      }
    }
    expect(seen, 3, reason: 'v156 وv157 على table_orders، وv158 على دفعاتها');
  });
}
