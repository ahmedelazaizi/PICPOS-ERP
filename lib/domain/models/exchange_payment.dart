/// وسيلةُ تسديد **فرقِ** الاستبدال حين يدفع العميل (البديلُ أغلى).
///
/// حين يُردّ للعميل فرقٌ (البديلُ أرخص) لا أثرَ لهذا الاختيار: الاستردادُ
/// نقدٌ من درج الوردية — نفسُ قرار المالك لمرتجع بلا فاتورة.
enum ExchangeDifferencePayment {
  cash,
  card,
  transfer,
  credit;

  String get wire => name;

  static ExchangeDifferencePayment fromWire(String? v) =>
      ExchangeDifferencePayment.values.firstWhere((e) => e.name == v,
          orElse: () => ExchangeDifferencePayment.cash);
}

/// توزيعُ دفعةِ فاتورة البيع البديلة.
typedef ExchangeSalePaymentSplit = ({
  String paymentMethod,
  double paid,
  double cash,
  double bank,
});

/// يوزّع إجماليَّ البيع [saleTotal] على الدرج والبنك والذمّة.
///
/// الفكرة: شقُّ الارتجاع صرف [cashRefunded] نقداً من الدرج **قبل** هذا
/// الشقّ، فيُقاصُّ هذا المبلغُ من إجماليّ البيع نقداً داخل الدرج
/// (`offset`)، وما زاد — وهو **الفرقُ** — يُسدَّد بالوسيلة المختارة:
///  * `cash`: الكلُّ نقداً (السلوكُ الأصليّ لمستودع الاستبدال).
///  * `card`/`transfer`: الفرقُ إلى الخزنة البنكية.
///  * `credit`: الفرقُ على حساب العميل (يتطلّب عميلاً).
ExchangeSalePaymentSplit splitExchangeSalePayment({
  required ExchangeDifferencePayment method,
  required double saleTotal,
  required double cashRefunded,
}) {
  if (method == ExchangeDifferencePayment.cash) {
    return (paymentMethod: 'cash', paid: saleTotal, cash: saleTotal, bank: 0);
  }
  final offset = cashRefunded < saleTotal ? cashRefunded : saleTotal;
  final rest = saleTotal - offset;
  if (rest <= 0.0005) {
    // لا فرقَ يدفعه العميل (البديلُ أرخص أو مساوٍ) — الوسيلةُ بلا أثر.
    return (paymentMethod: 'cash', paid: saleTotal, cash: saleTotal, bank: 0);
  }
  if (method == ExchangeDifferencePayment.credit) {
    return offset > 0.0005
        ? (paymentMethod: 'mixed', paid: offset, cash: offset, bank: 0)
        : (paymentMethod: 'credit', paid: 0, cash: 0, bank: 0);
  }
  return offset > 0.0005
      ? (paymentMethod: 'mixed', paid: saleTotal, cash: offset, bank: rest)
      : (
          paymentMethod: method.wire,
          paid: saleTotal,
          cash: 0,
          bank: saleTotal,
        );
}
