// من حجز الدفعةَ المعلّقة ومتى، وهل صدرت لها فاتورةٌ لم تُربط.
//
// `table_order_payments` لا يحفظ من حجز؛ يحفظه سطرُ السجلّ الذي يكتبه الحجزُ في
// معاملته نفسِها.
import 'package:drift/drift.dart';

import '../../core/constants/app_constants.dart';
import '../../core/i18n/tr.dart';
import '../../core/utils/financial_utils.dart';
import '../../data/database/database.dart';
import 'table_wire_errors.dart';

/// `action` لسطر السجلّ الذي يكتبه الحجز.
const String kTablePaymentReservedAction = 'table_payment_reserved';

extension TableHoldInfo on AppDatabase {
  /// اسمُ من حجز [hold]، أو `null` إن لم يكن له سطر.
  ///
  /// للطلب مجموعةُ حجزٍ معلّقةٌ واحدة، وللطاولة طلبٌ حيٌّ واحدٌ لا يُنقل تحت الحجز؛
  /// فآخرُ سطرِ حجزٍ على طاولته هو سطرُه.
  Future<String?> tableHolderName(TableOrderPayment hold) async {
    final order = await (select(tableOrders)
          ..where((o) => o.id.equals(hold.tableOrderId)))
        .getSingle();
    final line = await (select(activityLogs)
          ..where((l) =>
              l.entityType.equals('table') &
              l.entityId.equals(order.tableId) &
              l.action.equals(kTablePaymentReservedAction))
          ..orderBy([(l) => OrderingTerm.desc(l.id)])
          ..limit(1))
        .getSingleOrNull();
    return line?.userName;
  }

  /// «دفعة معلّقة بمبلغ كذا حجزها فلان (اليوم والساعة)».
  Future<String> describeTableHold(TableOrderPayment hold) async =>
      tr('دفعة معلّقة بمبلغ {p0} حجزها {p1} ({p2})', {
        'p0': hold.amount.toStringAsFixed(AppConstants.decimalPlaces),
        'p1': await tableHolderName(hold) ?? tr('مجهول'),
        'p2': tableHoldTime(hold.paidAt),
      });

  /// رفضُ أيِّ أمرٍ على طلبٍ عليه [hold]، وفيه من حجز ومتى.
  Future<TableApiException> tablePaymentInProgress(
          TableOrderPayment hold) async =>
      TableApiException(TableErrorCode.paymentInProgress,
          serverMessage: '${TableErrorCode.paymentInProgress.message} — '
              '${await describeTableHold(hold)}');

  /// فاتورةُ طاولةٍ بمبلغ [group] صدرت بعد حجزها ولم تُربط بأيّ دفعة.
  ///
  /// كانت الفاتورةُ على الرئيسي وتثبيتُ دفعتها معاملتين، فقد يحمل حجزٌ من إصدارٍ
  /// سابقٍ فاتورةً صدرت. تحريرُه يعني تحصيلَ الطاولة مرّتين.
  Future<SalesInvoiceData?> unlinkedTableInvoice(
      List<TableOrderPayment> group) async {
    final since = group.first.paidAt.subtract(const Duration(seconds: 1));
    final issued = await (select(salesInvoices)
          ..where((i) =>
              i.saleType.equals('table') &
              i.invoiceDate.isBiggerOrEqualValue(since))
          ..orderBy([(i) => OrderingTerm.asc(i.id)]))
        .get();
    if (issued.isEmpty) return null;
    final linked = {
      for (final p in await (select(tableOrderPayments)
            ..where((p) => p.invoiceId.isIn([for (final i in issued) i.id])))
          .get())
        p.invoiceId,
    };
    final asked = group.fold<int>(
        0, (sum, p) => sum + FinancialUtils.toMinorUnits(p.amount));
    return issued
        .where((i) =>
            !linked.contains(i.id) &&
            !const {'voided', 'cancelled'}.contains(i.status) &&
            FinancialUtils.toMinorUnits(i.total) == asked)
        .firstOrNull;
  }
}

/// `27/12 11:34` بتوقيت الجهاز.
String tableHoldTime(DateTime at) {
  final t = at.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)} ${two(t.hour)}:${two(t.minute)}';
}
