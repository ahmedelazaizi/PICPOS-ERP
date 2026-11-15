// ═══════════════════════════════════════════════════════════════════════════
// متطلبات العميل 2026-07-25 · م4 · البند 5 — «عند عمل مشتريات يقبل رقم
// الفاتورة في شكل متشابه (يقبل نفس الرقم لأكثر من فاتورة)».
// ═══════════════════════════════════════════════════════════════════════════
//
// Owner decision / DEFECT-032: supplier invoice references are stored separately
// from the internal PINV serial. Repeated supplier references are permitted with
// a warning; no schema change or uniqueness constraint is introduced.
// ═══════════════════════════════════════════════════════════════════════════

import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_purchase_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';

void main() {
  late AppDatabase db;
  late int warehouseId;
  late int supplierA;
  late int supplierB;
  late int productId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();

    warehouseId = await db
        .into(db.warehouses)
        .insert(
          WarehousesCompanion.insert(
            name: 'مخزن م4',
            globalId: const Value('gid-wh-m4'),
          ),
        );
    supplierA = await db
        .into(db.parties)
        .insert(
          PartiesCompanion.insert(
            name: 'مورد أ',
            isSupplier: const Value(true),
            globalId: const Value('gid-sup-m4-a'),
          ),
        );
    supplierB = await db
        .into(db.parties)
        .insert(
          PartiesCompanion.insert(
            name: 'مورد ب',
            isSupplier: const Value(true),
            globalId: const Value('gid-sup-m4-b'),
          ),
        );
    productId = await db.insertProduct(
      ProductsCompanion.insert(
        code: 'M4-1',
        name: 'صنف م4',
        trackInventory: const Value(true),
      ),
    );
  });

  tearDown(() async => db.close());

  Future<int> createPurchase({
    required int supplierId,
    String? supplierInvoiceNumber,
  }) => db.createPurchaseInvoice(
    supplierId: supplierId,
    warehouseId: warehouseId,
    paid: 0.0,
    paymentMethod: 'credit',
    supplierInvoiceNumber: supplierInvoiceNumber,
    items: [
      PurchaseInvoiceItemsCompanion.insert(
        invoiceId: 0,
        productId: productId,
        quantity: 1,
        unitCost: 100,
        total: 100,
      ),
    ],
  );

  test('مرجع المورد المكرر يُقبل وتظل الأرقام الداخلية مستقلة', () async {
    final firstId = await createPurchase(
      supplierId: supplierA,
      supplierInvoiceNumber: 'INV-2026-001',
    );
    final secondId = await createPurchase(
      supplierId: supplierA,
      supplierInvoiceNumber: 'INV-2026-001',
    );
    final first = await db.getPurchaseInvoiceById(firstId);
    final second = await db.getPurchaseInvoiceById(secondId);
    expect(first!.invoiceNumber, startsWith('PINV-'));
    expect(second!.invoiceNumber, startsWith('PINV-'));
    expect(second.invoiceNumber, isNot(first.invoiceNumber));
    expect(first.supplierInvoiceNumber, 'INV-2026-001');
    expect(second.supplierInvoiceNumber, 'INV-2026-001');
  });

  test('نفس الرقم لموردين مختلفين مسموح — التفرّد لكل مورد لا عام', () async {
    await createPurchase(supplierId: supplierA, supplierInvoiceNumber: '1001');
    await createPurchase(supplierId: supplierB, supplierInvoiceNumber: '1001');

    final count = await db
        .customSelect(
          "SELECT COUNT(*) AS n FROM purchase_invoices "
          "WHERE supplier_invoice_number = '1001'",
        )
        .getSingle();
    expect(
      (count.data['n'] as num).toInt(),
      2,
      reason: 'تفرّد عام كان سيكسر بيانات مشروعة',
    );
  });

  test('ترك رقم فاتورة المورد فارغاً لا يمنع فواتير متعددة', () async {
    await createPurchase(supplierId: supplierA);
    await createPurchase(supplierId: supplierA);
    await createPurchase(supplierId: supplierA, supplierInvoiceNumber: '');

    final count = await db
        .customSelect('SELECT COUNT(*) AS n FROM purchase_invoices')
        .getSingle();
    expect(
      (count.data['n'] as num).toInt(),
      3,
      reason: 'الأرقام المولَّدة تلقائياً لا تخضع لفحص التفرّد',
    );
  });

  test('تعديل الفاتورة بنفس رقمها لا يعتبرها مكرّرة لنفسها', () async {
    final invoiceId = await createPurchase(
      supplierId: supplierA,
      supplierInvoiceNumber: 'EDIT-1',
    );
    final adminId =
        (await db
                .customSelect(
                  "SELECT id FROM users WHERE username = 'admin' LIMIT 1",
                )
                .getSingle())
            .read<int>('id');

    // إعادة الحفظ بنفس الرقم يجب أن تنجح — الفحص يستثني الصف نفسه.
    await db.updatePurchaseInvoice(
      invoiceId: invoiceId,
      supplierId: supplierA,
      warehouseId: warehouseId,
      paid: 0.0,
      paymentMethod: 'credit',
      supplierInvoiceNumber: 'EDIT-1',
      userId: adminId,
      items: [
        PurchaseInvoiceItemsCompanion.insert(
          invoiceId: invoiceId,
          productId: productId,
          quantity: 2,
          unitCost: 100,
          total: 200,
        ),
      ],
    );

    final inv = await (db.select(
      db.purchaseInvoices,
    )..where((p) => p.id.equals(invoiceId))).getSingle();
    expect(inv.total, closeTo(200, 0.001), reason: 'التعديل نجح');
  });

  test('التعديل إلى مرجع مستخدم لا يبدّل الرقم الداخلي ولا يُحظر', () async {
    await createPurchase(supplierId: supplierA, supplierInvoiceNumber: 'TAKEN');
    final second = await createPurchase(
      supplierId: supplierA,
      supplierInvoiceNumber: 'FREE',
    );
    final adminId =
        (await db
                .customSelect(
                  "SELECT id FROM users WHERE username = 'admin' LIMIT 1",
                )
                .getSingle())
            .read<int>('id');

    final oldInternal = (await db.getPurchaseInvoiceById(
      second,
    ))!.invoiceNumber;
    await db.updatePurchaseInvoice(
      invoiceId: second,
      supplierId: supplierA,
      warehouseId: warehouseId,
      paid: 0.0,
      paymentMethod: 'credit',
      supplierInvoiceNumber: 'TAKEN',
      userId: adminId,
      items: [
        PurchaseInvoiceItemsCompanion.insert(
          invoiceId: second,
          productId: productId,
          quantity: 1,
          unitCost: 100,
          total: 100,
        ),
      ],
    );
    final updated = await db.getPurchaseInvoiceById(second);
    expect(updated!.invoiceNumber, oldInternal);
    expect(updated.supplierInvoiceNumber, 'TAKEN');
  });

  test('الخادم يرجع الرقمين ويحذر من مرجع المورد المكرر دون رفضه', () async {
    final handler = ApiPurchaseHandler(db, {});

    Future<shelf.Response> post(String gid, String supplierInvoiceNo) =>
        handler.postPurchase(
          shelf.Request(
            'POST',
            Uri.parse('http://localhost:8080/api/purchases'),
            body: json.encode({
              'globalId': gid,
              'supplierId': supplierA,
              'supplierGlobalId': 'gid-sup-m4-a',
              'warehouseId': warehouseId,
              'paid': 0,
              'paymentMethod': 'credit',
              'supplierInvoiceNumber': supplierInvoiceNo,
              'items': [
                {
                  'productId': productId,
                  'quantity': 1,
                  'unitCost': 100,
                  'total': 100,
                },
              ],
            }),
            context: {ApiUserCtx.userIdKey: 1},
          ),
        );

    final first = await post('gid-pur-m4-1', 'SRV-001');
    expect(first.statusCode, 200);
    final firstBody =
        json.decode(await first.readAsString()) as Map<String, dynamic>;
    expect(firstBody['invoiceNumber'], startsWith('PINV-'));
    expect(firstBody['supplierInvoiceNumber'], 'SRV-001');
    expect(firstBody['duplicateSupplierInvoiceNumber'], isFalse);

    // Replaying the same globalId remains idempotent.
    final replay = await post('gid-pur-m4-1', 'SRV-001');
    expect(
      replay.statusCode,
      200,
      reason: 'إعادة المحاولة على نفس globalId ليست تعارضاً',
    );

    // A different invoice with the same supplier reference is accepted and flagged.
    final duplicate = await post('gid-pur-m4-2', 'SRV-001');
    expect(duplicate.statusCode, 200);
    final duplicateBody =
        json.decode(await duplicate.readAsString()) as Map<String, dynamic>;
    expect(duplicateBody['invoiceNumber'], startsWith('PINV-'));
    expect(duplicateBody['supplierInvoiceNumber'], 'SRV-001');
    expect(duplicateBody['duplicateSupplierInvoiceNumber'], isTrue);

    final getResponse = await ApiHandler(db).buildRouter().call(
      shelf.Request(
        'GET',
        Uri.parse('http://localhost/api/purchases'),
        context: {ApiUserCtx.userIdKey: 1},
      ),
    );
    expect(getResponse.statusCode, 200);
    final getBody =
        json.decode(await getResponse.readAsString()) as Map<String, dynamic>;
    final fetched = (getBody['purchases'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((row) => row['globalId'] == 'gid-pur-m4-2');
    expect(fetched['invoiceNumber'], duplicateBody['invoiceNumber']);
    expect(fetched['supplierInvoiceNumber'], 'SRV-001');

    final editResponse = await handler.putPurchase(
      shelf.Request(
        'PUT',
        Uri.parse(
          'http://localhost:8080/api/purchases/${duplicateBody['serverId']}',
        ),
        body: json.encode({
          'supplierId': supplierA,
          'warehouseId': warehouseId,
          'paid': 0,
          'paymentMethod': 'credit',
          'supplierInvoiceNumber': 'SRV-001',
          'items': [
            {
              'productId': productId,
              'quantity': 1,
              'unitCost': 100,
              'total': 100,
            },
          ],
        }),
        context: {ApiUserCtx.userIdKey: 1},
      ),
      '${duplicateBody['serverId']}',
    );
    expect(editResponse.statusCode, 200);
    final editBody =
        json.decode(await editResponse.readAsString()) as Map<String, dynamic>;
    expect(editBody['invoiceNumber'], duplicateBody['invoiceNumber']);
    expect(editBody['supplierInvoiceNumber'], 'SRV-001');
    expect(editBody['duplicateSupplierInvoiceNumber'], isTrue);
  });

  test('الفاتورة الملغاة لا تحجز رقمها', () async {
    final invoiceId = await createPurchase(
      supplierId: supplierA,
      supplierInvoiceNumber: 'VOIDED-1',
    );
    await (db.update(db.purchaseInvoices)..where((p) => p.id.equals(invoiceId)))
        .write(const PurchaseInvoicesCompanion(isDeleted: Value(true)));

    // إعادة استخدام رقم فاتورة محذوفة يجب أن تنجح.
    await createPurchase(
      supplierId: supplierA,
      supplierInvoiceNumber: 'VOIDED-1',
    );

    final live = await db
        .customSelect(
          "SELECT COUNT(*) AS n FROM purchase_invoices "
          "WHERE supplier_invoice_number = 'VOIDED-1' AND is_deleted = 0",
        )
        .getSingle();
    expect((live.data['n'] as num).toInt(), 1);
  });
}
