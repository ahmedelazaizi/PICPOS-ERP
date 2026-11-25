// حارسٌ بنيويّ يقفل أعمدة مخطط 201 (`.agents/qa/schema_201_spec_v2.md` §0-ب).
//
// الأرقام المثبَّتة هنا **نصُّ الوثيقة** لا ما في الكود: 3 جداول جديدة بـ50
// عموداً (23 + 14 + 13) و39 عموداً مضافاً على جداول قائمة، فالإجمالي 89.
// وقاعدةُ الإغلاق: أيُّ عمودٍ أو جدولٍ بعد هذه النقطة يكلّف دورة build_runner
// ثانية وموافقة المالك — فهذا الاختبار يفشل عمداً إن زاد العدد أو نقص.
//
// وكذلك: ما في Drift (الأصناف) وما في `ALTER` (`kV201AddedColumns`، الخطوة 3
// من §9-أ) **متطابقان حرفياً** اسماً ونوعاً وقابليةً للفراغ والافتراضي.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

const _newTables = <String, int>{
  'delivery_notes': 23,
  'delivery_note_items': 14,
  'user_branch_permissions': 13,
};

/// الأعمدة المضافة كما في §4-§6 و§3-ج (الأسماء من الوثيقة).
const _added = <String, List<String>>{
  'sales_invoices': ['source', 'sales_order_id', 'original_invoice_id'],
  'sales_orders': [
    'rep_employee_id', 'payment_method', 'currency_id', 'exchange_rate',
    'price_list_id', 'delivery_address', 'delivery_terms', 'customer_ref',
    'user_id', 'branch_id', 'prices_include_tax', 'cancel_reason',
    'approved_at', 'approved_by', 'quotation_id', 'cancelled_at',
    'cancelled_by',
  ],
  'sales_order_items': [
    'unit_name', 'quantity_in_base', 'line_no', 'invoiced_qty',
  ],
  'quotations': [
    'currency_id', 'exchange_rate', 'branch_id', 'prices_valid_until_expiry',
    'prices_include_tax', 'rep_employee_id', 'customer_ref', 'cancel_reason',
    'followup_status', 'cancelled_at', 'cancelled_by',
  ],
  'quotation_items': ['unit_name', 'quantity_in_base', 'converted_qty'],
  'user_branch_access': ['role_id'],
};

/// اسم الجدول ← عدد أعمدة Drift (كلها، قديمة + مضافة).
Map<String, int> _driftColumnCounts(AppDatabase db) => {
      for (final t in db.allTables) t.actualTableName: t.$columns.length,
    };

void main() {
  late AppDatabase db;
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
  });
  tearDownAll(() => db.close());

  test('الأرقام المثبَّتة: 3 جداول و50 عموداً + 39 = 89', () {
    expect(_newTables.length, 3);
    expect(_newTables.values.reduce((a, b) => a + b), 50);
    final addedTotal =
        _added.values.fold<int>(0, (s, l) => s + l.length);
    expect(addedTotal, 39);
    expect(_added['sales_invoices']!.length, 3);
    expect(_added['sales_orders']!.length, 17);
    expect(_added['sales_order_items']!.length, 4);
    expect(_added['quotations']!.length, 11);
    expect(_added['quotation_items']!.length, 3);
    expect(_added['user_branch_access']!.length, 1);
    expect(50 + addedTotal, 89);
  });

  test('أعمدة الجداول الجديدة في Drift = الوثيقة (23 / 14 / 13)', () {
    final counts = _driftColumnCounts(db);
    for (final e in _newTables.entries) {
      expect(counts[e.key], e.value, reason: e.key);
    }
  });

  test('ما في `ALTER` (kV201AddedColumns) = الوثيقة اسماً وعدداً وترتيباً', () {
    expect(kV201AddedColumns.keys.toSet(), _added.keys.toSet());
    for (final e in _added.entries) {
      expect([for (final c in kV201AddedColumns[e.key]!) c.split(' ').first],
          e.value,
          reason: e.key);
    }
  });

  test('كلُّ عمود مضاف موجود في Drift بنفس النوع وقابلية الفراغ والافتراضي',
      () async {
    for (final e in kV201AddedColumns.entries) {
      final info = {
        for (final r
            in await db.customSelect('PRAGMA table_info(${e.key})').get())
          r.data['name'] as String: r.data,
      };
      for (final def in e.value) {
        final parts = def.split(' ');
        final name = parts.first;
        final row = info[name];
        expect(row, isNotNull, reason: '${e.key}.$name غائب عن Drift');
        expect(row!['type'].toString().toUpperCase(), parts[1],
            reason: '${e.key}.$name النوع');
        final notNull = def.contains('NOT NULL');
        expect(row['notnull'] == 1, notNull,
            reason: '${e.key}.$name قابلية الفراغ');
        final m = RegExp(r'DEFAULT (\S+)').firstMatch(def);
        if (m != null) {
          expect(num.parse(row['dflt_value'].toString()), num.parse(m.group(1)!),
              reason: '${e.key}.$name الافتراضي');
        } else {
          expect(row['dflt_value'], isNull,
              reason: '${e.key}.$name بلا افتراضي');
        }
        if (def.contains('REFERENCES')) {
          final fk = (await db
                  .customSelect('PRAGMA foreign_key_list(${e.key})')
                  .get())
              .where((r) => r.data['from'] == name);
          expect(fk, isNotEmpty, reason: '${e.key}.$name مرجع FK');
        } else {
          final fk = (await db
                  .customSelect('PRAGMA foreign_key_list(${e.key})')
                  .get())
              .where((r) => r.data['from'] == name);
          expect(fk, isEmpty, reason: '${e.key}.$name بلا FK (F3/F4/F5)');
        }
      }
    }
  });

  test('الجداول الجديدة: أعمدة المزامنة الخمسة والقيود والمراجع كما في §2-§3',
      () async {
    const sync = [
      'global_id', 'last_modified_at', 'deleted_at', 'origin_client_id',
      'row_version',
    ];
    for (final t in _newTables.keys) {
      final cols = (await db.customSelect('PRAGMA table_info($t)').get())
          .map((r) => r.data['name'] as String)
          .toSet();
      expect(cols, containsAll(sync), reason: t);
    }
    Future<Set<String>> fks(String t) async => (await db
            .customSelect('PRAGMA foreign_key_list($t)')
            .get())
        .map((r) => r.data['from'] as String)
        .toSet();
    expect(await fks('delivery_notes'), {
      'invoice_id', 'party_id', 'warehouse_id', 'branch_id', 'rep_employee_id',
      'delivered_by', 'user_id', 'cancelled_by',
    });
    expect(await fks('delivery_note_items'), {'note_id', 'product_id'},
        reason: 'invoice_item_id بلا FK (F5)');
    expect(await fks('user_branch_permissions'), {'user_id', 'granted_by'},
        reason: 'branch_id بلا FK (0 = كل الفروع)');
    final ddl = (await db.customSelect(
      "SELECT sql FROM sqlite_master WHERE name = 'delivery_notes'",
    ).getSingle())
        .data['sql'] as String;
    expect(ddl, contains("status IN ('not_delivered', 'delivered')"));
    expect(ddl, contains('delivered_at IS NOT NULL'));
  });
}
