// ترحيل 200 ← 201 (`.agents/qa/schema_201_spec_v2.md` §9-أ، §9-ج).
//
// ملفٌّ حقيقيٌّ بشكل v200 (انظر test/helpers/v200_shape_db.dart): جداولُ حجوزاتٍ
// خام بعربونين محتجزين وعربونٍ محتجزٍ بلا طرفٍ وعربونٍ مطبَّقٍ على فاتورة وحجزٍ
// ملغىً بعربونٍ مردود، وصلاحياتُ حجز، وصلاحيةٌ نزعها المشغّل، و«مدير مالي» بلا
// فروعٍ مربوطة، وطلبٌ مفوترٌ وعرضٌ محوَّلٌ ومردودٌ بنصّ الرابط القديم.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix_v201.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/schema_version_limit.dart';
import 'package:picpos_erp/services/role_grant_preflight_service.dart';

import '../helpers/v200_shape_db.dart';

const _retiredTables = [
  'booking_reminders',
  'bookings',
  'booking_services',
  'booking_resources',
  'table_reservations',
];

Future<Set<String>> _columns(AppDatabase db, String table) async =>
    (await db.customSelect('PRAGMA table_info($table)').get())
        .map((r) => r.data['name'] as String)
        .toSet();

Future<bool> _tableExists(AppDatabase db, String table) async =>
    (await db.customSelect(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable<String>(table)],
    ).get())
        .isNotEmpty;

Future<bool> _indexExists(AppDatabase db, String name) async =>
    (await db.customSelect(
      "SELECT 1 FROM sqlite_master WHERE type = 'index' AND name = ?",
      variables: [Variable<String>(name)],
    ).get())
        .isNotEmpty;

Future<int> _count(AppDatabase db, String sql) async =>
    ((await db.customSelect(sql).getSingle()).data.values.first as num).toInt();

Future<Map<int, Set<String>>> _userCodes(AppDatabase db) async {
  final rows = await db.customSelect(
    'SELECT u.id AS uid, p.code AS code FROM users u '
    'JOIN role_permissions rp ON rp.role_id = u.role_id '
    'JOIN permissions p ON p.id = rp.permission_id',
  ).get();
  final out = <int, Set<String>>{};
  for (final r in rows) {
    (out[(r.data['uid'] as num).toInt()] ??= <String>{})
        .add(r.data['code'] as String);
  }
  return out;
}

Future<Set<String>> _roleCodes(AppDatabase db, String role) async => (await db
        .customSelect(
          'SELECT p.code AS code FROM roles r JOIN role_permissions rp ON '
          'rp.role_id = r.id JOIN permissions p ON p.id = rp.permission_id '
          'WHERE r.name = ?',
          variables: [Variable<String>(role)],
        )
        .get())
    .map((r) => r.data['code'] as String)
    .toSet();

/// ما يتغيّر مع الإعدادات/الصفوف عند إعادة التشغيل الثانية.
Future<List<int>> _fingerprintCounts(AppDatabase db) async => [
      for (final t in const [
        'delivery_notes',
        'delivery_note_items',
        'user_branch_permissions',
        'user_branch_access',
        'role_permissions',
        'permissions',
        'settings',
        'sales_invoices',
        'sales_orders',
        'sales_order_items',
        'quotation_items',
        'journal_entries',
        'bookings',
      ])
        await _count(db, 'SELECT COUNT(*) FROM $t'),
    ];

class _Before {
  late int journalCount;
  late List<Object?> partyBalances;
  late Map<int, Set<String>> userCodes;
  late int financeManagerId;
  late int otherManagerId;
  late int branchCount;
  late int invoiceA;
  late int invoiceReturn;
  late int invoiceReturnBroken;
  late int deliveredOrderId;
  late int draftOrderId;
  late int convertedQuotationId;
  late int warehouseBranchId;
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    preMigrationBackupOverride = () async => 'test-no-backup';
  });
  tearDownAll(() => preMigrationBackupOverride = null);

  group('قاعدة جديدة (onCreate)', () {
    late AppDatabase db;
    setUp(() async {
      db = AppDatabase.forTesting();
      await db.customSelect('SELECT 1').get();
    });
    tearDown(() => db.close());

    // نافذة توليد 202 (schema_202_design_v9 §4-ب فحص 22): الرقم رُفع عمداً من
    // 201 إلى 202؛ خطوة 201 نفسها لم تتغيّر.
    test('الإصدار 202 والحدّ المدعوم 202', () async {
      expect(db.schemaVersion, 202);
      expect(kMaxSupportedSchemaVersion, 202);
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.data.values.first, 202);
    });

    test('بلا أيّ جدول حجزٍ، والجداول الجديدة وأعمدتها وفهارسها قائمة',
        () async {
      for (final t in _retiredTables) {
        expect(await _tableExists(db, t), isFalse, reason: t);
      }
      for (final t in const [
        'delivery_notes',
        'delivery_note_items',
        'user_branch_permissions',
      ]) {
        expect(await _tableExists(db, t), isTrue, reason: t);
      }
      for (final e in kV201AddedColumns.entries) {
        expect(await _columns(db, e.key),
            containsAll(e.value.map((c) => c.split(' ').first)),
            reason: e.key);
      }
      for (final i in const [
        'ux_delivery_notes_number',
        'ux_dni_note_item',
        'ux_ubp_user_branch_code',
        'ux_accounts_code',
        'idx_si_sales_order',
        'idx_si_original_invoice',
        'idx_so_quotation',
        'idx_so_converted_invoice',
        'idx_quot_converted_inv',
        'idx_delivery_notes_invoice',
        'idx_dni_note',
        'idx_ubp_user',
      ]) {
        expect(await _indexExists(db, i), isTrue, reason: i);
      }
      expect(await _columns(db, 'lan_paired_devices'),
          contains('last_client_schema'));
    });

    test('الفهارس الفريدة الجزئية تمنع التكرار وتسمح بعد الحذف المنطقي',
        () async {
      final wh = (await db.getDefaultWarehouse())!.id;
      await db.customStatement(
          "INSERT INTO sales_invoices (invoice_number, warehouse_id, user_id, "
          "invoice_date) VALUES ('I-1', ?, 1, 0)",
          [wh]);
      final inv = await _count(db, 'SELECT MAX(id) FROM sales_invoices');
      Future<void> note(String n) => db.customStatement(
            "INSERT INTO delivery_notes (note_number, note_date, invoice_id, "
            "warehouse_id, user_id) VALUES (?, 0, ?, ?, 1)",
            [n, inv, wh],
          );
      await note('DO-0000001');
      await expectLater(note('DO-0000001'), throwsA(anything));
      await db.customStatement(
          "UPDATE delivery_notes SET deleted_at = 1 WHERE note_number = 'DO-0000001'");
      await note('DO-0000001'); // بعد الحذف المنطقي يُسمح
      // قيود الحالة والإلغاء
      await expectLater(
        db.customStatement(
            "INSERT INTO delivery_notes (note_number, note_date, invoice_id, "
            "warehouse_id, user_id, status) VALUES ('X1', 0, ?, ?, 1, 'x')",
            [inv, wh]),
        throwsA(anything),
        reason: 'status CHECK',
      );
      await expectLater(
        db.customStatement(
            "INSERT INTO delivery_notes (note_number, note_date, invoice_id, "
            "warehouse_id, user_id, status) VALUES ('X2', 0, ?, ?, 1, 'delivered')",
            [inv, wh]),
        throwsA(anything),
        reason: 'delivered needs delivered_at',
      );
      await expectLater(
        db.customStatement(
            "INSERT INTO delivery_notes (note_number, note_date, invoice_id, "
            "warehouse_id, user_id, cancelled_at) VALUES ('X3', 0, ?, ?, 1, 5)",
            [inv, wh]),
        throwsA(anything),
        reason: 'cancel needs reason',
      );
    });
  });

  group('ترقية ملف v200 حقيقيّ', () {
    late Directory dir;
    late File file;
    final before = _Before();

    Future<void> buildV200File() async {
      dir = await Directory.systemTemp.createTemp('schema_v200_');
      file = File('${dir.path}/picpos_v200.db');
      final old = AppDatabase.withExecutor(NativeDatabase(file));
      await old.customSelect('SELECT 1').get();

      final wh = (await old.getDefaultWarehouse())!;
      final whId = wh.id;
      final customer = await old.into(old.parties)
          .insert(PartiesCompanion.insert(name: 'عميل الاختبار'));
      final product = await old.insertProduct(
          ProductsCompanion.insert(code: 'V201-1', name: 'صنف'));

      // فروع ومستخدمون: مدير مالي بلا فروع، ومدير فرع بصفٍّ واحد.
      final b2 = await old.into(old.branches)
          .insert(BranchesCompanion.insert(name: 'فرع ثانٍ'));
      await old.into(old.branches)
          .insert(BranchesCompanion.insert(name: 'فرع ثالث'));
      Future<int> roleId(String n) async => (await old.customSelect(
              'SELECT id FROM roles WHERE name = ?',
              variables: [Variable<String>(n)]).getSingle())
          .read<int>('id');
      Future<int> addUser(String name, String role) async {
        await old.customStatement(
            'INSERT INTO users (username, password_hash, display_name, role_id) '
            'VALUES (?, ?, ?, ?)',
            [name, 'x', name, await roleId(role)]);
        return (await old.customSelect('SELECT MAX(id) AS id FROM users')
                .getSingle())
            .read<int>('id');
      }

      before.financeManagerId = await addUser('fm_user', 'مدير مالي');
      before.otherManagerId = await addUser('bm_user', 'مدير فرع');
      await addUser('adv_cashier', 'كاشير متقدم');
      await old.customStatement(
          'INSERT INTO user_branch_access (user_id, branch_id) VALUES (?, ?)',
          [before.otherManagerId, b2]);

      // مبيعات: فاتورة، ومردودان (واحد بنص رابطٍ صالح وآخر بلا أصل)، وطلبان وعرض.
      await old.customStatement(
          "INSERT INTO sales_invoices (invoice_number, warehouse_id, user_id, "
          "invoice_date, customer_id, global_id) "
          "VALUES ('INV-A', ?, 1, 1000, ?, 'gid-inv-a')",
          [whId, customer]);
      before.invoiceA =
          await _count(old, "SELECT id FROM sales_invoices WHERE invoice_number='INV-A'");
      await old.customStatement(
          "INSERT INTO sales_invoices (invoice_number, warehouse_id, user_id, "
          "invoice_date, sale_type, notes) VALUES ('RET-1', ?, 1, 1001, 'return', ?)",
          [whId, 'Return for invoice #99999|gid:gid-inv-a']);
      before.invoiceReturn =
          await _count(old, "SELECT id FROM sales_invoices WHERE invoice_number='RET-1'");
      await old.customStatement(
          "INSERT INTO sales_invoices (invoice_number, warehouse_id, user_id, "
          "invoice_date, sale_type, notes) VALUES ('RET-2', ?, 1, 1002, 'return', "
          "'مرتجع سريع بلا أصل')",
          [whId]);
      before.invoiceReturnBroken =
          await _count(old, "SELECT id FROM sales_invoices WHERE invoice_number='RET-2'");

      await old.customStatement(
          "INSERT INTO sales_orders (order_number, warehouse_id, order_date, "
          "status, converted_to_invoice_id) VALUES ('SO-1', ?, 1000, 'delivered', ?)",
          [whId, before.invoiceA]);
      before.deliveredOrderId =
          await _count(old, "SELECT id FROM sales_orders WHERE order_number='SO-1'");
      await old.customStatement(
          "INSERT INTO sales_orders (order_number, warehouse_id, order_date, "
          "status) VALUES ('SO-2', ?, 1000, 'draft')",
          [whId]);
      before.draftOrderId =
          await _count(old, "SELECT id FROM sales_orders WHERE order_number='SO-2'");
      for (final o in [before.deliveredOrderId, before.draftOrderId]) {
        await old.customStatement(
            'INSERT INTO sales_order_items (order_id, product_id, quantity, '
            'unit_price, total) VALUES (?, ?, 4, 5, 20)',
            [o, product]);
      }
      await old.customStatement(
          "INSERT INTO quotations (quotation_number, warehouse_id, user_id, "
          "quotation_date, status) VALUES ('Q-1', ?, 1, 1000, 'converted')",
          [whId]);
      before.convertedQuotationId =
          await _count(old, "SELECT id FROM quotations WHERE quotation_number='Q-1'");
      await old.customStatement(
          'INSERT INTO quotation_items (quotation_id, product_id, quantity, '
          'unit_price, total) VALUES (?, ?, 7, 5, 35)',
          [before.convertedQuotationId, product]);
      before.warehouseBranchId =
          (await old.customSelect('SELECT branch_id FROM warehouses WHERE id = ?',
                  variables: [Variable<int>(whId)]).getSingle())
              .read<int?>('branch_id') ??
              -1;

      await injectLegacyBookings(old, invoiceId: before.invoiceA);
      await shapePermissionsAsV200(old);
      // نزعٌ صريحٌ من المشغّل: «كاشير متقدم» يفقد pos_discount ولا تُعيده الترقية.
      await old.customStatement(
          'DELETE FROM role_permissions WHERE role_id = (SELECT id FROM roles '
          "WHERE name = 'كاشير متقدم') AND permission_id = "
          "(SELECT id FROM permissions WHERE code = 'pos_discount')");

      await stripToV200(old);

      before.journalCount = await _count(old, 'SELECT COUNT(*) FROM journal_entries');
      before.partyBalances = (await old
              .customSelect('SELECT id, balance FROM parties ORDER BY id')
              .get())
          .map((r) => '${r.data['id']}:${r.data['balance']}')
          .toList();
      before.userCodes = await _userCodes(old);
      before.branchCount = await _count(old, 'SELECT COUNT(*) FROM branches WHERE deleted_at IS NULL');
      await old.close();
    }

    tearDown(() async {
      if (dir.existsSync()) await dir.delete(recursive: true);
    });

    test('anchor: الملف بشكل v200 فعلاً', () async {
      await buildV200File();
      final plain = NativeDatabase(file);
      await plain.ensureOpen(_NoUser());
      final names = (await plain.runSelect(
              "SELECT name FROM sqlite_master WHERE type='table'", const []))
          .map((r) => r['name'])
          .toSet();
      final cols = (await plain.runSelect(
              'PRAGMA table_info(sales_orders)', const []))
          .map((r) => r['name'])
          .toSet();
      final uv = (await plain.runSelect('PRAGMA user_version', const []))
          .first
          .values
          .first;
      await plain.close();
      expect(names, isNot(contains('delivery_notes')));
      expect(names, containsAll(_retiredTables));
      expect(cols, isNot(contains('quotation_id')));
      expect(uv, 200);
    });

    test('الترقية: الجداول والأعمدة وعدم تكرارها عند runOnUpgrade مرتين',
        () async {
      await buildV200File();
      final db = AppDatabase.withExecutor(NativeDatabase(file));
      addTearDown(db.close);
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      // نافذة توليد 202: ملف v200 يُرقّى الآن حتى 202 (خطوة 201 ثم 202).
      expect(v.data.values.first, 202);
      for (final t in const [
        'delivery_notes',
        'delivery_note_items',
        'user_branch_permissions',
      ]) {
        expect(await _tableExists(db, t), isTrue, reason: t);
      }
      var added = 0;
      for (final e in kV201AddedColumns.entries) {
        final names = e.value.map((c) => c.split(' ').first).toList();
        expect(await _columns(db, e.key), containsAll(names), reason: e.key);
        added += names.length;
      }
      expect(added, 39);
      expect(await _columns(db, 'lan_paired_devices'),
          contains('last_client_schema'));

      final once = await _fingerprintCounts(db);
      final settingsOnce = (await db.customSelect(
              "SELECT key, value FROM settings WHERE key LIKE 'v201%' ORDER BY key")
          .get())
          .map((r) => '${r.data['key']}=${r.data['value']}')
          .toList();
      await db.runOnUpgrade(db.createMigrator(), 200, 201);
      await db.runOnUpgrade(db.createMigrator(), 200, 201);
      expect(await _fingerprintCounts(db), once,
          reason: 'إعادة 200→201 مرتين بلا أيّ تكرار');
      final settingsTwice = (await db.customSelect(
              "SELECT key, value FROM settings WHERE key LIKE 'v201%' ORDER BY key")
          .get())
          .map((r) => '${r.data['key']}=${r.data['value']}')
          .toList();
      expect(settingsTwice, settingsOnce);
      for (final i in const [
        'ux_delivery_notes_number',
        'ux_dni_note_item',
        'ux_ubp_user_branch_code',
        'ux_accounts_code',
        'idx_si_sales_order',
        'idx_so_converted_invoice',
      ]) {
        expect(await _indexExists(db, i), isTrue, reason: i);
      }
    });

    test('لا قيود في الترقية: journal_entries وأرصدة الأطراف متساوية', () async {
      await buildV200File();
      final db = AppDatabase.withExecutor(NativeDatabase(file));
      addTearDown(db.close);
      expect(await _count(db, 'SELECT COUNT(*) FROM journal_entries'),
          before.journalCount);
      final after = (await db
              .customSelect('SELECT id, balance FROM parties ORDER BY id')
              .get())
          .map((r) => '${r.data['id']}:${r.data['balance']}')
          .toList();
      expect(after, before.partyBalances);
    });

    test('جداول الحجوزات قائمة بلا DROP والجرد في v201_legacy_deposits_baseline',
        () async {
      await buildV200File();
      final db = AppDatabase.withExecutor(NativeDatabase(file));
      addTearDown(db.close);
      for (final t in _retiredTables) {
        expect(await _tableExists(db, t), isTrue, reason: t);
      }
      expect(await _count(db, 'SELECT COUNT(*) FROM bookings'), 5);
      expect(await db.getSettingValue('v201_retired_tables_pending_drop'), '1');
      final base = jsonDecode(
          (await db.getSettingValue('v201_legacy_deposits_baseline'))!) as Map;
      expect(base['count'], 3,
          reason: 'محتجزان بطرف + محتجزٌ بلا طرف؛ المطبَّق والمردود خارجان');
      expect((base['sum'] as num).toDouble(), closeTo(85.5, 1e-9));
      expect(await db.getSettingValue('v201_legacy_deposits_transfer'), isNull,
          reason: 'لا نسخ عرابين: النقل أداة المشغّل');
    });

    test('الصلاحيات: الحجز يُحذف، الأكواد قبل = بعد عدا الجديدة، والمنزوعة لا تعود',
        () async {
      await buildV200File();
      final db = AppDatabase.withExecutor(NativeDatabase(file));
      addTearDown(db.close);
      final retired = kRetiredBookingCodes.toSet();
      expect(
        await _count(db,
            "SELECT COUNT(*) FROM permissions WHERE code = 'pos_booking' OR code "
            "LIKE 'bookings\\_%' ESCAPE '\\' OR code = 'tables_reserve'"),
        0,
      );
      expect(
        await _count(db,
            'SELECT COUNT(*) FROM role_permissions WHERE permission_id NOT IN '
            '(SELECT id FROM permissions)'),
        0,
        reason: 'لا صفوفَ يتيمة في role_permissions',
      );
      final allV201 = <String>{for (final s in kV201RoleGrants.values) ...s};
      final after = await _userCodes(db);
      for (final e in before.userCodes.entries) {
        expect(after[e.key]!.difference(allV201),
            e.value.difference(retired).difference(allV201),
            reason: 'user ${e.key}: أكواده قبل = بعد عدا الجديدة والمحذوفة');
      }
      final cashier = await _roleCodes(db, 'كاشير متقدم');
      expect(cashier, isNot(contains('pos_discount')),
          reason: 'المنزوعة لا تعود (م-17)');
      expect(await db.getSettingValue(kRoleGrantMatrixFingerprint),
          computeRoleGrantMatrixFingerprint());
      final known = jsonDecode(
          (await db.getSettingValue('v201_known_permission_codes'))!) as List;
      expect(known, containsAll(['delivery_notes_view', 'user_permissions_manage']));
      // المنح الافتراضي المحسوم
      final admin = await _roleCodes(db, 'مدير النظام');
      final branch = await _roleCodes(db, 'مدير فرع');
      expect(admin, containsAll(['sales_orders_approve', 'delivery_notes_cancel',
          'user_permissions_manage']));
      // P-1/6 (قرار الإدارة): لا يُمنح الاسترداد افتراضياً حتى لمدير النظام.
      expect(admin, isNot(contains('customer_refund')));
      expect(branch, contains('sales_orders_approve'));
      expect(branch, isNot(contains('delivery_notes_cancel')));
      expect(branch, isNot(contains('sales_orders_cancel')));
      expect(cashier, contains('quotes_manage'));
      expect(await _roleCodes(db, 'كاشير'), isNot(contains('quotes_manage')));
      expect(await _roleCodes(db, 'كاشير'),
          isNot(contains('sales_orders_approve')));
      expect(
        await _count(db,
            "SELECT COUNT(*) FROM permissions WHERE code LIKE 'customer_advances%'"),
        0,
        reason: 'سقط جدولا السلف فلا أكواد لهما',
      );
    });

    test('م-3: فروع «المدير المالي» قبل = بعد (صفٌّ لكلّ فرع) وغيره لا يتغيّر',
        () async {
      await buildV200File();
      final db = AppDatabase.withExecutor(NativeDatabase(file));
      addTearDown(db.close);
      final fm = await db.customSelect(
        'SELECT branch_id, role_id FROM user_branch_access WHERE user_id = ?',
        variables: [Variable<int>(before.financeManagerId)],
      ).get();
      expect(fm.length, before.branchCount,
          reason: 'وصولُه الحالي (كل الفروع) محفوظٌ بصفوفٍ صريحة');
      expect(fm.every((r) => r.data['role_id'] == null), isTrue);
      expect(await db.getSettingValue('v201_finance_manager_branch_link_done'),
          'true');
      final other = await db.customSelect(
        'SELECT COUNT(*) AS c FROM user_branch_access WHERE user_id = ?',
        variables: [Variable<int>(before.otherManagerId)],
      ).getSingle();
      expect(other.read<int>('c'), 1);
      final adminRows = await db.customSelect(
        'SELECT COUNT(*) AS c FROM user_branch_access WHERE user_id = 1',
      ).getSingle();
      expect(adminRows.read<int>('c'), 0);
    });

    test('ملء البيانات: invoiced_qty وconverted_qty وsales_order_id وoriginal_invoice_id',
        () async {
      await buildV200File();
      final db = AppDatabase.withExecutor(NativeDatabase(file));
      addTearDown(db.close);
      Future<double> q(String sql, int id) async => (await db
              .customSelect(sql, variables: [Variable<int>(id)]).getSingle())
          .read<double>('v');
      expect(
          await q('SELECT invoiced_qty AS v FROM sales_order_items WHERE order_id = ?',
              before.deliveredOrderId),
          4);
      expect(
          await q('SELECT invoiced_qty AS v FROM sales_order_items WHERE order_id = ?',
              before.draftOrderId),
          0);
      expect(
          await q('SELECT converted_qty AS v FROM quotation_items WHERE quotation_id = ?',
              before.convertedQuotationId),
          7);
      expect(
          await q('SELECT sales_order_id AS v FROM sales_invoices WHERE id = ?',
              before.invoiceA),
          before.deliveredOrderId.toDouble());
      expect(
          await q('SELECT original_invoice_id AS v FROM sales_invoices WHERE id = ?',
              before.invoiceReturn),
          before.invoiceA.toDouble(),
          reason: 'المعرّف العالمي في النص يغلب الرقم المحلي القديم');
      final broken = await db.customSelect(
        'SELECT original_invoice_id FROM sales_invoices WHERE id = ?',
        variables: [Variable<int>(before.invoiceReturnBroken)],
      ).getSingle();
      expect(broken.data.values.first, isNull,
          reason: 'لا تطابق وحيد ⇒ يبقى فارغاً');
      final bid = await db.customSelect(
        'SELECT branch_id FROM sales_orders WHERE id = ?',
        variables: [Variable<int>(before.deliveredOrderId)],
      ).getSingle();
      expect(bid.data.values.first,
          before.warehouseBranchId == -1 ? isNull : before.warehouseBranchId);
    });
  });
}

class _NoUser extends QueryExecutorUser {
  @override
  // 200 لا 0: drift يكتب user_version = schemaVersion عند الفتح فكان 0 يمحو
  // ختم الملف قبل قراءته.
  int get schemaVersion => 200;
  @override
  Future<void> beforeOpen(QueryExecutor e, OpeningDetails d) async {}
}
