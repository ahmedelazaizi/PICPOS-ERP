// حارسٌ بنيويّ يقفل أعمدة مخطط 202 (`.agents/qa/schema_202_design_v9.md` §3-أ
// و§4-د، ومعه `schema_202_design_v8.md` §3-أ لأعداد الجداول الخمسة عشر).
//
// الأرقام المثبَّتة هنا **نصُّ الوثيقة** لا ما في الكود: 15 جدولاً جديداً بـ250
// عموداً، و25 عموداً مصرَّحاً على 10 جداول قائمة، فالإجمالي 275. منها 23 تُضاف
// بـ`ALTER` (`kV202AddedColumns` و`columnsAddedAt[202]`)، وعمودان يُصرَّح بهما
// ولا يُضافان لأنهما موجودان خاماً: `journal_entries.created_by` و
// `commercial_papers.drawer_name`.
//
// قاعدة الإغلاق: أيُّ عمودٍ أو جدولٍ بعد نافذة التوليد يكلّف دورة build_runner
// ثانية وموافقة المالك، فهذا الاختبار يفشل عمداً إن زاد العدد أو نقص.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/schema_version_limit.dart';
import 'package:picpos_erp/services/api/client_schema_gate.dart';

/// v8 §3-أ (`v8:238-256`) كما أبقاها v9 §2 و§3-أ بلا تغيير.
const _newTables = <String, int>{
  'wf_definitions': 12,
  'wf_definition_versions': 15,
  'wf_instances': 20,
  'wf_tasks': 15,
  'wf_events': 20,
  'wf_delegations': 17,
  'wf_notifications': 7,
  'wf_stage_members': 12,
  'treasury_vouchers': 35,
  'treasury_voucher_parts': 18,
  'cheque_locations': 14,
  'paper_movements': 19,
  'sales_invoice_payment_parts': 16,
  'account_access_rules': 17,
  'cost_center_splits': 13,
};

/// v9 §3-أ: الأعمدة الـ25 المصرَّحة على الجداول العشرة (الأسماء من الوثيقة).
const _declared = <String, List<String>>{
  'attachments': [
    'version_no', 'supersedes_global_id', 'locked_at', 'stage_key',
    'scan_status', 'scanned_at', 'deleted_by', 'delete_reason',
  ],
  'commercial_papers': [
    'current_location_id', 'current_account_id', 'location_since',
    'drawer_name',
  ],
  'users': ['refund_limit'],
  'journal_entries': ['voucher_number', 'created_by'],
  'stock_movements': [
    'effective_at', 'source_line_global_id', 'reverses_movement_global_id',
  ],
  'manufacturing_orders': ['overhead_percent_applied'],
  'purchase_invoices': ['supplier_ref_override_reason'],
  'safes': ['settlement_account_id', 'click_posting_mode'],
  'products': ['unit_weight', 'unit_volume'],
  'journal_entry_lines': ['branch_id'],
};

/// يُصرَّح بهما في Drift ولا يُضافان بـ`addColumn` (خامّان قائمان).
const _declaredNotAdded = <String>{
  'journal_entries.created_by',
  'commercial_papers.drawer_name',
};

const _syncFive = [
  'global_id', 'last_modified_at', 'deleted_at', 'origin_client_id',
  'row_version',
];

/// اسم الجدول ← أسماء أعمدة Drift (من الأصناف المولَّدة، لا من القاعدة).
Map<String, List<String>> _driftColumns(AppDatabase db) => {
      for (final t in db.allTables)
        t.actualTableName: [for (final c in t.$columns) c.$name],
    };

void main() {
  late AppDatabase db;
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
  });
  tearDownAll(() => db.close());

  Future<Map<String, Map<String, Object?>>> tableInfo(String table) async => {
        for (final r
            in await db.customSelect('PRAGMA table_info($table)').get())
          r.data['name'] as String: r.data,
      };

  Future<Map<String, String>> foreignKeys(String table) async => {
        for (final r
            in await db.customSelect('PRAGMA foreign_key_list($table)').get())
          r.data['from'] as String: r.data['table'] as String,
      };

  test('الأرقام المثبَّتة: 15 جدولاً و250 عموداً + 25 = 275، و23 مضافة', () {
    expect(_newTables.length, 15);
    expect(_newTables.values.reduce((a, b) => a + b), 250);
    final wf = _newTables.entries
        .where((e) => e.key.startsWith('wf_'))
        .fold<int>(0, (s, e) => s + e.value);
    expect(wf, 118, reason: 'v7:75 / v8:256');
    expect(_declared.length, 10);
    final declaredTotal = _declared.values.fold<int>(0, (s, l) => s + l.length);
    expect(declaredTotal, 25);
    expect(_declared['attachments']!.length, 8);
    expect(_declared['commercial_papers']!.length, 4);
    expect(_declared['users']!.length, 1);
    expect(_declared['journal_entries']!.length, 2);
    expect(_declared['stock_movements']!.length, 3);
    expect(_declared['manufacturing_orders']!.length, 1);
    expect(_declared['purchase_invoices']!.length, 1);
    expect(_declared['safes']!.length, 2);
    expect(_declared['products']!.length, 2);
    expect(_declared['journal_entry_lines']!.length, 1);
    expect(250 + declaredTotal, 275);
    expect(_declaredNotAdded.length, 2);
    expect(declaredTotal - _declaredNotAdded.length, 23);
  });

  // نافذة 203 رفعت الرقم عمداً؛ أعمدة 202 أدناه لم تتغيّر.
  test('schemaVersion = kMaxSupportedSchemaVersion = 203', () {
    expect(db.schemaVersion, 203);
    expect(kMaxSupportedSchemaVersion, 203);
  });

  test('أعمدة الجداول الخمسة عشر في Drift = الوثيقة (المجموع 250)', () {
    final cols = _driftColumns(db);
    for (final e in _newTables.entries) {
      expect(cols[e.key]?.length, e.value, reason: e.key);
    }
    final total = _newTables.keys
        .fold<int>(0, (s, t) => s + (cols[t]?.length ?? 0));
    expect(total, 250);
  });

  test('الأعمدة الـ25 مصرَّحة في أصناف Drift للجداول العشرة', () {
    final cols = _driftColumns(db);
    for (final e in _declared.entries) {
      expect(cols[e.key], isNotNull, reason: e.key);
      expect(cols[e.key], containsAll(e.value), reason: e.key);
    }
  });

  test('kV202AddedColumns = الوثيقة اسماً وعدداً وترتيباً (23)، '
      'بلا created_by ولا drawer_name', () {
    final expected = <String, List<String>>{
      for (final e in _declared.entries)
        e.key: [
          for (final c in e.value)
            if (!_declaredNotAdded.contains('${e.key}.$c')) c,
        ],
    };
    expect(kV202AddedColumns.keys.toSet(), expected.keys.toSet());
    for (final e in expected.entries) {
      expect([for (final c in kV202AddedColumns[e.key]!) c.split(' ').first],
          e.value,
          reason: e.key);
    }
    final added =
        kV202AddedColumns.values.fold<int>(0, (s, l) => s + l.length);
    expect(added, 23);
    expect(kV202DeclaredOnlyColumns, _declaredNotAdded);
    for (final id in _declaredNotAdded) {
      final p = id.split('.');
      final names = [
        for (final c in kV202AddedColumns[p[0]]!) c.split(' ').first,
      ];
      expect(names, isNot(contains(p[1])),
          reason: '$id خامٌّ قائم: addColumn له = «عمود مكرر» عند الترقية');
    }
  });

  test('columnsAddedAt[202] = أعمدة kV202AddedColumns الـ23 (لا جداول جديدة)',
      () {
    final gate = ClientSchemaGate.columnsAddedAt[202];
    expect(gate, isNotNull, reason: 'columnsAddedAt[202] غائب');
    expect(gate!.values.fold<int>(0, (n, s) => n + s.length), 23);
    expect(gate, <String, Set<String>>{
      for (final e in kV202AddedColumns.entries)
        e.key: {for (final d in e.value) d.split(' ').first},
    });
    for (final t in _newTables.keys) {
      expect(gate.containsKey(t), isFalse, reason: '$t جدول جديد لا يُجرَّد');
    }
    expect(gate['journal_entries'], isNot(contains('created_by')));
    expect(gate['commercial_papers'], isNot(contains('drawer_name')));
  });

  test('كلُّ عمود مضاف موجود في Drift بنفس النوع وقابلية الفراغ والافتراضي',
      () async {
    for (final e in kV202AddedColumns.entries) {
      final info = await tableInfo(e.key);
      final fk = await foreignKeys(e.key);
      for (final def in e.value) {
        final parts = def.split(' ');
        final name = parts.first;
        final row = info[name];
        expect(row, isNotNull, reason: '${e.key}.$name غائب عن Drift');
        expect(row!['type'].toString().toUpperCase(), parts[1],
            reason: '${e.key}.$name النوع');
        expect(row['notnull'] == 1, def.contains('NOT NULL'),
            reason: '${e.key}.$name قابلية الفراغ');
        final m = RegExp(r'DEFAULT (\S+)').firstMatch(def);
        if (m != null) {
          expect(num.parse(row['dflt_value'].toString()),
              num.parse(m.group(1)!),
              reason: '${e.key}.$name الافتراضي');
        } else {
          expect(row['dflt_value'], isNull,
              reason: '${e.key}.$name بلا افتراضي');
        }
        final ref = RegExp(r'REFERENCES (\w+)\(').firstMatch(def);
        expect(fk[name], ref?.group(1), reason: '${e.key}.$name مرجع FK');
      }
    }
  });

  test('المصرَّحان بلا إضافة يطابقان تعريفهما الخام القائم', () async {
    // journal_entries.created_by: `INTEGER REFERENCES users(id)` بلا افتراضي
    // (`database_startup.dart:227`).
    final je = (await tableInfo('journal_entries'))['created_by'];
    expect(je, isNotNull);
    expect(je!['type'].toString().toUpperCase(), 'INTEGER');
    expect(je['notnull'], 0);
    expect(je['dflt_value'], isNull);
    expect((await foreignKeys('journal_entries'))['created_by'], 'users');
    // commercial_papers.drawer_name: `TEXT` بلا قيد (`cheque_drawer_schema`).
    final cp = (await tableInfo('commercial_papers'))['drawer_name'];
    expect(cp, isNotNull);
    expect(cp!['type'].toString().toUpperCase(), 'TEXT');
    expect(cp['notnull'], 0);
    expect(cp['dflt_value'], isNull);
    expect((await foreignKeys('commercial_papers'))['drawer_name'], isNull);
    // وشقيقه `drawer_account_id` يبقى خاماً خارج Drift (v9 §3-ج).
    expect(_driftColumns(db)['commercial_papers'],
        isNot(contains('drawer_account_id')));
  });

  test('journal_entry_lines.branch_id: INTEGER قابل للفراغ بلا FK ولا افتراضي',
      () async {
    final row = (await tableInfo('journal_entry_lines'))['branch_id'];
    expect(row, isNotNull);
    expect(row!['type'].toString().toUpperCase(), 'INTEGER');
    expect(row['notnull'], 0);
    expect(row['dflt_value'], isNull);
    expect((await foreignKeys('journal_entry_lines'))['branch_id'], isNull);
  });

  test('أعمدة المزامنة الخمسة على 14 جدولاً، و`wf_notifications` مضيف فقط',
      () {
    final cols = _driftColumns(db);
    for (final t in _newTables.keys) {
      if (t == 'wf_notifications') continue;
      expect(cols[t], isNotNull, reason: t);
      expect(cols[t], containsAll(_syncFive), reason: t);
    }
    expect(cols['wf_notifications'], [
      'id', 'user_id', 'instance_id', 'event_id', 'kind', 'read_at',
      'created_at',
    ]);
  });

  test('قفل مواصفة `sales_invoice_payment_parts` (v9 §4-د)', () async {
    const t = 'sales_invoice_payment_parts';
    expect(_driftColumns(db)[t], [
      'id', 'invoice_id', 'method', 'amount', 'safe_id', 'account_id',
      'treasury_row_global_id', 'reference', 'refund_of_part_id',
      'payment_attempt_global_id', 'created_at', ..._syncFive,
    ]);
    final rows = await db
        .customSelect("SELECT sql FROM sqlite_master WHERE name = '$t'")
        .get();
    expect(rows, hasLength(1), reason: '$t غير منشأ');
    final ddl = (rows.single.data['sql'] as String)
        .replaceAll('"', '')
        .replaceAll(RegExp(r'\s+'), ' ');
    // CHECK واحد «الحساب أو الصندوق» وCHECK `amount > 0`، ولا ثالث.
    expect(RegExp('CHECK', caseSensitive: false).allMatches(ddl).length, 2,
        reason: ddl);
    expect(ddl, contains('CHECK ((safe_id IS NULL) <> (account_id IS NULL))'));
    expect(ddl, contains('CHECK (amount > 0)'));
    // لا CHECK على `method`: القائمة مفتوحة (`deposit` وغيرها قيم مقبولة).
    expect(ddl.toLowerCase(), isNot(contains('method in')));
    final info = await tableInfo(t);
    expect(info['method']!['notnull'], 1);
    expect(info['invoice_id']!['notnull'], 1);
    expect(info['safe_id']!['notnull'], 0);
    expect(info['account_id']!['notnull'], 0);
    expect(info['treasury_row_global_id']!['notnull'], 0);
    // `account_id` مرجع إلى `accounts` وحده بلا قيد نوع؛ ولا FK آخر في الجدول.
    expect(await foreignKeys(t), {'account_id': 'accounts'});
    // لا فهرس فريد على (invoice_id, method): وسيلتان من النوع نفسه مقبولتان.
    final indexes =
        await db.customSelect('PRAGMA index_list($t)').get();
    for (final i in indexes.where((r) => r.data['unique'] == 1)) {
      final cols = [
        for (final c in await db
            .customSelect("PRAGMA index_info('${i.data['name']}')")
            .get())
          c.data['name'],
      ];
      expect(cols, ['global_id'],
          reason: 'فهرس فريد غير متوقع: ${i.data['name']} $cols');
    }
    // والسلوك نفسه: جزءان بالطريقة نفسها، وجزء عربون بحساب بلا صندوق.
    await db.customStatement('PRAGMA foreign_keys = OFF');
    for (final v in const [
      "(1, 'card', 5, NULL, 10)",
      "(1, 'card', 7, NULL, 10)",
      "(1, 'deposit', 3, NULL, 20)",
      "(1, 'click', 4, 9, NULL)",
    ]) {
      await db.customStatement(
          'INSERT INTO $t (invoice_id, method, amount, safe_id, account_id) '
          'VALUES $v');
    }
    for (final bad in const [
      "(1, 'cash', 5, 9, 10)", // الاثنان معاً
      "(1, 'cash', 5, NULL, NULL)", // لا أحد
      "(1, 'cash', 0, 9, NULL)", // مبلغ غير موجب
    ]) {
      await expectLater(
        db.customStatement(
            'INSERT INTO $t (invoice_id, method, amount, safe_id, account_id) '
            'VALUES $bad'),
        throwsA(anything),
        reason: bad,
      );
    }
    await db.customStatement('DELETE FROM $t');
    await db.customStatement('PRAGMA foreign_keys = ON');
  });
}
