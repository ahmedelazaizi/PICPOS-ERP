import '../../core/utils/sale_rejection_text.dart';
import '../../domain/entities/cart_item_entity.dart';
import '../../domain/models/exchange_payment.dart';
import '../../domain/models/exchange_result.dart';
import '../../domain/repositories/sales_repository.dart';
import '../database/database.dart';
import 'sales_transaction_orchestrator.dart';

/// نتيجةُ شقِّ البيع البديل داخل معاملة الاستبدال.
typedef ExchangeSaleLeg = ({
  int saleInvoiceId,
  SalesInvoiceData sale,
  ExchangeSalePaymentSplit split,
});

/// شقُّ البيع البديل — مشتركٌ بين الاستبدال **بفاتورة** وبلا فاتورة.
///
/// يُنادى **داخل** معاملة الاستبدال. `completeSalesTransaction` تبتلع
/// الاستثناءَ وتُرجع `SaleResult.failure`؛ وابتلاعُه يكسر الذرّية، فيُعاد
/// الرميُ هنا صراحةً كي تُلغى المعاملةُ الخارجيةُ ومعها شقُّ الارتجاع.
Future<ExchangeSaleLeg> postExchangeSaleLeg({
  required AppDatabase db,
  required SalesTransactionOrchestrator sales,
  required List<CartItemEntity> items,
  required double expectedSaleTotal,
  required double cashRefunded,
  required ExchangeDifferencePayment payment,
  required int drawerSafeId,
  required int warehouseId,
  required int userId,
  required double taxPercent,
  required bool taxEnabled,
  required bool pricesIncludeTax,
  required double discountPercent,
  required String notes,
  int? customerId,
  int? bankSafeId,
  int? costCenterId,
  int? branchId,
}) async {
  if (payment == ExchangeDifferencePayment.credit && customerId == null) {
    throw const ExchangeFailedException(
      'تسديدُ الفرق على الحساب يتطلّب اختيارَ عميل — اختر العميل أو غيّر '
      'وسيلةَ الدفع.',
    );
  }
  final split = splitExchangeSalePayment(
    method: payment,
    saleTotal: expectedSaleTotal,
    cashRefunded: cashRefunded,
  );
  final saleResult = await sales.completeSalesTransaction(SaleRequest(
    items: items,
    customerId: customerId,
    warehouseId: warehouseId,
    userId: userId,
    paymentMethod: split.paymentMethod,
    paidAmount: split.paid,
    cashAmount: split.cash,
    bankAmount: split.bank,
    // نفسُ درج الوردية الذي صُرف منه المرتجع — لا خزنةٌ افتراضيةٌ عامّة.
    cashSafeId: drawerSafeId,
    bankSafeId: bankSafeId,
    discountPercent: discountPercent,
    taxPercent: taxPercent,
    taxEnabled: taxEnabled,
    pricesIncludeTax: pricesIncludeTax,
    costCenterId: costCenterId,
    branchId: branchId,
    notes: notes,
  ));
  if (!saleResult.isSuccess) {
    throw ExchangeFailedException(
      'تعذّر تنفيذ شقّ البيع — أُلغي الاستبدالُ كاملاً ولم يُحفظ مردودٌ '
      'ولا فاتورة. السبب: ${saleRejectionText(saleResult.errorMessage ?? 'غير معروف')}',
    );
  }
  final saleInvoiceId = saleResult.invoiceId!;
  final sale = await (db.select(db.salesInvoices)
        ..where((s) => s.id.equals(saleInvoiceId)))
      .getSingle();
  // سياجٌ ضدّ استبدالٍ «نصفِ مدفوع» صامت. وفرقُ التقريب يُطرَح، والباقي على
  // الذمّة (وسيلةُ `credit`) متوقَّعٌ لا خلل.
  final expectedUnpaid = expectedSaleTotal - split.paid;
  final unpaid = sale.total - sale.paid - sale.roundingAdjustment;
  if ((unpaid - expectedUnpaid).abs() > 0.01) {
    throw ExchangeFailedException(
      'اختلّ حسابُ فاتورة الاستبدال (إجمالي ${sale.total} مقابل مدفوع '
      '${sale.paid}) — أُلغي الاستبدالُ كاملاً.',
    );
  }
  return (saleInvoiceId: saleInvoiceId, sale: sale, split: split);
}

/// سطرُ نشاطٍ واحدٌ للاستبدال (لا يُفشل الاستبدالَ إن تعذّر).
Future<void> logExchangeActivity({
  required AppDatabase db,
  required int userId,
  required String userName,
  required ExchangeResult result,
}) async {
  try {
    await db.logActivity(
      userId: userId,
      userName: userName,
      action: 'exchange',
      entityType: 'exchange',
      entityId: result.saleInvoiceId,
      description: 'استبدال ${result.exchangeKey} — مردود '
          '${result.returnTotal.toStringAsFixed(2)} / بديل '
          '${result.saleTotal.toStringAsFixed(2)} (${result.noInvoice ? 'بلا فاتورة' : 'بفاتورة'})',
      amount: result.saleTotal,
    );
  } catch (_) {
    // سجلُّ النشاط لا يُسقط عمليةً ماليةً سليمة.
  }
}
