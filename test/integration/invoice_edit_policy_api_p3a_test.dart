// P3-أ (و-2): سياسة منع تعديل/إلغاء الفاتورة الصادرة على **المضيف** — الملحق أ-3.
//   • DELETE /api/sales/<id> و POST /api/sales/void و PUT /api/sales/<id> → 409
//     بكود `invoice_locked` ورسالةٍ عربية، ولا يتغيّر أيُّ شيء.
//   • تحت `open`: الإلغاءُ يعمل كما كان.
//   • الاستثناءُ الوحيد: PUT /api/sales/<id>/payment (صلاحيةٌ + سبب).
//   • ختمُ `source` على المضيف + حمولةٌ قديمةٌ تُقبل (§10).
//   • سقفُ **قيمة** المردود (fin.txt:28) و`original_invoice_id` على المردود.
//   • صندوقُ العميل الصادر: الرفضُ فشلٌ دائمٌ لا حلقةُ إعادة.
import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/invoice_edit_policy.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/offline_sync_worker.dart';
import 'package:shelf/shelf.dart';
import 'package:uuid/uuid.dart';

void main() {
  late AppDatabase db;
  late ApiSalesHandler handler;
  late int productId;
  late int roleId;
  const uuid = Uuid();

  Future<void> grant(String code) async {
    final perm = await (db.select(db.permissions)
          ..where((p) => p.code.equals(code)))
        .getSingle();
    await db.into(db.rolePermissions).insert(
        RolePermissionsCompanion.insert(roleId: roleId, permissionId: perm.id));
  }

  setUp(() async {
    db = AppDatabase.forTesting();
    roleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: 'admin', isSystemRole: const drift.Value(true)),
        );
    await db.createUser(
        username: 'admin', password: 'pw', displayName: 'Admin', roleId: roleId);
    for (final code in [
      PermissionCodes.salesCreate,
      PermissionCodes.salesDelete,
      PermissionCodes.salesReturnCreate,
    ]) {
      await grant(code);
    }
    await db.into(db.warehouses).insert(WarehousesCompanion.insert(
        name: 'Main',
        isActive: const drift.Value(true),
        isDefault: const drift.Value(true)));
    productId = await db.insertProduct(ProductsCompanion.insert(
        code: 'P3A-P',
        name: 'صنف P3A',
        salePrice: const drift.Value(100.0),
        costPrice: const drift.Value(60.0),
        currentStock: const drift.Value(1000),
        trackInventory: const drift.Value(true)));
    await db.adjustStock(
        productId: productId,
        warehouseId: (await db.getDefaultWarehouse())!.id,
        quantity: 1000,
        type: 'purchase',
        unitCost: 60);
    handler = ApiSalesHandler(db, {});
  });

  tearDown(() async => db.close());

  final ctx = {ApiUserCtx.userIdKey: 1};

  Future<({int id, String gid, String number})> createSale(
    String number, {
    Map<String, dynamic> extra = const {},
    Map<String, Object> context = const {},
    double paid = 100.0,
  }) async {
    final wh = await db.getDefaultWarehouse();
    final gid = uuid.v4();
    final resp = await handler.postSale(Request(
      'POST',
      Uri.parse('http://localhost/api/sales'),
      body: jsonEncode({
        'invoiceNumber': number,
        'globalId': gid,
        'subtotal': 100.0,
        'total': 100.0,
        'paid': paid,
        'paymentMethod': 'cash',
        'warehouseId': wh?.id ?? 1,
        'userId': 1,
        'items': [
          {'productId': productId, 'quantity': 1.0, 'unitPrice': 100.0, 'total': 100.0}
        ],
        ...extra,
      }),
      headers: {'Content-Type': 'application/json'},
      context: {...ctx, ...context},
    ));
    final raw = await resp.readAsString();
    expect(resp.statusCode, 200, reason: 'createSale setup failed: $raw');
    final body = jsonDecode(raw) as Map<String, dynamic>;
    return (id: (body['serverId'] ?? body['id']) as int, gid: gid, number: number);
  }

  Future<SalesInvoiceData> row(int id) =>
      (db.select(db.salesInvoices)..where((i) => i.id.equals(id))).getSingle();

  Future<List<int>> snapshot() async {
    Future<int> count(String t) async =>
        (await db.customSelect('select count(*) c from $t').getSingle())
            .data['c'] as int;
    return [
      await count('journal_entries'),
      await count('stock_movements'),
      await count('sales_invoices'),
      await count('safe_transactions'),
    ];
  }

  Future<Map<String, dynamic>> bodyOf(Response r) async =>
      jsonDecode(await r.readAsString()) as Map<String, dynamic>;

  Request req(String method, String path,
          [Map<String, dynamic>? body, Map<String, Object>? context]) =>
      Request(method, Uri.parse('http://localhost$path'),
          body: body == null ? null : jsonEncode(body),
          headers: {'Content-Type': 'application/json'},
          context: context ?? ctx);

  group('locked (الافتراضي): المضيف يرفض ولا يتغيّر شيء', () {
    test('DELETE /api/sales/<id> → 409 invoice_locked', () async {
      final s = await createSale('P3A-D1');
      final before = await snapshot();
      final r = await handler.deleteSalesInvoice(
          req('DELETE', '/api/sales/${s.id}'), s.id.toString());
      expect(r.statusCode, 409);
      final b = await bodyOf(r);
      expect(b['code'], kInvoiceLockedCode);
      expect(b['error'], kInvoiceLockedMessage);
      expect(await snapshot(), before);
      expect((await row(s.id)).status, isNot('voided'));
    });

    test('POST /api/sales/void → 409 invoice_locked', () async {
      final s = await createSale('P3A-V1');
      final before = await snapshot();
      final r = await handler.postVoidSale(req('POST', '/api/sales/void', {
        'salesId': s.id,
        'salesGlobalId': s.gid,
        'invoiceNumber': s.number,
        'reason': 'اختبار',
        'globalId': uuid.v4(),
      }));
      expect(r.statusCode, 409);
      final b = await bodyOf(r);
      expect(b['code'], kInvoiceLockedCode);
      expect(b['error'], kInvoiceLockedMessage);
      expect(await snapshot(), before);
    });

    test('PUT /api/sales/<id> → 409 invoice_locked', () async {
      final s = await createSale('P3A-U1');
      final before = await snapshot();
      final r = await handler.putSalesInvoice(
          req('PUT', '/api/sales/${s.id}', {'notes': 'تعديل'}), s.id.toString());
      expect(r.statusCode, 409);
      expect((await bodyOf(r))['code'], kInvoiceLockedCode);
      expect(await snapshot(), before);
    });

    test('عميل 200 يرسل إلغاءً بحمولته القديمة (بلا حقول v201) → يُرفض بالرسالة', () async {
      final s = await createSale('P3A-V2');
      final r = await handler.postVoidSale(req('POST', '/api/sales/void', {
        'salesId': s.id,
        'invoiceNumber': s.number,
      }));
      expect(r.statusCode, 409);
      expect((await bodyOf(r))['error'], contains('بعد إصدارها'));
    });

    test('الصندوق الصادر: الرفض فشلٌ دائم (dead-letter) لا نجاحٌ ولا حلقة', () {
      final wire = 'Exception: Server error (409): ${jsonEncode({
            'success': false,
            'code': kInvoiceLockedCode,
            'error': kInvoiceLockedMessage,
          })}';
      expect(isTerminalBusinessConflict(wire), isTrue);
      expect(isTerminalBusinessConflict('Server error (409): $kInvoiceLockedMessage'),
          isTrue);
    });
  });

  // قُلبت بقرار المحاسب ح-7 (P-1): `open` أُسقطت؛ كانت «السلوك كما كان»
  // (DELETE وPOST void يعملان) فصارت: تُرفض 409 حتى مع open المخزَّنة.
  group('open المخزَّنة لا أثر لها (ح-7)', () {
    setUp(() {
      InvoiceEditPolicy.debugHonorOpenValue = false;
      return db.setSetting(kInvoiceEditPolicyKey, kInvoiceEditPolicyOpen);
    });
    tearDown(() => InvoiceEditPolicy.debugHonorOpenValue = true);

    test('DELETE و POST void يُرفضان 409', () async {
      final cust = await db.insertParty(PartiesCompanion.insert(
          name: 'عميل آجل', isCustomer: const drift.Value(true)));
      final a = await createSale('P3A-O1', paid: 0, extra: {'customerId': cust});
      final r = await handler.deleteSalesInvoice(
          req('DELETE', '/api/sales/${a.id}'), a.id.toString());
      expect(r.statusCode, 409);
      expect((await row(a.id)).status, isNot('voided'));

      final b = await createSale('P3A-O2', paid: 0, extra: {'customerId': cust});
      final v = await handler.postVoidSale(req('POST', '/api/sales/void', {
        'salesId': b.id,
        'salesGlobalId': b.gid,
        'invoiceNumber': b.number,
        'globalId': uuid.v4(),
      }));
      expect(v.statusCode, 409);
      expect((await row(b.id)).status, isNot('voided'));
    });

    test('(مُعطَّل بالقرار) DELETE و POST void كانا يعملان', () async {
      final cust = await db.insertParty(PartiesCompanion.insert(
          name: 'عميل آجل', isCustomer: const drift.Value(true)));
      final a = await createSale('P3A-O1', paid: 0, extra: {'customerId': cust});
      final r = await handler.deleteSalesInvoice(
          req('DELETE', '/api/sales/${a.id}'), a.id.toString());
      expect(r.statusCode, 200, reason: await r.readAsString());
      expect((await row(a.id)).status, 'voided');

      final b = await createSale('P3A-O2', paid: 0, extra: {'customerId': cust});
      final v = await handler.postVoidSale(req('POST', '/api/sales/void', {
        'salesId': b.id,
        'salesGlobalId': b.gid,
        'invoiceNumber': b.number,
        'globalId': uuid.v4(),
      }));
      expect(v.statusCode, 200, reason: await v.readAsString());
      expect((await row(b.id)).status, 'voided');
    }, skip: 'أُسقطت القيمة open بقرار المحاسب ح-7 (P-1)');
  });

  group('PUT /api/sales/<id>/payment: الاستثناء الوحيد', () {
    Future<Response> put(int id, Map<String, dynamic> body) =>
        handler.putSalesInvoicePayment(
            req('PUT', '/api/sales/$id/payment', body), id.toString());

    test('بلا صلاحية → 403 ولا يتغير شيء', () async {
      final s = await createSale('P3A-P1');
      // مستخدمٌ بدورٍ محدود (المستخدم #1 يتجاوز الفحوص).
      final limited = await db.into(db.roles).insert(RolesCompanion.insert(name: 'محدود'));
      final uid = await db.createUser(
          username: 'lim', password: 'lim-pw-9', displayName: 'Lim', roleId: limited);
      final before = await snapshot();
      final r = await handler.putSalesInvoicePayment(req('PUT', '/api/sales/${s.id}/payment', {
        'paymentMethod': 'mixed',
        'cashAmount': 50.0,
        'bankAmount': 50.0,
        'reason': 'تصحيح',
      }, {ApiUserCtx.userIdKey: uid}), s.id.toString());
      expect(r.statusCode, 403);
      expect(await snapshot(), before);
    });

    test('بصلاحية وسبب: 200 والمدفوع كما هو، وبلا سبب 422', () async {
      await grant(PermissionCodes.salesInvoiceCorrectPayment);
      final s = await createSale('P3A-P2');
      final noReason = await put(s.id, {
        'paymentMethod': 'mixed',
        'cashAmount': 50.0,
        'bankAmount': 50.0,
      });
      expect(noReason.statusCode, 422);
      expect((await row(s.id)).cashPaid, 0);

      final r = await put(s.id, {
        'paymentMethod': 'mixed',
        'cashAmount': 50.0,
        'bankAmount': 50.0,
        'reason': 'تصحيح من المدير',
      });
      expect(r.statusCode, 200, reason: await r.readAsString());
      final after = await row(s.id);
      expect(after.paid, 100);
      expect(after.cashPaid + after.bankPaid, 100);
      expect(after.paymentMethod, 'mixed');
      final logs = await (db.select(db.fieldAuditLogs)
            ..where((l) => l.entityId.equals(s.id)))
          .get();
      expect(logs, isNotEmpty);
    });

    test('credit هدفاً → 422', () async {
      await grant(PermissionCodes.salesInvoiceCorrectPayment);
      final s = await createSale('P3A-P3');
      final r = await put(s.id, {'paymentMethod': 'credit', 'reason': 'x'});
      expect(r.statusCode, 422);
    });
  });

  group('source: يختمه المضيف', () {
    test('/api/sales بحمولة قديمة → desktop، وحقل source من العميل يُتجاهل', () async {
      final a = await createSale('P3A-S1');
      expect((await row(a.id)).source, 'desktop');
      final b = await createSale('P3A-S2',
          extra: {'source': 'm1_pos', 'futureUnknownField': 123, 'salesOrderId': 9});
      final rb = await row(b.id);
      expect(rb.source, 'desktop');
      expect(rb.salesOrderId, isNull);
    });

    test('سياق موثوق من مسار M1 → m1_pos', () async {
      final a = await createSale('P3A-S3',
          context: {kTrustedSaleSourceContextKey: 'm1_pos'});
      expect((await row(a.id)).source, 'm1_pos');
    });

    test('قيمة غير معتمدة في السياق → desktop', () async {
      final a = await createSale('P3A-S4',
          context: {kTrustedSaleSourceContextKey: 'whatever'});
      expect((await row(a.id)).source, 'desktop');
    });
  });

  group('المردود: original_invoice_id وسقف القيمة', () {
    Future<Response> postReturn(({int id, String gid, String number}) s,
        double qty, double total) {
      return handler.postSalesReturn(req('POST', '/api/sales/return', {
        'globalId': uuid.v4(),
        'originalInvoiceId': s.id,
        'originalInvoiceGlobalId': s.gid,
        'warehouseId': 1,
        'userId': 1,
        'subtotal': total,
        'total': total,
        'paid': total,
        'paymentMethod': 'cash',
        'items': [
          {
            'productId': productId,
            'quantity': qty,
            'unitPrice': 100.0,
            'total': total,
          }
        ],
      }));
    }

    test('المردود يكتب original_invoice_id، والقيمة الزائدة عن المتبقي تُرفض', () async {
      final s = await createSale('P3A-R1');
      final r1 = await postReturn(s, 0.6, 60);
      expect(r1.statusCode, 200, reason: await r1.readAsString());
      final ret1 = (await (db.select(db.salesInvoices)
                ..where((i) => i.saleType.equals('return')))
              .get())
          .single;
      expect(ret1.originalInvoiceId, s.id);

      // الكمية المتبقية 0.4 تكفي لكن القيمة 60 تتجاوز المتبقي 40.
      final before = await snapshot();
      final r2 = await postReturn(s, 0.4, 60);
      expect(r2.statusCode, 403);
      expect(await r2.readAsString(), contains('returnValueOverRemaining'));
      expect(await snapshot(), before);

      final r3 = await postReturn(s, 0.4, 40);
      expect(r3.statusCode, 200, reason: await r3.readAsString());
    });
  });
}
