import 'package:drift/drift.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/financial_utils.dart';
import '../../domain/models/loyalty_points_rules.dart';
import '../../domain/models/return_original_link.dart';
import '../../domain/models/sales_return_refund_split.dart';
import '../../services/delta_pull_service.dart';
import '../../services/write_router.dart';
import '../database/database.dart';
import '../database/non_fatal_transaction.dart';
import '../database/sync_interceptor.dart';

const _returnReversePrefix = 'loy-rev-ret-';
typedef _ReceiptEvent = ({
  SalesInvoiceData? document,
  LoyaltyTransaction? reversal,
});

Future<String?> _latestCashVoucher(AppDatabase db, int invoiceId) async {
  String? voucher;
  await runNonFatal(db, 'return receipt voucher #$invoiceId', () async {
    final row =
        await (db.select(db.safeTransactions)
              ..where(
                (t) =>
                    t.referenceType.equals('sales_return') &
                    t.referenceId.equals(invoiceId),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.id)])
              ..limit(1))
            .getSingleOrNull();
    voucher = row?.voucherNumber;
  });
  return voucher;
}

Future<LoyaltyTransaction?> _latestReturnReverse(
  AppDatabase db,
  int invoiceId,
) async {
  LoyaltyTransaction? reversal;
  await runNonFatal(db, 'return receipt loyalty #$invoiceId', () async {
    reversal =
        await (db.select(db.loyaltyTransactions)
              ..where(
                (t) =>
                    t.saleId.equals(invoiceId) &
                    t.type.isIn(const ['reverse', 'reverse_redeem']) &
                    (t.globalId.like('$_returnReversePrefix%') |
                        t.globalId.like('loy-rev-redeem-%')),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.id)])
              ..limit(1))
            .getSingleOrNull();
  });
  return reversal;
}

Future<SalesInvoiceData?> _linkedReturnDocument(
  AppDatabase db,
  SalesInvoiceData invoice,
) async {
  if (invoice.saleType == 'return') return invoice;
  final gid = invoice.globalId;
  final candidates =
      await (db.select(db.salesInvoices)
            ..where(
              (i) =>
                  i.saleType.equals('return') &
                  i.isDeleted.equals(false) &
                  (i.notes.like('Return for invoice #${invoice.id}%') |
                      i.notes.like('%|gid:${gid ?? ''}%')),
            )
            ..orderBy([
              (i) => OrderingTerm.desc(i.invoiceDate),
              (i) => OrderingTerm.desc(i.id),
            ]))
          .get();
  return candidates.where((ret) {
    final originalGid = returnOriginalGidFromNote(ret.notes);
    return originalGid != null
        ? originalGid == gid
        : returnOriginalIdFromNote(ret.notes) == invoice.id;
  }).firstOrNull;
}

Future<_ReceiptEvent> _receiptEvent(AppDatabase db, int invoiceId) async {
  SalesInvoiceData? document;
  await runNonFatal(db, 'return receipt document #$invoiceId', () async {
    final invoice = await db.getSalesInvoiceById(invoiceId);
    if (invoice != null) document = await _linkedReturnDocument(db, invoice);
  });
  final ref = document?.globalId;
  if (ref == null) {
    return (
      document: document,
      reversal: await _latestReturnReverse(db, invoiceId),
    );
  }
  LoyaltyTransaction? reversal;
  await runNonFatal(db, 'return receipt event #$invoiceId', () async {
    // Ledger sale_id may still be the server id on a remapped client. The
    // deterministic event GID is shared by both devices and needs no id guess.
    reversal =
        await (db.select(db.loyaltyTransactions)
              ..where(
                (t) => t.globalId.isIn([
                  'loy-rev-ret-$ref',
                  'loy-rev-redeem-$ref',
                ]),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.id)])
              ..limit(1))
            .getSingleOrNull();
  });
  return (document: document, reversal: reversal);
}

String? _eventRef(LoyaltyTransaction? reversal) =>
    reversal?.globalId?.replaceFirst(RegExp(r'^loy-rev-(?:ret|redeem)-'), '');

Future<String?> returnReceiptPoints(AppDatabase db, int invoiceId) async {
  String? details;
  await runNonFatal(db, 'return receipt points #$invoiceId', () async {
    final event = await _receiptEvent(db, invoiceId);
    final eventRef = event.document?.globalId ?? _eventRef(event.reversal);
    final originalId = event.reversal?.saleId ?? invoiceId;
    final rows = await (db.select(
      db.loyaltyTransactions,
    )..where((t) => t.saleId.equals(originalId))).get();
    if (rows.isNotEmpty && eventRef != null)
      details = _pointsText(rows, eventRef);
  });
  return details;
}

String _pointsText(List<LoyaltyTransaction> rows, String eventRef) {
  int points(String type) => rows
      .where((t) => t.type == type)
      .fold(0, (sum, row) => sum + row.points.abs());
  double amount(String type) => rows
      .where((t) => t.type == type)
      .fold(0.0, (sum, row) => sum + loyaltyValueFromNote(row.notes));
  final reversal = rows
      .where((t) => t.globalId == 'loy-rev-ret-$eventRef')
      .firstOrNull;
  final restored = rows
      .where((t) => t.globalId == 'loy-rev-redeem-$eventRef')
      .firstOrNull;
  final pending = rows
      .where((t) => t.globalId == 'loy-rev-ret-$eventRef-p')
      .fold<int>(0, (sum, row) => sum + row.points.abs());
  final shortfall = loyaltyShortfallFromNote(reversal?.notes);
  String money(double amount) =>
      amount.toStringAsFixed(AppConstants.decimalPlaces);
  return [
    'نقاط مكتسبة على الأصل: ${points('earn') + points('earn_pending')}',
    'نقاط مستخدمة على الأصل: ${points('redeem')}',
    'قيمة النقاط المكتسبة: ${money(amount('earn') + amount('earn_pending'))}',
    'قيمة النقاط المستخدمة: ${money(amount('redeem'))}',
    'نقاط مكتسبة معكوسة: ${reversal?.points.abs() ?? 0}',
    'نقاط معلقة ملغاة: $pending',
    'نقاط مستخدمة معادة: ${restored?.points ?? 0}',
    'قيمة النقاط المعادة: ${money(loyaltyValueFromNote(restored?.notes))}',
    'عجز النقاط: ${shortfall?.points ?? 0}',
    'خصم عجز الولاء: ${money(shortfall?.value ?? 0)}',
  ].join('\n');
}

SalesReturnRefundSplit _documentRefund(SalesInvoiceData ret, double shortfall) {
  final split = ret.paymentMethod == 'mixed' || ret.paymentMethod == 'multiple';
  final bank = SalesReturnRefundSplit.bankMethods.contains(ret.paymentMethod);
  return SalesReturnRefundSplit(
    cashRefund: split ? ret.cashPaid : (bank ? 0.0 : ret.paid),
    bankRefund: split ? ret.bankPaid : (bank ? ret.paid : 0.0),
    arRefund: FinancialUtils.writerRound(
            ret.total - ret.paid - ret.roundingAdjustment - shortfall)
        .clamp(0.0, double.infinity),
    actualRefundToPay: ret.paid,
  );
}

int _ordinal(String? voucher) =>
    int.tryParse(voucher?.split('-').last ?? '') ?? 0;

/// ما رُحّل فعلاً تحت [voucher]. إعادةُ حسابه بعد الترحيل تقرأ متبقياً أنقصه
/// المرتجعُ نفسُه فتطبع غيرَ ما صُرف.
Future<SalesReturnRefundSplit> _postedRefund(
  AppDatabase db,
  int invoiceId,
  String voucher,
) async {
  final rows = await (db.select(db.safeTransactions)
        ..where((t) =>
            t.voucherNumber.equals(voucher) &
            t.referenceType.equals('sales_return') &
            t.referenceId.equals(invoiceId) &
            t.deletedAt.isNull()))
      .get();
  var cash = 0.0, bank = 0.0, ar = 0.0;
  for (final row in rows) {
    if (row.category == 'sales_return_balance') {
      ar += row.amount;
    } else if ((await db.getSafeById(row.safeId))?.safeType == 'bank') {
      bank += row.amount;
    } else {
      cash += row.amount;
    }
  }
  return SalesReturnRefundSplit(
    arRefund: ar,
    cashRefund: cash,
    bankRefund: bank,
    actualRefundToPay: cash + bank,
  );
}

/// الإيصال لا يعيد حساب عجز قديم من رصيد العميل الحالي.
Future<({SalesReturnRefundSplit split, String? voucherNumber})>
returnReceiptRefund(
  AppDatabase db,
  int invoiceId,
  SalesReturnRefundSplit base,
) async {
  // Online writes trigger an unawaited pull; printing needs authoritative rows.
  if (SyncInterceptor.isClientMode && !WriteRouter.isWebClient) {
    await DeltaPullService.instance.pullMultiple([
      'sales_invoices',
      'loyalty_programs',
      'customer_loyalty_points',
      'loyalty_transactions',
    ]);
  }
  final event = await _receiptEvent(db, invoiceId);
  final shortfall =
      loyaltyShortfallFromNote(event.reversal?.notes)?.value ?? 0.0;
  final ret = event.document;
  if (ret != null)
    return (
      split: _documentRefund(ret, shortfall),
      voucherNumber: ret.invoiceNumber,
    );
  var voucher = await _latestCashVoucher(db, invoiceId);
  final reverseVoucher = _eventRef(event.reversal);
  // خصم الرد كله لا ينشئ حركة خزنة؛ عدّاد SRET مشترك بين أحداث الفاتورة.
  if (shortfall > 0 &&
      reverseVoucher != null &&
      (voucher == null || _ordinal(reverseVoucher) > _ordinal(voucher))) {
    voucher = reverseVoucher;
  }
  return (
    // الفرعيُّ لا تصله صفوفُ خزنة الرئيسي قبل المزامنة.
    split: voucher != null && !SyncInterceptor.isClientMode
        ? await _postedRefund(db, invoiceId, voucher)
        : base
            .withLoyaltyShortfall(voucher == reverseVoucher ? shortfall : 0)
            .split,
    voucherNumber: voucher,
  );
}
