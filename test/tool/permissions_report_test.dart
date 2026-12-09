// اختبار tool/owner_db/permissions_report.dart واستعلامات tool/owner_db/queries/permissions_baseline.sql
// على **المخطط الحقيقي** AppDatabase (قاعدة ذاكرة، بلا SQLCipher) ثم (اختياري) على قاعدة مشفَّرة SQLCipher
// تُبنى تحت D:\qa\perm_report_fixture\ فقط:
//   $env:PERM_REPORT_FIXTURE_OUT='D:\qa\perm_report_fixture'
//   powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target test/tool/permissions_report_test.dart
// (run_full_gate يشغّل SQLCipher الحقيقي عبر with_sqlcipher.ps1؛ بلا المتغير يُتخطّى الجزء المشفَّر فقط.)
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../../tool/owner_db/inspect_readonly.dart' show isAllowedInspectQuery;
import '../../tool/owner_db/owner_db_key.dart' show OwnerDbException;
import '../../tool/owner_db/permissions_report.dart';
import '../helpers/sqlcipher_real.dart';

const _sqlPath = 'tool/owner_db/queries/permissions_baseline.sql';
const _fixtureRoot = r'D:\qa\perm_report_fixture';

// قيم «سرية» تُزرع في أعمدة لا يجوز أن تظهر في أي مخرج.
const _secrets = [
  'SECRETHASH-xyz',
  'SECRETSALT-abc',
  '4321PINVALUE',
  'CARDCODE-77',
  'سري-اسم-ظاهر',
  'PHONE-0123456',
];

Variable _var(Object? v) => v == null
    ? const Variable<Object>(null)
    : v is int
        ? Variable<int>(v)
        : v is double
            ? Variable<double>(v)
            : Variable<String>('$v');

/// يُدخل صفاً ويملأ أعمدة NOT NULL بلا افتراضي بقيمة مناسبة لنوعها (كما في owner_db_tools_test).
Future<void> ins(AppDatabase db, String table, Map<String, Object?> v) async {
  final info = await db.customSelect('PRAGMA table_info("$table")').get();
  final row = Map<String, Object?>.from(v);
  for (final c in info) {
    final name = '${c.data['name']}';
    if (row.containsKey(name)) continue;
    final notNull = c.data['notnull'] == 1;
    final hasDefault = c.data['dflt_value'] != null;
    final pk = (c.data['pk'] as int?) != 0;
    if (!notNull || hasDefault || pk) continue;
    final type = '${c.data['type']}'.toUpperCase();
    row[name] = type.contains('INT') || type.contains('BOOL') || type.contains('DATE') || type.contains('REAL') ? 0 : 'x';
  }
  final cols = row.keys.toList();
  await db.customInsert(
    'INSERT INTO "$table" (${cols.map((c) => '"$c"').join(',')}) VALUES (${List.filled(cols.length, '?').join(',')})',
    variables: [for (final c in cols) _var(row[c])],
  );
}

Future<void> _wipe(AppDatabase db) async {
  for (final t in [
    'user_branch_permissions', 'user_branch_access', 'role_permissions', 'users', 'roles', 'rep_resources',
    'sales_routes', 'voucher_books', 'sales_invoices', 'safe_transactions', 'employees',
  ]) {
    try {
      await db.customStatement('DELETE FROM "$t"');
    } catch (_) {}
  }
  await db.customStatement("DELETE FROM settings WHERE key = 'cloud_link_posting_user_id'");
}

Future<int> _permId(AppDatabase db, String code) async {
  final r = await db.customSelect('SELECT id FROM permissions WHERE code = ?', variables: [Variable<String>(code)]).get();
  if (r.isNotEmpty) return r.first.data['id'] as int;
  await ins(db, 'permissions', {'code': code, 'name': 'اختبار $code', 'category': 'test'});
  return (await db.customSelect('SELECT id FROM permissions WHERE code = ?', variables: [Variable<String>(code)]).get())
      .first
      .data['id'] as int;
}

Future<void> _rolePerm(AppDatabase db, int role, String code, String mode) async =>
    ins(db, 'role_permissions', {'role_id': role, 'permission_id': await _permId(db, code), 'grant_mode': mode});

/// يزرع مستخدمين وأدواراً ومنحاً (كامل/مشروط/فردي) ومندوبين ومستندات cloud_rep. يعيد الوقت الحالي بالثواني.
Future<void> seedPermissions(AppDatabase db) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');
  await _wipe(db);
  final nowS = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final oldS = nowS - 200 * 86400;

  await ins(db, 'roles', {'id': 9001, 'name': 'مدير النظام', 'is_system_role': 1});
  await ins(db, 'roles', {'id': 9002, 'name': 'كاشير', 'is_system_role': 1});
  await ins(db, 'roles', {'id': 9003, 'name': 'دور مخصص', 'is_system_role': 0});

  // مدير النظام: حرج مُسند صراحة + مشروط على غير الحرج (يُرصد كمنح مشروط رغم تجاوز المدير).
  await _rolePerm(db, 9001, 'void_paid_invoice', 'allow');
  await _rolePerm(db, 9001, 'reports_view', 'conditional');
  await _rolePerm(db, 9002, 'sales_create', 'allow');
  await _rolePerm(db, 9002, 'pos_discount', 'conditional');
  await _rolePerm(db, 9003, 'customer_refund', 'conditional');
  await _rolePerm(db, 9003, 'reports_view', 'allow');

  Future<void> user(int id, String name, int role, int active) => ins(db, 'users', {
        'id': id,
        'username': name,
        'password_hash': _secrets[0],
        'password_salt': _secrets[1],
        'display_name': _secrets[4],
        'role_id': role,
        'pin': _secrets[2],
        'card_code': _secrets[3],
        'is_active': active,
      });
  await user(9201, 'admin_t', 9001, 1);
  await user(9202, 'cashier_a', 9002, 1);
  await user(9203, 'cashier_b', 9002, 1);
  await user(9204, 'old_cashier', 9002, 0);
  await user(9205, 'custom_u', 9003, 1);

  await ins(db, 'branches', {'id': 9301, 'name': 'فرع اختبار'});
  await ins(db, 'user_branch_access', {'user_id': 9205, 'branch_id': 9301, 'role_id': 9002});
  // فردي: يرفع المشروط / يمنع منحاً للدور / يمنح حرجاً لا يعطيه الدور.
  await ins(db, 'user_branch_permissions', {'user_id': 9203, 'branch_id': 0, 'permission_code': 'pos_discount', 'effect': 'allow'});
  await ins(db, 'user_branch_permissions', {'user_id': 9202, 'branch_id': 0, 'permission_code': 'sales_create', 'effect': 'deny'});
  await ins(db, 'user_branch_permissions', {'user_id': 9205, 'branch_id': 0, 'permission_code': 'modify_closed_period', 'effect': 'allow'});
  // محذوف لا يُحتسب.
  await ins(db, 'user_branch_permissions',
      {'user_id': 9202, 'branch_id': 0, 'permission_code': 'customer_refund', 'effect': 'allow', 'deleted_at': nowS});

  // مندوبون.
  await ins(db, 'employees', {'id': 9401, 'name': 'مندوب ١', 'phone': _secrets[5], 'is_active': 1});
  await ins(db, 'employees', {'id': 9402, 'name': 'مندوب ٢', 'phone': _secrets[5], 'is_active': 0});
  await ins(db, 'warehouses', {'id': 9501, 'name': 'سيارة ١'});
  await ins(db, 'safes', {'id': 9601, 'name': 'عهدة ١'});
  await ins(db, 'rep_resources', {'employee_id': 9401, 'van_warehouse_id': 9501, 'custody_safe_id': 9601});
  await ins(db, 'rep_resources', {'employee_id': 9402});
  await ins(db, 'sales_routes', {'id': 9701, 'name': 'خط ١', 'sales_rep_id': 9401, 'is_active': 1});
  await ins(db, 'voucher_books',
      {'book_type': 'receipt', 'status': 'active', 'holder_employee_id': 9401, 'range_from': 1, 'range_to': 50, 'next_number': 1});
  await ins(db, 'settings', {'key': 'cloud_link_posting_user_id', 'value': '9202'});
  await ins(db, 'settings', {'key': 'cloud_link_url', 'value': 'https://secret.invalid/CLOUDURL'});

  Future<void> inv(int id, String type, String source, int created, {int rep = 9401}) => ins(db, 'sales_invoices', {
        'id': id,
        'invoice_number': 'RP-$id',
        'warehouse_id': 9501,
        'user_id': 9202,
        'sale_type': type,
        'source': source,
        'rep_employee_id': rep,
        'created_at': created,
      });
  await inv(9801, 'sale', 'cloud_rep', nowS - 3600);
  await inv(9802, 'sale', 'cloud_rep', nowS - 86400);
  await inv(9803, 'return', 'cloud_rep', nowS - 2 * 86400);
  await inv(9804, 'sale', 'cloud_rep', oldS); // أقدم من 90 يوماً
  await inv(9805, 'sale', 'desktop', nowS - 3600); // ليس cloud_rep
  for (var i = 0; i < 2; i++) {
    await ins(db, 'safe_transactions', {
      'voucher_number': 'RV-RP$i',
      'safe_id': 9601,
      'transaction_type': 'receipt',
      'category': 'customer_collection',
      'amount': 5.0,
      'balance_after': 5.0,
      'rep_employee_id': 9401,
      'created_at': nowS - 3600,
    });
  }
}

Future<List<Map<String, Object?>>> Function(String) _selectOf(AppDatabase db) =>
    (sql) async => [for (final r in await db.customSelect(sql).get()) r.data];

SectionResult _sec(List<SectionResult> all, String name) => all.firstWhere((s) => s.query.name == name);

String _sha(File f) => sha256.convert(f.readAsBytesSync()).toString();

Future<void> exportEncrypted(AppDatabase db, File out, String keyHex) async {
  if (out.existsSync()) out.deleteSync();
  out.parent.createSync(recursive: true);
  await db.customStatement("ATTACH DATABASE '${out.path.replaceAll("'", "''")}' AS enc KEY \"x'$keyHex'\"");
  await db.customStatement("SELECT sqlcipher_export('enc')");
  await db.customStatement('PRAGMA enc.user_version = ${db.schemaVersion}');
  await db.customStatement('DETACH DATABASE enc');
}

void main() {
  final queriesText = File(_sqlPath).readAsStringSync();
  final queries = parseReportQueries(queriesText);

  test('ملف الاستعلامات: كلها SELECT/WITH، بلا SELECT * ولا كلمات كتابة ولا أعمدة سرية', () {
    expect(queries.map((q) => q.name), [
      'cond_grants_detail',
      'cond_grants_summary',
      'individual_grants_vs_role',
      'active_users_effective',
      'reps_resources',
      'reps_cloud_docs_90d',
      'critical_financial_holders',
    ]);
    for (final q in queries) {
      expect(isAllowedInspectQuery(q.sql), isTrue, reason: q.id);
      final body = q.sql.replaceAll(RegExp(r'--[^\n]*'), '').toLowerCase();
      expect(RegExp(r'\bselect\s+(distinct\s+)?\*').hasMatch(body), isFalse, reason: '${q.id}: SELECT *');
      expect(RegExp(r'\w\.\*').hasMatch(body), isFalse, reason: '${q.id}: alias.*');
      expect(
        RegExp(r'\b(insert|update|delete|drop|alter|create|replace|attach|detach|pragma|vacuum|reindex)\b').hasMatch(body),
        isFalse,
        reason: '${q.id}: كلمة كتابة',
      );
      for (final secret in ['password', 'passwd', 'salt', 'pin_hash', 'u.pin', 'card_code', 'display_name', 'token', 'phone', 'email']) {
        expect(body.contains(secret), isFalse, reason: '${q.id}: $secret');
      }
    }
  });

  test('cloud_rep_baseline.sql (PostgreSQL): كل عبارة SELECT/WITH، بلا كتابة ولا أعمدة سرية ولا SELECT *', () {
    final text = File('tool/owner_db/queries/cloud_rep_baseline.sql').readAsStringSync();
    final body = text.replaceAll(RegExp(r'--[^\n]*'), '').toLowerCase();
    final statements = body.split(';').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    expect(statements, hasLength(5));
    for (final st in statements) {
      expect(RegExp(r'^(select|with)\b').hasMatch(st), isTrue, reason: st);
    }
    expect(
      RegExp(r'\b(insert|update|delete|drop|alter|create|truncate|grant|copy|call|do)\b').hasMatch(body),
      isFalse,
    );
    expect(RegExp(r'\bselect\s+(distinct\s+)?\*').hasMatch(body), isFalse);
    expect(RegExp(r'\w\.\*').hasMatch(body), isFalse);
    for (final secret in ['token_hash', 'previous_token_hash', 'pin_hash', 'password', 'phone', 'device_id']) {
      expect(body.contains(secret), isFalse, reason: secret);
    }
    expect(body, contains('can_override_price'));
  });

  test('(أ)(ب) المنح المشروط والفردي والمندوبون يظهرون كما زُرعوا ولا سر في المخرجات (قاعدة ذاكرة)', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    await seedPermissions(db);
    final s = await collectPermissionsReport(_selectOf(db), queries);
    for (final x in s) {
      expect(x.available, isTrue, reason: '${x.query.id}: ${x.error}');
      expect(x.droppedColumns, isEmpty, reason: '${x.query.id} اختار عموداً ممنوعاً');
    }

    // Q1: 6 صفوف مشروطة (دور عام + دور فرع)، حالة «مرفوع» لمن له allow فردي.
    final q1 = _sec(s, 'cond_grants_detail').rows;
    Map<String, Object?> q1row(int uid, String code, String scope) =>
        q1.singleWhere((r) => r['user_id'] == uid && r['permission_code'] == code && r['scope'] == scope);
    expect(q1, hasLength(6));
    expect(q1row(9202, 'pos_discount', 'global')['effective_state'], 'conditional');
    expect(q1row(9202, 'pos_discount', 'global')['grant_mode'], 'conditional');
    expect(q1row(9203, 'pos_discount', 'global')['effective_state'], 'lifted_by_individual_allow');
    expect(q1row(9204, 'pos_discount', 'global')['user_active'], 0);
    expect(q1row(9205, 'customer_refund', 'global')['is_critical_financial'], 1);
    final branchRow = q1row(9205, 'pos_discount', 'branch');
    expect(branchRow['branch_id'], 9301);
    expect(branchRow['branch_name'], 'فرع اختبار');
    expect(branchRow['role_name'], 'كاشير');
    final adminRow = q1row(9201, 'reports_view', 'global');
    expect(adminRow['role_is_system_admin'], 1);
    expect(adminRow['effective_state'], 'conditional');
    // الدور المخصص يملك reports_view كامل لا مشروط ⇒ لا صف له.
    expect(q1.where((r) => r['user_id'] == 9205 && r['permission_code'] == 'reports_view'), isEmpty);

    // Q2: ثلاثة رموز؛ pos_discount لأربعة مستخدمين (ثلاثة نشطون)؛ customer_refund حرج.
    final q2 = {for (final r in _sec(s, 'cond_grants_summary').rows) '${r['permission_code']}': r};
    expect(q2.keys.toSet(), {'pos_discount', 'reports_view', 'customer_refund'});
    expect(q2['pos_discount']!['users_affected'], 4);
    expect(q2['pos_discount']!['users_active'], 3);
    expect(q2['pos_discount']!['roles_with_conditional'], 1);
    expect(q2['customer_refund']!['is_critical_financial'], 1);
    expect(q2['reports_view']!['is_critical_financial'], 0);

    // Q3: ثلاثة انحرافات؛ المحذوف لا يظهر.
    final q3 = {for (final r in _sec(s, 'individual_grants_vs_role').rows) '${r['user_id']}': r};
    expect(q3, hasLength(3));
    expect(q3['9203']!['deviation'], 'allow_lifts_conditional');
    expect(q3['9202']!['deviation'], 'deny_of_role_grant');
    expect(q3['9205']!['deviation'], 'allow_beyond_role');
    expect(q3['9205']!['is_critical_financial'], 1);

    // Q4: المستخدمون النشطون (4)، والعدد الفعلي بعد allow/deny الفرديين.
    final q4 = {for (final r in _sec(s, 'active_users_effective').rows) r['user_id'] as int: r};
    expect(q4.keys.toSet(), {9201, 9202, 9203, 9205});
    expect(q4[9202]!['effective_permission_count'], 1); // sales_create مرفوض فردياً، pos_discount مشروط يبقى
    expect(q4[9203]!['effective_permission_count'], 2);
    expect(q4[9205]!['effective_permission_count'], 3); // دور مخصص (2) + modify_closed_period
    expect(q4[9205]!['branch_role_overrides'], 1);
    final nonCritical = (await db
            .customSelect("SELECT COUNT(*) AS c FROM permissions WHERE code NOT IN ('delete_posted_journal','void_paid_invoice',"
                "'modify_locked_invoice','delete_fiscal_year','modify_closed_period','override_credit_limit','customer_refund')")
            .getSingle())
        .data['c'] as int;
    expect(q4[9201]!['effective_permission_count'], nonCritical + 1); // + void_paid_invoice المُسنَد صراحة
    expect(q4[9201]!['role_is_system_admin'], 1);

    // Q5: مندوبان؛ الأول بمخزن وخزينة وخط ودفتر قبض ومستخدم ترحيل نشط.
    final q5 = {for (final r in _sec(s, 'reps_resources').rows) r['rep_employee_id'] as int: r};
    expect(q5.keys.toSet(), {9401, 9402});
    expect(q5[9401]!['van_warehouse_id'], 9501);
    expect(q5[9401]!['custody_safe_id'], 9601);
    expect(q5[9401]!['active_routes'], 1);
    expect(q5[9401]!['active_receipt_books'], 1);
    expect(q5[9401]!['active_payment_books'], 0);
    expect(q5[9401]!['employee_active'], 1);
    expect(q5[9401]!['posting_user_id'], 9202);
    expect(q5[9401]!['posting_user_state'], 'active');
    expect(q5[9402]!['employee_active'], 0);
    expect(q5[9402]!['van_warehouse_id'], isNull);

    // Q6: آخر 90 يوماً وcloud_rep فقط.
    final q6 = {
      for (final r in _sec(s, 'reps_cloud_docs_90d').rows) '${r['doc_table']}/${r['rep_employee_id']}/${r['doc_type']}': r['docs_90d'],
    };
    expect(q6, {
      'sales_invoices/9401/sale': 2,
      'sales_invoices/9401/return': 1,
      'safe_transactions/9401/customer_collection': 2,
    });

    // Q7: الحرجة المُسنَدة صراحة.
    final q7 = _sec(s, 'critical_financial_holders').rows;
    expect(q7, hasLength(3));
    expect(q7.singleWhere((r) => r['user_id'] == 9201)['permission_code'], 'void_paid_invoice');
    expect(q7.singleWhere((r) => r['user_id'] == 9205 && r['permission_code'] == 'customer_refund')['grant_mode'], 'conditional');
    expect(q7.singleWhere((r) => r['source'] == 'individual_allow')['permission_code'], 'modify_closed_period');

    // الأعداد.
    final c = summarizeCounts(s);
    expect(c['cond_grant_rows'], 6);
    expect(c['cond_effective_rows'], 5);
    expect(c['cond_users'], 4);
    expect(c['cond_users_active'], 3);
    expect(c['cond_codes'], 3);
    expect(c['cond_critical_codes'], 1);
    expect(c['individual_deviations'], 3);
    expect(c['active_users'], 4);
    expect(c['reps'], 2);
    expect(c['critical_holder_users'], 2);
    expect(c['unavailable_sections'], 0);

    // (ب) لا قيمة سرية في md ولا csv.
    final md = renderMarkdown(s, c, meta: {'generatedAtUtc': 'x', 'dbFile': 'f.db', 'userVersion': 1, 'sourceUnchanged': true});
    final csv = renderCsv(s, c);
    for (final secret in [..._secrets, 'CLOUDURL', 'secret.invalid']) {
      expect(md.contains(secret), isFalse, reason: 'md: $secret');
      expect(csv.contains(secret), isFalse, reason: 'csv: $secret');
    }
    expect(md, contains('cashier_a'));
    expect(csv, startsWith('section,row,field,value\n'));
    expect(csv, contains('cond_grants_detail,'));
  });

  test('(ب) عمود سري يختاره استعلام بالخطأ يُحذف من المخرجات', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    await seedPermissions(db);
    final bad = parseReportQueries('-- Q1 leaky: test\nSELECT id, username, password_hash, pin, display_name FROM users WHERE id = 9202');
    final s = await collectPermissionsReport(_selectOf(db), bad);
    expect(s.single.error, isNull);
    expect(s.single.rows.single['id'], 9202);
    expect(s.single.columns, ['id', 'username']);
    expect(s.single.droppedColumns, ['password_hash', 'pin', 'display_name']);
    expect(renderCsv(s, const {}).contains(_secrets[0]), isFalse);
  });

  test('mutation: استعلام UPDATE/DELETE في الملف يُرفض قبل أي تنفيذ ولا تتغيّر القاعدة', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    await seedPermissions(db);
    for (final bad in ['UPDATE users SET is_active = 0', 'DELETE FROM role_permissions', 'PRAGMA writable_schema = 1']) {
      final mutated = parseReportQueries('$queriesText\n\n-- Q8 mutant: x\n$bad');
      expect(
        () => collectPermissionsReport(_selectOf(db), mutated),
        throwsA(isA<OwnerDbException>().having((e) => e.code, 'code', 3)),
        reason: bad,
      );
    }
    final active = (await db.customSelect('SELECT COUNT(*) AS c FROM users WHERE is_active = 1').getSingle()).data['c'];
    expect(active, 4);
    expect((await db.customSelect('SELECT COUNT(*) AS c FROM role_permissions').getSingle()).data['c'], 6);
  });

  test('(هـ) قاعدة فارغة: كل الأقسام متاحة بلا صفوف وكل العدادات صفر', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await _wipe(db);
    final s = await collectPermissionsReport(_selectOf(db), queries);
    for (final x in s) {
      expect(x.available, isTrue, reason: '${x.query.id}: ${x.error}');
      expect(x.rows, isEmpty, reason: x.query.id);
    }
    final c = summarizeCounts(s);
    expect(c.values.every((v) => v == 0), isTrue, reason: '$c');
    expect(renderMarkdown(s, c, meta: {'generatedAtUtc': 'x', 'dbFile': 'f.db', 'userVersion': 1, 'sourceUnchanged': true}), contains('لا صفوف.'));
  });

  test('قسم يفشل (جدول غائب في قاعدة أقدم) يُعلَّم «غير متاح» ولا يوقف الباقي', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    await seedPermissions(db);
    final s = await collectPermissionsReport((sql) async {
      if (sql.contains('rep_resources')) throw Exception('no such table: rep_resources');
      return _selectOf(db)(sql);
    }, queries);
    expect(_sec(s, 'reps_resources').available, isFalse);
    expect(_sec(s, 'cond_grants_detail').available, isTrue);
    expect(summarizeCounts(s)['unavailable_sections'], 1);
  });

  group('قاعدة SQLCipher مشفَّرة تحت $_fixtureRoot (PERM_REPORT_FIXTURE_OUT)', () {
    String? outRoot;
    final keyHex = List.generate(32, (i) => ((i * 53 + 7) % 256).toRadixString(16).padLeft(2, '0')).join();

    Future<File> build(String name, {required bool seeded}) async {
      final db = AppDatabase.forTesting();
      try {
        await db.customStatement('PRAGMA foreign_keys = OFF');
        if (seeded) {
          await seedPermissions(db);
        } else {
          await _wipe(db);
        }
        final f = File('$outRoot\\$name\\work\\picpos_unified.db');
        await exportEncrypted(db, f, keyHex);
        expect(looksPlain(f), isFalse, reason: '$name يجب أن يكون مشفَّراً');
        return f;
      } finally {
        await db.close();
      }
    }

    setUp(() {
      outRoot = Platform.environment['PERM_REPORT_FIXTURE_OUT'];
    });

    test('(أ)(ب)(د) التشغيل الكامل: يطابق المزروع، لا سر ولا مفتاح، ولا كتابة في القاعدة ولا مجلدها', () async {
      if (outRoot == null || outRoot!.isEmpty) {
        markTestSkipped('PERM_REPORT_FIXTURE_OUT غير مضبوط');
        return;
      }
      expect(outRoot!.toLowerCase().replaceAll('/', r'\').startsWith(_fixtureRoot.toLowerCase()), isTrue,
          reason: 'الـfixture تحت $_fixtureRoot فقط');
      if (!await requireSqlCipher()) return;

      final dbFile = await build('seeded', seeded: true);
      final workDir = dbFile.parent;
      final caseDir = workDir.parent;
      final outDir = Directory('${caseDir.path}\\out');
      if (outDir.existsSync()) outDir.deleteSync(recursive: true);

      String snapshot() => [
            for (final e in caseDir.listSync(recursive: true).whereType<File>().where((f) => !f.path.startsWith(outDir.path)).toList()
              ..sort((a, b) => a.path.compareTo(b.path)))
              '${e.path}:${e.lengthSync()}:${_sha(e)}',
          ].join('\n');
      final before = snapshot();
      final mtimeBefore = dbFile.lastModifiedSync();

      final lines = <String>[];
      final code = await runPermissionsReport(
        ['--db', dbFile.path, '--out-dir', outDir.path, '--sql-file', _sqlPath],
        {'QA_SQLCIPHER_KEY': 'raw:$keyHex'},
        log: lines.add,
      );
      expect(code, 0);
      // (د) القاعدة ومجلدها كما هي بالبايت، ولا بقايا مؤقتة.
      expect(snapshot(), before);
      expect(dbFile.lastModifiedSync(), mtimeBefore);
      expect(caseDir.listSync().map((e) => e.path.split('\\').last).where((n) => n.startsWith('.permreport_tmp_')), isEmpty);
      expect(outDir.listSync().map((e) => e.path.split('\\').last).toSet(), {'permissions_report.md', 'permissions_report.csv'});

      // (أ) كما زُرع.
      final md = File('${outDir.path}\\permissions_report.md').readAsStringSync();
      final csv = File('${outDir.path}\\permissions_report.csv').readAsStringSync();
      expect(md, contains('cashier_a'));
      expect(csv, contains('summary,0,cond_grant_rows,6'));
      expect(csv, contains('summary,0,cond_effective_rows,5'));
      expect(csv, contains('summary,0,cond_users,4'));
      expect(csv, contains('summary,0,cond_critical_codes,1'));
      expect(csv, contains('summary,0,individual_deviations,3'));
      expect(csv, contains('summary,0,reps,2'));
      expect(csv, contains('summary,0,unavailable_sections,0'));
      expect(csv, contains('lifted_by_individual_allow'));
      expect(md, contains('SHA-256 قبل = بعد): نعم'));

      // (ب) لا سر ولا مفتاح، لا في الملفين ولا في السطر المطبوع.
      final all = '$md\n$csv\n${lines.join('\n')}';
      for (final secret in [..._secrets, keyHex, 'raw:', 'CLOUDURL']) {
        expect(all.contains(secret), isFalse, reason: secret);
      }
      // السطر الأخير: أعداد فقط، بلا أي اسم مستخدم.
      expect(lines, hasLength(1));
      expect(lines.single, startsWith('PERMISSIONS REPORT OK: cond_grant_rows=6 '));
      for (final name in ['admin_t', 'cashier_a', 'cashier_b', 'old_cashier', 'custom_u']) {
        expect(lines.single.contains(name), isFalse, reason: name);
      }

      // لا كتابة فوق تقرير موجود دون --force.
      final again = await runPermissionsReport(
        ['--db', dbFile.path, '--out-dir', outDir.path, '--sql-file', _sqlPath],
        {'QA_SQLCIPHER_KEY': 'raw:$keyHex'},
        log: lines.add,
      );
      expect(again, 3);

      // مفتاح خاطئ ⇒ رفض (2) بلا مخرجات جديدة.
      final wrongOut = Directory('${caseDir.path}\\out_wrong');
      final wrong = await runPermissionsReport(
        ['--db', dbFile.path, '--out-dir', wrongOut.path, '--sql-file', _sqlPath],
        {'QA_SQLCIPHER_KEY': 'raw:${'0' * 64}'},
        log: lines.add,
      );
      expect(wrong, 2);
      expect(wrongOut.existsSync(), isFalse);

      // مجلد مخرجات داخل مجلد القاعدة مرفوض.
      final inside = await runPermissionsReport(
        ['--db', dbFile.path, '--out-dir', '${workDir.path}\\out', '--sql-file', _sqlPath],
        {'QA_SQLCIPHER_KEY': 'raw:$keyHex'},
        log: lines.add,
      );
      expect(inside, 3);
      expect(snapshot(), before);

      // mutation على المُشغِّل نفسه: UPDATE في ملف الاستعلامات ⇒ رفض (3) قبل فتح القاعدة، ثم يُزال.
      final mutantFile = File('${caseDir.path}\\mutant.sql')..writeAsStringSync('$queriesText\n\n-- Q8 mutant: x\nUPDATE users SET is_active = 0');
      final mutOut = Directory('${caseDir.path}\\out_mutant');
      final mut = await runPermissionsReport(
        ['--db', dbFile.path, '--out-dir', mutOut.path, '--sql-file', mutantFile.path],
        {'QA_SQLCIPHER_KEY': 'raw:$keyHex'},
        log: lines.add,
      );
      expect(mut, 3);
      expect(mutOut.existsSync(), isFalse);
      mutantFile.deleteSync();
      expect(snapshot(), before);
    });

    test('(هـ) القاعدة المشفَّرة الفارغة: يعمل بنجاح وكل الأعداد صفر', () async {
      if (outRoot == null || outRoot!.isEmpty) {
        markTestSkipped('PERM_REPORT_FIXTURE_OUT غير مضبوط');
        return;
      }
      if (!await requireSqlCipher()) return;
      final dbFile = await build('empty', seeded: false);
      final outDir = Directory('${dbFile.parent.parent.path}\\out');
      if (outDir.existsSync()) outDir.deleteSync(recursive: true);
      final lines = <String>[];
      // صيغة --name=value (التي يمرّرها permissions_report.ps1).
      final code = await runPermissionsReport(
        ['--db=${dbFile.path}', '--out-dir=${outDir.path}', '--sql-file=$_sqlPath'],
        {'QA_SQLCIPHER_KEY': 'raw:$keyHex'},
        log: lines.add,
      );
      expect(code, 0);
      expect(lines.single, contains('cond_grant_rows=0 '));
      expect(lines.single, contains('unavailable_sections=0'));
      expect(File('${outDir.path}\\permissions_report.csv').readAsStringSync(), contains('summary,0,active_users,0'));
    });

    test('مسار القاعدة خارج D:\\qa\\ مرفوض (لا فتح لأي قاعدة حقيقية)', () async {
      final lines = <String>[];
      final code = await runPermissionsReport(
        ['--db', r'C:\Users\x\Documents\picpos_unified.db', '--out-dir', '$_fixtureRoot\\never', '--sql-file', _sqlPath],
        {'QA_SQLCIPHER_KEY': 'raw:${'ab' * 32}'},
        log: lines.add,
      );
      expect(code, 3);
      expect(Directory('$_fixtureRoot\\never').existsSync(), isFalse);
    });
  });
}
