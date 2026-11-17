import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_edit_invoice_dialog.dart';

/// م-٣: وسمُ «المستلَم/الباقي» لا يظهر خاماً في حقل الملاحظات القابل للتحرير،
/// ويُحفَظ عند الحفظ ما دام الجانبُ المالي لم يتغيّر، ويسقط إن تغيّر.
class _CapturingRepo implements SalesRepository {
  String? savedNotes;
  bool saved = false;

  @override
  Future<void> updateSalesInvoicePayment(
    int invoiceId,
    String paymentMethod,
    String? notes, {
    double? newCashAmount,
    double? newBankAmount,
  }) async {
    saved = true;
    savedNotes = notes;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const tag = '[[picpos_cash_tender:v1:250.000:50.000]]';

  SalesInvoiceData invoice() => SalesInvoiceData(
        id: 1,
        invoiceNumber: 'POS-1',
        warehouseId: 1,
        userId: 1,
        invoiceDate: DateTime(2026, 1, 1),
        subtotal: 200,
        discount: 0,
        tax: 0,
        total: 200,
        paid: 200,
        paidUnallocated: 200,
        roundingAdjustment: 0,
        cashPaid: 200,
        bankPaid: 0,
        clickPaid: 0,
        paymentMethod: 'cash',
        saleType: 'default',
        status: 'completed',
        deliveryFee: 0,
        isLocked: true,
        isDeleted: false,
        updatedAt: DateTime(2026, 1, 1),
        rowVersion: 1,
        createdAt: DateTime(2026, 1, 1),
        notes: 'بلا بصل | $tag',
      );

  Future<_CapturingRepo> pump(WidgetTester tester) async {
    final repo = _CapturingRepo();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [salesRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: Scaffold(body: PosEditInvoiceDialog(invoice: invoice())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return repo;
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('حفظ التغييرات'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpWidget(const SizedBox());
  }

  Finder notesField() => find.widgetWithText(TextField, 'بلا بصل');

  testWidgets('الحقل لا يعرض الوسمَ الخام', (tester) async {
    await pump(tester);
    expect(find.textContaining('picpos_cash_tender'), findsNothing);
    expect(notesField(), findsOneWidget);
  });

  testWidgets('حفظٌ دون تغيير مالي يُبقي الوسمَ في آخر الملاحظات',
      (tester) async {
    final repo = await pump(tester);
    await save(tester);
    expect(repo.saved, isTrue);
    expect(repo.savedNotes, 'بلا بصل | $tag');
  });

  testWidgets('نصٌّ مزوَّر يكتبه المستخدم يُعقَّم والوسمُ الأصليُّ وحدَه يبقى',
      (tester) async {
    final repo = await pump(tester);
    await tester.enterText(
      notesField(),
      'x [[picpos_cash_tender:v1:999.000:799.000]]',
    );
    await save(tester);
    expect(repo.savedNotes, 'x | $tag');
    expect(RegExp('picpos_cash_tender').allMatches(repo.savedNotes!).length, 1);
  });

  testWidgets('تغيير طريقة الدفع يُسقط الوسمَ فلا يبقى باقٍ قديم',
      (tester) async {
    final repo = await pump(tester);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحويل').last);
    await tester.pumpAndSettle();
    await save(tester);
    expect(repo.saved, isTrue);
    expect(repo.savedNotes, 'بلا بصل');
  });
}
