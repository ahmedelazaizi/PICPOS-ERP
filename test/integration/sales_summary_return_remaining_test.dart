import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late int warehouseId;
  late int userId;
  var sequence = 0;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    warehouseId = (await db.getDefaultWarehouse())!.id;
    final roleId = await db
        .into(db.roles)
        .insert(
          RolesCompanion.insert(
            name:
                'remaining_test_role_${DateTime.now().microsecondsSinceEpoch}',
            isSystemRole: const Value(false),
          ),
        );
    userId = await db.createUser(
      username: 'remaining_${DateTime.now().microsecondsSinceEpoch}',
      password: 'test-password-1',
      displayName: 'Remaining test',
      roleId: roleId,
    );
  });

  tearDown(() => db.close());

  Future<int> invoice({
    required String number,
    required double total,
    required double paid,
    String paymentMethod = 'cash',
    String saleType = 'sale',
    String? notes,
  }) async {
    final id = await db.createSalesInvoice(
      invoiceNumber: '$number-${sequence++}',
      // CASH-1: بيعٌ عليه باقٍ يلزمه عميلٌ مسجَّل.
      customerId: saleType != 'return' && paid < total
          ? await db
              .into(db.parties)
              .insert(PartiesCompanion.insert(name: 'عميل آجل'))
          : null,
      warehouseId: warehouseId,
      userId: userId,
      subtotal: total,
      discount: 0,
      tax: 0,
      total: total,
      paid: paid,
      paymentMethod: paymentMethod,
      saleType: saleType,
      notes: notes,
      deferAutoPost: true,
      items: const [],
    );
    return id;
  }

  // [refunded]: ما رُدّ نقداً من المستند (`paid`)؛ والباقي ينزل من ذمّة الأصل.
  Future<int> linkedReturn(int originalId, double total,
      {double? refunded}) async {
    final id = await invoice(
      number: 'SRET',
      total: total,
      paid: refunded ?? total,
      saleType: 'return',
      // Deliberately use the persisted original_invoice_id path used by
      // quick-return documents, not the older notes-based server link.
      notes: 'Quick return',
    );
    await (db.update(db.salesInvoices)..where((s) => s.id.equals(id))).write(
      SalesInvoicesCompanion(originalInvoiceId: Value(originalId)),
    );
    return id;
  }

  Future<SalesInvoiceSummary> summary() => db.getSalesInvoiceSummary(
    from: DateTime.now().subtract(const Duration(days: 1)),
    to: DateTime.now().add(const Duration(days: 1)),
  );

  Future<void> setStatus(int invoiceId, String status) async {
    await (db.update(db.salesInvoices)..where((s) => s.id.equals(invoiceId)))
        .write(SalesInvoicesCompanion(status: Value(status)));
  }

  test('مدفوع نقداً مع مرتجع جزئي نقدي يبقى المتبقي صفراً', () async {
    final original = await invoice(
      number: 'SINV-CASH-PART',
      total: 10,
      paid: 10,
    );
    await setStatus(original, 'partial_return');
    await linkedReturn(original, 5);

    final result = await summary();
    expect(result.totalRemaining, 0.000);
    expect(result.refunded, 5.000);
  });

  test('آجل غير مسدد مع مرتجع جزئي ينقص المتبقي بقيمة المرتجع', () async {
    final original = await invoice(
      number: 'SINV-CREDIT-OPEN',
      total: 10,
      paid: 0,
      paymentMethod: 'credit',
    );
    await setStatus(original, 'partial_return');
    // لم يُقبض من الأصل شيء، فلا نقدَ يُردّ: الخمسةُ كلُّها على الحساب،
    // والمتبقي = 10 − 0 مقبوض − 5 = 5.
    await linkedReturn(original, 5, refunded: 0);

    final result = await summary();
    expect(result.totalRemaining, 5.000);
    expect(result.refunded, 0.000);
  });

  test('سداد آجل مخصص مع مرتجع نقدي جزئي يعيد المتبقي إلى صفر', () async {
    final customerId = await db.insertParty(
      PartiesCompanion.insert(
        name: 'Remaining customer',
        isCustomer: const Value(true),
      ),
    );
    final cashId = await invoice(number: 'SINV-1', total: 10, paid: 10);
    final creditId = await invoice(
      number: 'SINV-2',
      total: 5,
      paid: 0,
      paymentMethod: 'credit',
    );
    await (db.update(db.salesInvoices)..where((s) => s.id.equals(creditId)))
        .write(SalesInvoicesCompanion(customerId: Value(customerId)));
    final safeId = (await db.getDefaultSafeByType('cash'))!.id;
    final receiptId = await db.createReceiptVoucher(
      amount: 5,
      category: 'sales',
      partyId: customerId,
      safeId: safeId,
      userId: userId,
    );
    final receipt = await (db.select(
      db.safeTransactions,
    )..where((t) => t.id.equals(receiptId))).getSingle();
    await db.recordVoucherAllocations(
      paymentNumber: receipt.voucherNumber,
      paymentDate: receipt.createdAt,
      amount: 5,
      paymentMethod: 'cash',
      safeId: safeId,
      paymentType: 'receipt',
      partyId: customerId,
      userId: userId,
      safeTransactionId: receiptId,
      allocations: [(invoiceType: 'sales', invoiceId: creditId, amount: 5)],
    );
    await setStatus(cashId, 'partial_return');
    await linkedReturn(cashId, 5);

    final result = await summary();
    expect(result.totalAmount, 15.000);
    expect(result.totalPaid, 15.000);
    expect(result.totalReturns, 5.000);
    expect(result.refunded, 5.000);
    expect(result.totalRemaining, 0.000);
  });

  test('مرتجع كامل لفاتورة نقدية مدفوعة لا ينتج متبقياً سالباً', () async {
    final original = await invoice(
      number: 'SINV-CASH-FULL',
      total: 10,
      paid: 10,
    );
    await setStatus(original, 'returned');
    await linkedReturn(original, 10);

    final result = await summary();
    expect(result.totalRemaining, 0.000);
    expect(result.refunded, 10.000);
  });
}
