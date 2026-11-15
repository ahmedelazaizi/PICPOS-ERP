// رقم فاتورة المورد مرجعٌ اختياريّ (قرار المالك): النظام يولّد الرقم الداخلي
// PINV-n دائماً. حين يُدخَل رقمٌ سبق استخدامه لنفس المورد تُطلب موافقةُ
// المستخدم؛ وحين يكون فارغاً أو جديداً لا يظهر أيّ حوار.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/purchases_picpos/screens/purchase_supplier_reference.dart';

import '../qa_e2e/qa_world.dart';

class _Host extends ConsumerStatefulWidget {
  const _Host(this.supplierId, this.number, this.results, {this.editId});
  final int supplierId;
  final String number;
  final int? editId;
  final List<bool> results;

  @override
  ConsumerState<_Host> createState() => _HostState();
}

class _HostState extends ConsumerState<_Host> {
  @override
  Widget build(BuildContext context) => Scaffold(
    body: TextButton(
      key: const Key('go'),
      onPressed: () async => widget.results.add(
        await supplierRefOk(
          this,
          widget.supplierId,
          widget.number,
          widget.editId,
        ),
      ),
      child: const Text('go'),
    ),
  );
}

void main() {
  testWidgets('duplicate supplier reference asks; empty/new/self do not', (
    tester,
  ) async {
    final q = (await tester.runAsync(QaWorld.create))!;
    addTearDown(() => tester.runAsync(q.dispose));
    final cat = (await tester.runAsync(() => q.seedCatalog(stockA: 10)))!;
    final sup = (await tester.runAsync(() => q.addSupplier('مورد')))!;
    final admin = (await tester.runAsync(() => q.user(QaRole.admin)))!;
    final existing = (await tester.runAsync(
      () => q.db.createPurchaseInvoice(
        supplierId: sup,
        warehouseId: q.warehouseId,
        paid: 0,
        paymentMethod: 'credit',
        userId: admin.id,
        supplierInvoiceNumber: 'SUP-1',
        items: [
          PurchaseInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: cat.a,
            quantity: 1,
            unitCost: 50,
            total: 50,
          ),
        ],
      ),
    ))!;

    Future<List<bool>> run(String number, {int? editId}) async {
      final results = <bool>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(q.db)],
          child: MaterialApp(
            home: _Host(sup, number, results, editId: editId),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('go')));
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
      return results;
    }

    // فارغ: يُحفظ بلا سؤال.
    expect(await run(''), [true]);
    // جديد: بلا سؤال.
    expect(await run('SUP-NEW'), [true]);
    // تعديل الفاتورة نفسها بنفس رقمها: بلا سؤال.
    expect(await run('SUP-1', editId: existing), [true]);

    // مكرّر: يسأل ولا يعود قبل جواب المستخدم.
    final results = await run('SUP-1');
    expect(results, isEmpty);
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(results, [false]);
  });
}