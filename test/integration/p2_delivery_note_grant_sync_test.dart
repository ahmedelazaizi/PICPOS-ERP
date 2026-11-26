// مخطط 201 §2-ج §3-د — تسجيل الجداول الثلاثة في المزامنة، سحبٌ حقيقي من مضيف
// إلى عميل 201: صف إذن تسليم وسطره ومنحة مستخدم/فرع تصل العميلَ بالإشارة
// نفسها (`global_id` و`last_modified_at`) وبلا خطأ مفتاح أجنبي.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/delivery_note_service.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/id_namespace_service.dart';

const _three = ['delivery_notes', 'delivery_note_items', 'user_branch_permissions'];

Future<void> _seedParents(AppDatabase db) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');
  await db.customStatement(
      "INSERT OR IGNORE INTO branches (id, name) VALUES (2, 'فرع ثانٍ')");
  await db.customStatement(
      'INSERT INTO sales_invoices (id, invoice_number, warehouse_id, user_id, '
      "invoice_date, global_id) VALUES (9001, 'INV-9001', 1, 1, 1700000000, "
      "'inv-9001')");
  await db.customStatement(
      'INSERT INTO sales_invoice_items (id, invoice_id, product_id, quantity, '
      'unit_price, total) VALUES (9101, 9001, 1, 5, 10, 50)');
  await db.customStatement('PRAGMA foreign_keys = ON');
}

void main() {
  late AppDatabase host;
  late AppDatabase client;
  late ApiHandler handler;

  setUp(() async {
    host = AppDatabase.forTesting();
    client = AppDatabase.forTesting();
    // مضيف وعميل بأبوين متطابقين (الفاتورة وسطرها) كما بعد سحب سابق.
    for (final db in [host, client]) {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement(
          "INSERT OR IGNORE INTO products (id, code, name) VALUES (1, 'P1', 'p')");
      await _seedParents(db);
    }
    handler = ApiHandler(host);
    DeltaPullService.instance.initialize(client);
  });

  tearDown(() async {
    await host.close();
    await client.close();
  });

  Future<List<Map<String, dynamic>>> pull(String qs) async {
    final r = await Future.value(handler.buildRouter().call(shelf.Request(
      'GET',
      Uri.parse('http://localhost/api/sync/pull?$qs'),
      headers: {'x-client-schema': '${host.schemaVersion}'},
      context: {ApiUserCtx.userIdKey: 1},
    )));
    final text = await r.readAsString();
    expect(r.statusCode, 200, reason: text);
    final b = jsonDecode(text) as Map<String, dynamic>;
    return (b['rows'] as List).cast<Map<String, dynamic>>();
  }

  test('الجداول الثلاثة تُسحَب بالترتيب: آباؤها قبلها في pullTables', () {
    const order = DeltaPullService.pullTables;
    int at(String t) => order.indexOf(t);
    for (final t in _three) {
      expect(at(t), greaterThanOrEqualTo(0), reason: '$t في pullTables');
      expect(IdNamespaceService.namespacedTables, contains(t));
      expect(DeltaPullService.deltaOnlyTables, contains(t));
    }
    expect(at('delivery_notes'), greaterThan(at('sales_invoices')));
    expect(at('delivery_notes'), greaterThan(at('employees')));
    expect(at('delivery_note_items'), greaterThan(at('delivery_notes')));
    expect(at('delivery_note_items'), greaterThan(at('sales_invoice_items')));
    expect(at('user_branch_permissions'), greaterThan(at('users')));
    expect(at('user_branch_permissions'), greaterThan(at('branches')));
    // بيانات عمل: الإذن وسطره في قائمة المنع التعاملية؛ المنحة لا.
    expect(DeltaPullService.branchScopedPullTables,
        containsAll(['delivery_notes', 'delivery_note_items']));
    expect(DeltaPullService.branchScopedPullTables,
        isNot(contains('user_branch_permissions')));
  });

  test('إذن تسليم وسطره ومنحة: تصل العميل بالإشارة نفسها وبلا خطأ FK', () async {
    await host.customStatement(
        'INSERT INTO delivery_notes (id, note_number, note_date, invoice_id, '
        'warehouse_id, branch_id, status, user_id, global_id, '
        'last_modified_at) VALUES (9201, \'DO-0000001\', 1700000100, 9001, '
        "1, 1, 'not_delivered', 1, 'dn-9201', 1700000200)");
    await host.customStatement(
        'INSERT INTO delivery_note_items (id, note_id, invoice_item_id, '
        'product_id, ordered_qty, qty, global_id, last_modified_at) VALUES '
        "(9301, 9201, 9101, 1, 5, 3, 'dni-9301', 1700000201)");
    await host.customStatement(
        'INSERT INTO user_branch_permissions (id, user_id, branch_id, '
        "permission_code, effect, global_id, last_modified_at) VALUES "
        "(9401, 1, 1, 'sales_edit', 'allow', 'ubp-9401', 1700000202)");

    for (final t in _three) {
      final rows = await pull('table=$t');
      expect(rows, hasLength(1), reason: t);
      await DeltaPullService.instance.upsertRowForTest(t, rows.single);
    }

    final dn = await client
        .customSelect("SELECT * FROM delivery_notes WHERE id = 9201")
        .getSingle();
    expect(dn.data['global_id'], 'dn-9201');
    expect(dn.data['last_modified_at'], 1700000200);
    expect(dn.data['invoice_id'], 9001);
    final dni = await client
        .customSelect('SELECT * FROM delivery_note_items WHERE id = 9301')
        .getSingle();
    expect(dni.data['global_id'], 'dni-9301');
    expect(dni.data['last_modified_at'], 1700000201);
    expect(dni.data['qty'], 3.0);
    final ubp = await client
        .customSelect('SELECT * FROM user_branch_permissions WHERE id = 9401')
        .getSingle();
    expect(ubp.data['global_id'], 'ubp-9401');
    expect(ubp.data['permission_code'], 'sales_edit');
    expect(ubp.data['effect'], 'allow');
    expect(ubp.data['last_modified_at'], 1700000202);

    final fk = await client.customSelect('PRAGMA foreign_key_check').get();
    expect(fk, isEmpty, reason: 'لا صفوف يتيمة بعد السحب');
  });

  test('P3-ج1: إذنٌ صادرٌ ثم مؤكَّدٌ بالخدمة على المضيف يصل العميلَ دلتا، بلا صفٍّ في الصندوق الصادر',
      () async {
    final svc = DeliveryNoteService(host);
    final issued = await svc.issue(
      userId: 1,
      invoiceId: 9001,
      lines: [DeliveryIssueLine(9101, 3)],
      notes: 'ملاحظة',
    );
    expect(issued['noteNumber'], 'DO-0000001');

    Future<void> syncBoth() async {
      for (final t in ['delivery_notes', 'delivery_note_items']) {
        for (final row in await pull('table=$t')) {
          await DeltaPullService.instance.upsertRowForTest(t, row);
        }
      }
    }

    await syncBoth();
    var dn = await client.customSelect('SELECT * FROM delivery_notes').getSingle();
    expect(dn.data['note_number'], 'DO-0000001');
    expect(dn.data['status'], 'not_delivered');
    expect(dn.data['notes'], 'ملاحظة');
    expect(dn.data['invoice_id'], 9001);
    var dni =
        await client.customSelect('SELECT * FROM delivery_note_items').getSingle();
    expect(dni.data['qty'], 3.0);
    expect(dni.data['invoice_item_id'], 9101);

    // التأكيدُ على المضيف يصل العميلَ بإبدالٍ بسيط (الصفُّ نفسُه بحالته الجديدة).
    await svc.confirm(userId: 1, noteId: issued['id'] as int);
    await syncBoth();
    dn = await client.customSelect('SELECT * FROM delivery_notes').getSingle();
    expect(dn.data['status'], 'delivered');
    expect(dn.data['delivered_at'], isNotNull);
    expect(await client.customSelect('SELECT COUNT(*) AS c FROM delivery_notes').getSingle()
        .then((r) => r.data['c']), 1);

    // ثمّ إلغاءُ إذنٍ ثانٍ غير مسلَّم: أعمدةُ الإلغاء تصل والحالةُ تبقى not_delivered.
    final second = await svc.issue(
      userId: 1,
      invoiceId: 9001,
      lines: [DeliveryIssueLine(9101, 1)],
    );
    await svc.cancel(userId: 1, noteId: second['id'] as int, reason: 'خطأ');
    await syncBoth();
    final cancelled = await client
        .customSelect("SELECT * FROM delivery_notes WHERE note_number = 'DO-0000002'")
        .getSingle();
    expect(cancelled.data['status'], 'not_delivered');
    expect(cancelled.data['cancelled_at'], isNotNull);
    expect(cancelled.data['cancel_reason'], 'خطأ');

    // الكتابةُ على المضيف فقط: لا صفَّ في الصندوق الصادر على أيٍّ من الطرفين.
    expect(await host.select(host.syncOutbox).get(), isEmpty);
    expect(await client.select(client.syncOutbox).get(), isEmpty);
    final fk = await client.customSelect('PRAGMA foreign_key_check').get();
    expect(fk, isEmpty);
  });

  test('إذن التسليم يُقصّ بالفرع (مع بقاء الصف بلا فرع) والمنحة بلا قصّ',
      () async {
    Future<void> note(int id, int? branch) => host.customStatement(
        'INSERT INTO delivery_notes (id, note_number, note_date, invoice_id, '
        'warehouse_id, branch_id, status, user_id, global_id, '
        'last_modified_at) VALUES (?, ?, 1700000100, 9001, 1, ?, '
        "'not_delivered', 1, ?, 1700000200)",
        [id, 'DO-$id', branch, 'dn-$id']);
    await note(9211, 1);
    await note(9212, 2);
    await note(9213, null);
    await host.customStatement(
        'INSERT INTO user_branch_permissions (id, user_id, branch_id, '
        "permission_code, effect, global_id, last_modified_at) VALUES "
        "(9411, 1, 2, 'sales_edit', 'deny', 'ubp-9411', 1700000202)");

    final b1 = await pull('table=delivery_notes&branch_id=1');
    expect(b1.map((r) => r['id']).toSet(), {9211, 9213},
        reason: 'فرع 1 + صف بلا فرع، لا فرع 2');
    final all = await pull('table=delivery_notes');
    expect(all, hasLength(3));
    // المنحة لفرع 2 تصل جهاز فرع 1 (كل جهاز يحتاجها للإنفاذ).
    final grants = await pull('table=user_branch_permissions&branch_id=1');
    expect(grants.map((r) => r['id']), [9411]);
  });
}
