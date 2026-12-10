// مخطط 201 §9-ج §10 — توافق عميل 200 مع مضيف 201 (جانب المضيف).
//
// ما يُقاس هنا فعلاً (بلا شبكة حقيقية ولا عميل 200 حقيقي):
//  * سحب عميل 200 من مضيف 201: الأعمدة الـ38 الأحدث تُجرَّد، والجداول
//    المتقاعدة الخمسة تُجاب بقائمة فارغة ناجحة (لا 403 ولا خطأ SQL)؛
//  * كتابة عميل 200 (فاتورة/طلب/عرض بحمولة قديمة) تُقبل وتبقى الأعمدة الجديدة
//    فارغة؛
//  * مساران بديلان يردّان 410 `bookings_retired`، وتصنيف رد 4xx عند العميل.
//
// ⚠️ ما لا يُقاس: تعايش جهازين حقيقيين بمزامنة حقيقية، ولا حلقة
// `OfflineSyncWorker.drainOutbox` نفسها (تحتاج ServerProxy حيّاً) — يُقاس
// تصنيفها فقط عبر `isTerminalClientRejection` الذي تستدعيه الحلقة.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/client_schema_gate.dart';
import 'package:picpos_erp/services/server_rejected_exception.dart';
import 'package:picpos_erp/services/sync/retired_sync_tables.dart';

void main() {
  late AppDatabase db;
  late ApiHandler handler;
  late int userId;
  late int warehouseId;
  late int productId;

  const client200 = {'x-client-schema': '200'};

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
    await db.syncDefaultAccounts();
    final roleId = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'compat-200', isSystemRole: const Value(false)));
    userId = await db.createUser(
        username: 'compat200',
        password: 'pw123456',
        displayName: 'compat',
        roleId: roleId);
    for (final code in [
      PermissionCodes.salesCreate,
      PermissionCodes.posPaymentCredit,
      PermissionCodes.salesEdit,
    ]) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(code)))
          .getSingle();
      await db.into(db.rolePermissions).insert(
          RolePermissionsCompanion.insert(roleId: roleId, permissionId: p.id));
    }
    warehouseId = (await db.getDefaultWarehouse())!.id;
    productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'C200-P',
      name: 'compat product',
      salePrice: const Value(10),
      costPrice: const Value(5),
    ));
    await db.adjustStock(
        productId: productId,
        warehouseId: warehouseId,
        quantity: 5,
        type: 'opening_stock',
        unitCost: 5);
    handler = ApiHandler(db);
  });

  tearDown(() => db.close());

  Future<shelf.Response> send(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
    bool withUser = true,
  }) =>
      Future.value(handler.buildRouter().call(shelf.Request(
        method,
        Uri.parse('http://localhost$path'),
        body: body == null ? null : jsonEncode(body),
        headers: {'content-type': 'application/json', ...headers},
        context: {if (withUser) ApiUserCtx.userIdKey: userId},
      )));

  Future<Map<String, dynamic>> bodyOf(shelf.Response r) async =>
      jsonDecode(await r.readAsString()) as Map<String, dynamic>;

  group('سحب عميل 200 من مضيف 201', () {
    test('الجداول المتقاعدة الخمسة تُجاب بقائمة فارغة ناجحة', () async {
      expect(kRetiredSyncTables, hasLength(5));
      for (final withUser in [true, false]) {
        for (final table in kRetiredSyncTables) {
          final r = await send('GET', '/api/sync/pull?table=$table',
              headers: client200, withUser: withUser);
          expect(r.statusCode, 200,
              reason: '$table (withUser=$withUser) must be a quiet 200');
          final b = await bodyOf(r);
          expect(b['rows'], isEmpty, reason: table);
          expect(b['hasMore'], false, reason: table);
          expect(b['count'], 0, reason: table);
          expect(b['serverTime'], isA<int>(), reason: table);
        }
      }
    });

    test('ولا يظهر no such table حتى لو لم يوجد الجدول فعلياً', () async {
      // مضيف 201 جديد: الجداول الخمسة غير موجودة أصلاً (لا تُنشأ في onCreate).
      for (final t in kRetiredSyncTables) {
        final exists = await db.customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name = '$t'")
            .get();
        expect(exists, isEmpty,
            reason: 'الاختبار يفترض مضيفاً جديداً بلا $t');
      }
      final pulled = await send('GET', '/api/sync/pull?table=booking_services',
          headers: client200);
      expect(pulled.statusCode, 200);
    });

    test('جدول مجهول ما زال 403 (لم يتحوّل الحارس إلى فتح عام)', () async {
      final r = await send('GET', '/api/sync/pull?table=no_such_table_xyz',
          headers: client200);
      expect(r.statusCode, 403);
    });

    test('جداول 201 الجديدة تُسحَب بنجاح على مضيف 201 (200 أو أحدث)', () async {
      for (final t in const [
        'delivery_notes',
        'delivery_note_items',
        'user_branch_permissions',
      ]) {
        final r =
            await send('GET', '/api/sync/pull?table=$t', headers: client200);
        expect(r.statusCode, 200, reason: t);
      }
    });

    test('فاتورة البيع: الأعمدة الثلاثة الأحدث مجرَّدة لعميل 200', () async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement(
          "INSERT INTO sales_invoices (id, invoice_number, warehouse_id, "
          "user_id, invoice_date, global_id, last_modified_at, source, "
          "sales_order_id, original_invoice_id) VALUES (8801, 'INV-8801', 1, "
          "1, 1700000000, 'inv-gid-8801', 1700000001, 'desktop', 5, 6)");
      final strip = ClientSchemaGate.columnsAddedAt[201]!['sales_invoices']!;
      expect(strip, {'source', 'sales_order_id', 'original_invoice_id'});

      final old = await bodyOf(await send(
          'GET', '/api/sync/pull?table=sales_invoices',
          headers: client200));
      final oldRow = (old['rows'] as List).single as Map<String, dynamic>;
      expect(oldRow.keys.toSet().intersection(strip), isEmpty);

      final fresh = await bodyOf(await send(
          'GET', '/api/sync/pull?table=sales_invoices',
          headers: {'x-client-schema': '${db.schemaVersion}'}));
      final freshRow = (fresh['rows'] as List).single as Map<String, dynamic>;
      expect(freshRow['source'], 'desktop');
      expect(freshRow['original_invoice_id'], 6);
    });
  });

  group('كتابة عميل 200 بحمولة قديمة', () {
    test('فاتورة بيع: تُقبل والأعمدة الجديدة فارغة', () async {
      final r = await send('POST', '/api/sales', headers: client200, body: {
        'invoiceNumber': 'C200-1',
        'globalId': 'c200-inv-gid',
        'subtotal': 10,
        'discount': 0,
        'tax': 0,
        'total': 10,
        'paid': 10,
        'paymentMethod': 'cash',
        'warehouseId': warehouseId,
        'userId': userId,
        'items': [
          {
            'productId': productId,
            'quantity': 1,
            'unitPrice': 10,
            'discount': 0,
            'total': 10,
            'costPrice': 5,
          },
        ],
      });
      expect(r.statusCode, 200, reason: await r.readAsString());
      final row = await db.customSelect(
          'SELECT source, sales_order_id, original_invoice_id FROM '
          "sales_invoices WHERE global_id = 'c200-inv-gid'").getSingle();
      expect(row.data['sales_order_id'], isNull);
      expect(row.data['original_invoice_id'], isNull);
      // `source`: يختمه المضيف `'desktop'` منذ P3-أ (§10 من schema_201_spec_v2)؛
      // حمولة العميل القديم لا تحمله، وبقية الأعمدة الجديدة تبقى فارغة.
      expect(row.data['source'], 'desktop');
    });

    test('طلب بيع: يُقبل والأعمدة الـ17 والـ4 فارغة/افتراضية', () async {
      final r = await send('POST', '/api/sales-orders',
          headers: client200,
          body: {
            'globalId': 'c200-so-gid',
            'orderDate': '2026-11-20T10:00:00.000',
            'warehouseId': warehouseId,
            'subtotal': 10,
            'total': 10,
            'items': [
              {
                'productId': productId,
                'quantity': 1,
                'unitPrice': 10,
                'total': 10,
              },
            ],
          });
      expect(r.statusCode, 200, reason: await r.readAsString());
      final so = await db.customSelect(
          "SELECT * FROM sales_orders WHERE global_id = 'c200-so-gid'")
          .getSingle();
      for (final c in ClientSchemaGate.columnsAddedAt[201]!['sales_orders']!) {
        if (c == 'prices_include_tax') {
          expect(so.data[c], 0, reason: c);
        } else if (c == 'user_id') {
          // P5-أ: يختم المضيفُ المنشئَ من الجلسة (كان العمودُ لا يُكتب أصلاً،
          // فبطل أساسُ أيّ منعٍ للاعتماد الذاتي في المحرك القادم؛ قرار الشركة
          // م-14). حمولةُ العميل القديم لا تحمله، كما لا تحمل `source` (يختمه
          // المضيف `'desktop'` منذ P3-أ). فالمتوقَّع هنا مستخدمُ الجلسة لا الفراغ.
          expect(so.data[c], userId, reason: 'sales_orders.user_id');
        } else {
          expect(so.data[c], isNull, reason: 'sales_orders.$c');
        }
      }
      final soi = await db.customSelect(
          'SELECT * FROM sales_order_items').getSingle();
      expect(soi.data['unit_name'], isNull);
      expect(soi.data['quantity_in_base'], 1.0);
      expect(soi.data['line_no'], 0);
      expect(soi.data['invoiced_qty'], 0.0);
    });

    test('عرض سعر: يُقبل والأعمدة الـ11 والـ3 فارغة/افتراضية', () async {
      final r = await send('POST', '/api/quotations',
          headers: client200,
          body: {
            'globalId': 'c200-q-gid',
            'quotationNumber': 'Q-C200-1',
            'quotationDate': '2026-11-20T10:00:00.000',
            'warehouseId': warehouseId,
            'userId': userId,
            'subtotal': 10,
            'total': 10,
            'items': [
              {
                'productId': productId,
                'quantity': 1,
                'unitPrice': 10,
                'taxRate': 0,
                'total': 10,
              },
            ],
          });
      expect(r.statusCode, 200, reason: await r.readAsString());
      final q = await db.customSelect(
          "SELECT * FROM quotations WHERE global_id = 'c200-q-gid'")
          .getSingle();
      for (final c in ClientSchemaGate.columnsAddedAt[201]!['quotations']!) {
        if (c == 'prices_valid_until_expiry') {
          expect(q.data[c], 1, reason: c);
        } else if (c == 'prices_include_tax') {
          expect(q.data[c], 0, reason: c);
        } else {
          expect(q.data[c], isNull, reason: 'quotations.$c');
        }
      }
      final qi = await db.customSelect('SELECT * FROM quotation_items').getSingle();
      expect(qi.data['unit_name'], isNull);
      expect(qi.data['converted_qty'], 0.0);
    });
  });

  group('مسارا الحجز البديلان ورد 4xx عند عميل 200', () {
    for (final entry in const {
      '/api/table-reservations': 'table reservation',
      '/api/bookings/apply-deposit': 'apply deposit',
    }.entries) {
      test('POST ${entry.key} ⇒ 410 bookings_retired برسالة عربية', () async {
        final r = await send('POST', entry.key,
            headers: client200, body: {'any': 'payload'});
        expect(r.statusCode, 410);
        final b = await bodyOf(r);
        expect(b['code'], 'bookings_retired');
        expect(b['error'], matches(RegExp(r'[\u0600-\u06FF]')),
            reason: 'الرسالة عربية');
      });
    }

    test('تصنيف 410/403/422 عند العميل: رفض نهائي (يذهب إلى الرسائل الميتة)',
        () {
      // هذه الدالة هي ما تستدعيه `drainOutbox` قبل الإدراج في dead-letter
      // (`isPermanentError` ← `isTerminalClientRejection`).
      for (final status in [403, 410, 422]) {
        final e = Exception('Server error ($status): '
            '${jsonEncode({'error': 'رفض', 'code': 'x'})}');
        expect(isTerminalClientRejection(e), isTrue, reason: '$status');
      }
      // 409 له فرعه الخاص (يُعدّ متزامناً)، و404 قد يكون أباً لم يصل بعد.
      expect(
          isTerminalClientRejection(Exception(
              'Server error (409): ${jsonEncode({'error': 'dup'})}')),
          isFalse);
      expect(
          isTerminalClientRejection(Exception(
              'Server error (404): ${jsonEncode({'error': 'nf'})}')),
          isFalse);
    });
  });
}
