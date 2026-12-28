import 'package:drift/drift.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/uuid_v7.dart';
import '../../domain/entities/cart_item_entity.dart';
import '../../domain/models/exchange_payment.dart';
import '../../domain/models/exchange_result.dart';
import '../../domain/models/exchange_settlement.dart';
import '../../domain/models/exchange_sync_payload.dart';
import '../../domain/models/no_invoice_return_policy.dart';
import '../../domain/models/quick_sale_policy.dart';
import '../../domain/repositories/sales_repository.dart';
import '../../domain/usecases/sales/calculate_invoice_totals_usecase.dart';
import '../../services/client_write_interceptor.dart';
import '../database/database.dart';
import 'exchange_sale_leg.dart';
import 'sales_transaction_orchestrator.dart';

/// الاستبدالُ **بلا فاتورة أصلية** (قرارُ المالك: مسموح).
///
/// مستندان في معاملةٍ واحدة، بنفس مسارَي المرتجع السريع بلا فاتورة والبيع
/// السريع — لا مسارَ مالياً جديداً:
///  * **شقُّ المردود**: `completeSalesTransaction(saleType: 'return')` — مستندُ
///    `RET-` (مخزنٌ يعود + قيدُ مرتجع + صرفٌ نقديٌّ من درج الوردية). تكلفةُ
///    الوحدة المعادة = **متوسّطُ تكلفة الصنف الحاليّ**؛ ولا يمسّ المرتجعُ
///    تكلفةَ الصنف (قرارُ المالك: لا `updateProductWAC` بسبب مرتجع).
///  * **شقُّ البيع**: مشتركٌ مع الاستبدال بفاتورة ([postExchangeSaleLeg]).
///
/// **سياسةُ المرتجع بلا فاتورة** تُطبَّق كما هي:
///  * `pos_no_invoice_return_require_sold`: يفرضها `SalesMutationsDao` داخل
///    `createSalesInvoice` (لا يُكتب `Return for invoice #` في ملاحظات
///    المردود عمداً كي لا يتخطّاها).
///  * السقفُ `pos_no_invoice_return_cap`: فوقَه يلزم [managerApproved].
class ExchangeNoInvoiceLeg {
  final AppDatabase _db;
  final SalesTransactionOrchestrator _sales;

  ExchangeNoInvoiceLeg(this._db, this._sales);

  static final _totals = CalculateInvoiceTotalsUseCase();

  Future<ExchangeResult> run({
    required List<CartItemEntity> returnItems,
    required List<CartItemEntity> replacementItems,
    required int warehouseId,
    required int userId,
    required String userName,
    required bool managerApproved,
    required ExchangeDifferencePayment payment,
    int? customerId,
    int? bankSafeId,
    double taxPercent = SaleRequest.kDefaultTaxPercent,
    bool taxEnabled = true,
    bool pricesIncludeTax = false,
    double discountPercent = 0,
    int? costCenterId,
    int? branchId,
    String? notes,
  }) async {
    if (returnItems.isEmpty ||
        returnItems.any((i) => i.quantity <= 0 || i.effectivePrice < 0)) {
      throw const ExchangeFailedException(
        'أضِف الصنفَ المُرجَع بكميةٍ وسعرٍ صحيحَين قبل الاستبدال بلا فاتورة.',
      );
    }
    returnItems = [
      for (final i in returnItems) i.copyWith(itemType: CartItemType.returned),
    ];

    final drawer = await _db.resolveRefundSafe(userId: userId);
    if (drawer == null) {
      throw const ExchangeFailedException(
        'لا توجد خزنةٌ نقديةٌ صالحةٌ لدرج الوردية — اضبط الخزائن من الإعدادات '
        '← الخزينة قبل الاستبدال.',
      );
    }

    returnItems = applyTaxExemptProductIds(
      returnItems,
      await _db.getTaxExemptProductIds(returnItems.map((i) => i.productId)),
    );
    replacementItems = applyTaxExemptProductIds(
      replacementItems,
      await _db.getTaxExemptProductIds(
          replacementItems.map((i) => i.productId)),
    );
    final returnTotal = _totals
        .execute(
          items: returnItems,
          invoiceDiscountPercent: 0,
          taxPercent: taxPercent,
          taxEnabled: taxEnabled,
          pricesIncludeTax: pricesIncludeTax,
        )
        .total;
    final expectedSaleTotal = _totals
        .execute(
          items: replacementItems,
          invoiceDiscountPercent: discountPercent,
          taxPercent: taxPercent,
          taxEnabled: taxEnabled,
          pricesIncludeTax: pricesIncludeTax,
        )
        .total;

    // سقفُ قيمة المرتجع بلا فاتورة — يقيس **قيمةَ المرتجع** لا الصافي.
    final capRaw = await _db.getSettingValue(kNoInvoiceReturnCapKey);
    final cap = noInvoiceReturnCap(QuickSalePolicyValues(
      capRaw == null
          ? const <String, String>{}
          : <String, String>{kNoInvoiceReturnCapKey: capRaw},
    ));
    if (judgeNoInvoiceReturn(returnValue: returnTotal, cap: cap) ==
            NoInvoiceReturnVerdict.needsManager &&
        !managerApproved) {
      throw ExchangeApprovalRequiredException(
          returnValue: returnTotal, cap: cap);
    }

    final exchangeKey = UuidV7.generate();
    final legs = ExchangeLegCollector();
    final result = await ClientWriteInterceptor.runWithExchangeCollector(
      legs,
      () => _db.transaction(() async {
        final drawerBefore = await _balance(drawer.id);

        // ١ · شقُّ المردود.
        final ret = await _sales.completeSalesTransaction(SaleRequest(
          items: returnItems,
          customerId: customerId,
          warehouseId: warehouseId,
          userId: userId,
          paymentMethod: 'cash',
          paidAmount: returnTotal,
          cashAmount: returnTotal,
          cashSafeId: drawer.id,
          taxPercent: taxPercent,
          taxEnabled: taxEnabled,
          pricesIncludeTax: pricesIncludeTax,
          costCenterId: costCenterId,
          branchId: branchId,
          isReturn: true,
          saleType: 'return',
          // ⚠️ لا `Return for invoice #` هنا: وجودُه يُسقط حارسَ «سبق البيع».
          notes: _tag(notes ?? 'استبدال بلا فاتورة', '|exch:$exchangeKey'),
        ));
        if (!ret.isSuccess) {
          throw ExchangeFailedException(_cleanReason(ret.errorMessage));
        }
        final returnId = ret.invoiceId!;
        final returnDoc = await (_db.select(_db.salesInvoices)
              ..where((s) => s.id.equals(returnId)))
            .getSingle();
        final drawerAfterReturn = await _balance(drawer.id);

        // ٢ · شقُّ البيع البديل.
        final cashRefunded =
            (drawerBefore - drawerAfterReturn).clamp(0.0, double.infinity);
        final leg = await postExchangeSaleLeg(
          db: _db,
          sales: _sales,
          items: replacementItems,
          expectedSaleTotal: expectedSaleTotal,
          cashRefunded: cashRefunded,
          payment: payment,
          drawerSafeId: drawer.id,
          warehouseId: warehouseId,
          userId: userId,
          taxPercent: taxPercent,
          taxEnabled: taxEnabled,
          pricesIncludeTax: pricesIncludeTax,
          discountPercent: discountPercent,
          customerId: customerId,
          bankSafeId: bankSafeId,
          costCenterId: costCenterId,
          branchId: branchId,
          notes: _tag(notes ?? 'استبدال بلا فاتورة',
              '|exch:$exchangeKey|exret:$returnId'),
        );

        // ٣ · الربطُ المتبادل.
        await (_db.update(_db.salesInvoices)
              ..where((s) => s.id.equals(returnId)))
            .write(SalesInvoicesCompanion(
          notes: Value(_tag(returnDoc.notes ?? 'استبدال بلا فاتورة',
              '|exsale:${leg.saleInvoiceId}')),
        ));
        final voucher = await (_db.select(_db.safeTransactions)
              ..where((t) =>
                  t.referenceType.equals('sales_invoice') &
                  t.referenceId.equals(returnId))
              ..orderBy([(t) => OrderingTerm.desc(t.id)])
              ..limit(1))
            .getSingleOrNull();

        final drawerAfterSale = await _balance(drawer.id);
        final cashCollected =
            (drawerAfterSale - drawerAfterReturn).clamp(0.0, double.infinity);
        // نقداً: الفرقُ = أثرُ الدرج المقيس. بوسيلةٍ أخرى: الفرقُ = إجماليُّ
        // البيع − ما خرج من الدرج (والباقي بنكٌ/ذمّة لا درج).
        final settlement = settleExchange(
          returnTotal: cashRefunded,
          saleTotal: payment == ExchangeDifferencePayment.cash
              ? cashCollected
              : leg.sale.total,
          decimalPlaces: AppConstants.decimalPlaces,
        );
        final built = ExchangeResult(
          exchangeKey: exchangeKey,
          returnDocumentId: returnId,
          returnVoucherNumber: voucher?.voucherNumber,
          saleInvoiceId: leg.saleInvoiceId,
          saleInvoiceNumber: leg.sale.invoiceNumber,
          returnTotal: returnDoc.total,
          saleTotal: leg.sale.total,
          cashRefunded: cashRefunded,
          cashCollected: cashCollected,
          direction: settlement.direction,
          difference: settlement.amount,
          drawerSafeId: drawer.id,
          differenceMethod: payment.wire,
          noInvoice: true,
        );
        await logExchangeActivity(
            db: _db, userId: userId, userName: userName, result: built);
        return built;
      }),
    );

    // حمولةٌ **واحدةٌ** بعد الإيداع (وضعُ العميل فقط) — مفتاحُ الـidempotency
    // هو `exchangeKey`. فاتورةٌ أصليةٌ معدومةٌ ⇒ `originalInvoiceId: 0`.
    if (legs.hasBothLegs) {
      await ClientWriteInterceptor.dispatchWrite(
        () => ClientWriteInterceptor.submitExchange(
            legs.build(exchangeKey: exchangeKey, originalInvoiceId: 0)),
        tag: 'EXCHANGE-SYNC',
        alreadySaved: true,
      );
    }
    return result;
  }

  Future<double> _balance(int safeId) async =>
      (await (_db.select(_db.safes)..where((s) => s.id.equals(safeId)))
              .getSingleOrNull())
          ?.balance ??
      0;

  static String _tag(String base, String tag) =>
      base.contains(tag) ? base : '$base$tag';

  /// يقتطع بادئةَ «فشل في حفظ الفاتورة محلياً: Bad state:» فيبقى السببُ
  /// العربيُّ القابلُ للتصرّف («المتاح: 0 … عطّل اشتراط سبق البيع …»).
  static String _cleanReason(String? raw) {
    if (raw == null || raw.isEmpty) return 'تعذّر تنفيذ شقّ المردود.';
    final i = raw.indexOf('لا يمكن');
    return i >= 0 ? raw.substring(i) : raw;
  }
}
