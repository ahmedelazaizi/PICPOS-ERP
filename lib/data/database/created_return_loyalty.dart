import 'package:drift/drift.dart';
import '../../core/constants/payment_methods.dart';
import '../../core/utils/financial_utils.dart';
import '../../domain/models/return_original_link.dart';
import '../../domain/models/loyalty_points_rules.dart';
import '../../domain/models/sales_return_refund_split.dart';
import 'database.dart';
import 'loyalty_points_ledger.dart';
import 'loyalty_redeem_ledger.dart';

extension CreatedReturnLoyalty on AppDatabase {
  /// Called once inside invoice creation, before treasury/AR and posting.
  /// The enclosing transaction owns both the ledger and refund header writes.
  Future<double> settleCreatedReturnLoyalty(int invoiceId) async {
    final ret = await (select(
      salesInvoices,
    )..where((i) => i.id.equals(invoiceId))).getSingle();
    final origId = await _createdReturnOriginalId(ret.notes);
    final base = await _createdReturnSplit(ret, origId);
    final shortfall = origId != null
        ? (await loyaltyReturnShortfall(
            originalInvoiceId: origId,
            returnAmount: ret.total,
          )).value
        : await _quickReturnShortfall(ret);
    final refund = base.withLoyaltyShortfall(shortfall);
    await reverseLoyaltyForReturn(
      originalInvoiceId: origId,
      customerId: ret.customerId,
      returnInvoiceId: invoiceId,
      returnAmount: ret.total,
      returnRef: ret.globalId ?? 'inv-$invoiceId',
      shortfallDeducted: refund.deducted,
    );
    await _writeCreatedReturnRefund(invoiceId, refund.split);
    return refund.deducted;
  }

  /// يكتب `original_invoice_id` (و-2: «مردود مرتبط بالأصل») من رابط `notes`
  /// لمستند مردودٍ جديد. المعرّفُ العالميّ أولاً؛ و`null` حين لا أصلَ يُحلّ.
  Future<void> stampReturnOriginalInvoice(int invoiceId, String? notes) async {
    final origId = await _createdReturnOriginalId(notes);
    if (origId == null || origId == invoiceId) return;
    await (update(salesInvoices)..where((i) => i.id.equals(invoiceId))).write(
      SalesInvoicesCompanion(originalInvoiceId: Value(origId)),
    );
  }

  Future<int?> _createdReturnOriginalId(String? notes) async {
    final gid = returnOriginalGidFromNote(notes);
    if (gid == null) return returnOriginalIdFromNote(notes);
    final original =
        await (select(salesInvoices)
              ..where((i) => i.globalId.equals(gid))
              ..limit(1))
            .getSingleOrNull();
    return original?.id;
  }

  Future<void> _writeCreatedReturnRefund(
    int invoiceId,
    SalesReturnRefundSplit split,
  ) async {
    await (update(salesInvoices)..where((i) => i.id.equals(invoiceId))).write(
      SalesInvoicesCompanion(
        paid: Value(split.actualRefundToPay),
        paidUnallocated: Value(split.actualRefundToPay),
        cashPaid: Value(split.cashRefund),
        bankPaid: Value(split.bankRefund),
      ),
    );
  }

  Future<SalesReturnRefundSplit> _createdReturnSplit(
    SalesInvoiceData ret,
    int? originalId,
  ) async {
    final split =
        ret.paymentMethod == 'multiple' || ret.paymentMethod == 'mixed';
    if (split && originalId != null) {
      final original = await getSalesInvoiceById(originalId);
      if (original != null) {
        // API returns carry no cash/bank split. Use the server's frozen tender,
        // not zero defaults or client-supplied proportions, before applying SF.
        return SalesReturnRefundSplit.from(
          invoiceTotal: ret.total,
          openRemaining: ret.total - ret.paid,
          paymentMethod: ret.paymentMethod,
          cashPaid: original.cashPaid,
          bankPaid: original.bankPaid,
          totalReturn: ret.total,
          hasCustomer: ret.customerId != null,
        );
      }
    }
    final bank =
        isBankPaymentMethod(ret.paymentMethod) || ret.paymentMethod == 'click';
    return SalesReturnRefundSplit(
      cashRefund: split ? ret.cashPaid : (bank ? 0 : ret.paid),
      bankRefund: split ? ret.bankPaid : (bank ? ret.paid : 0),
      arRefund: FinancialUtils.writerRound(
              ret.total - ret.paid - ret.roundingAdjustment)
          .clamp(0.0, double.infinity),
      actualRefundToPay: ret.paid,
    );
  }

  Future<double> _quickReturnShortfall(SalesInvoiceData ret) async {
    if (ret.customerId == null || await isCashCustomer(ret.customerId!))
      return 0;
    final program = await activeLoyaltyProgramOrdered();
    if (program == null) return 0;
    final wanted =
        (loyaltyEarnBase(
                  total: ret.total,
                  tax: ret.tax.abs(),
                  deliveryFee: ret.deliveryFee.abs(),
                ) *
                loyaltyEffectiveRate(program))
            .round();
    final balance =
        (await loyaltyBalanceRow(
          ret.customerId!,
          program.id,
        ))?.currentBalance ??
        0;
    return FinancialUtils.round(
      (wanted - balance).clamp(0, wanted) * program.redemptionRate,
    );
  }

  /// القيد المؤجل يقرأ قيمة العجز المحفوظة، لا رصيداً تغيّر بعد العكس.
  Future<double> createdReturnShortfall(SalesInvoiceData ret) async {
    final row =
        await (select(loyaltyTransactions)..where(
              (t) => t.globalId.equals(
                'loy-rev-ret-${ret.globalId ?? 'inv-${ret.id}'}',
              ),
            ))
            .getSingleOrNull();
    return loyaltyShortfallFromNote(row?.notes)?.value ?? 0;
  }

  Future<({int points, double value})> postedReturnRedeemShare(
    SalesInvoiceData invoice,
    double amount,
  ) async {
    if (invoice.saleType != 'return') {
      return loyaltyRedeemShareForReturn(invoice.id, invoice.total, amount);
    }
    final row =
        await (select(loyaltyTransactions)..where(
              (t) => t.globalId.equals(
                'loy-rev-redeem-${invoice.globalId ?? 'inv-${invoice.id}'}',
              ),
            ))
            .getSingleOrNull();
    return (points: row?.points ?? 0, value: loyaltyValueFromNote(row?.notes));
  }
}
