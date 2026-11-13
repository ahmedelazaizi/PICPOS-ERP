import 'exchange_settlement.dart';

/// نتيجةُ استبدالٍ ناجح — كلُّ ما تحتاجه الشاشةُ للطباعة والعرض بلا أن
/// تُعيد اشتقاقَ رقمٍ واحد.
///
/// (نُقلت من `exchange_repository_impl.dart` بلا تغيير في المعنى ليبقى ذلك
/// الملفُّ تحت سقف حجمه؛ يُعيد تصديرَها فلا يتأثّر أيُّ مستورِد.)
class ExchangeResult {
  /// المفتاحُ المشترك المزروعُ في **المستندَين** (‏`sales_invoices.notes`).
  final String exchangeKey;

  /// مُعرِّفُ مستند المردود. **مع فاتورة**: هو الفاتورةُ الأصليةُ بحالةٍ
  /// مقلوبة (الشكلُ «أ» — نفسُ `SalesReturnHistoryEntry.originalInvoiceId`).
  /// **بلا فاتورة**: هو صفُّ مستندِ المرتجع `RET-` نفسُه (الشكلُ «ب»).
  final int returnDocumentId;

  /// رقمُ سند المردود (`SRET-N`/`PV-N`) من صفّ الخزنة؛ `null` إن لم يُكتب.
  final String? returnVoucherNumber;

  final int saleInvoiceId;
  final String saleInvoiceNumber;

  /// قيمةُ **مستند** المردود (لا بالضرورة ما خرج من الدرج).
  final double returnTotal;

  /// قيمةُ **مستند** البيع كما حُفظ فعلاً.
  final double saleTotal;

  /// ما خرج من **درج الوردية** فعلاً في شقّ الارتجاع (مقيسٌ لا مشتقّ).
  final double cashRefunded;

  /// ما دخل **درج الوردية** فعلاً في شقّ البيع (مقيسٌ لا مشتقّ).
  final double cashCollected;

  /// اتّجاهُ ما يفعله الكاشيرُ ومقدارُه، من `settleExchange`.
  final ExchangeCashDirection direction;
  final double difference;

  /// درجُ الوردية الذي وقعت عليه حركتا الشقَّين.
  final int drawerSafeId;

  /// وسيلةُ تسديد الفرق: `cash` | `card` | `transfer` | `credit`.
  final String differenceMethod;

  /// `true` حين لا فاتورةَ أصلية (استبدالٌ بلا فاتورة).
  final bool noInvoice;

  const ExchangeResult({
    required this.exchangeKey,
    required this.returnDocumentId,
    required this.returnVoucherNumber,
    required this.saleInvoiceId,
    required this.saleInvoiceNumber,
    required this.returnTotal,
    required this.saleTotal,
    required this.cashRefunded,
    required this.cashCollected,
    required this.direction,
    required this.difference,
    required this.drawerSafeId,
    this.differenceMethod = 'cash',
    this.noInvoice = false,
  });
}

/// يُرمى حين يكون البديلُ غيرَ متوفّرٍ في المخزن — **قبل أيّ كتابة**.
class ExchangeStockUnavailableException implements Exception {
  final String message;
  const ExchangeStockUnavailableException(this.message);
  @override
  String toString() => message;
}

/// يُرمى حين يفشل أحدُ الشقَّين — والمعاملةُ الخارجيةُ تُلغي الشقَّين معاً.
class ExchangeFailedException implements Exception {
  final String message;
  const ExchangeFailedException(this.message);
  @override
  String toString() => message;
}

/// استبدالٌ **بلا فاتورة** تتجاوز قيمةُ مرتجعِه سقفَ `pos_no_invoice_return_cap`
/// ولم يُصادَق عليه من مسؤول — يُرمى **قبل أيّ كتابة**.
class ExchangeApprovalRequiredException implements Exception {
  final double returnValue;
  final double cap;
  const ExchangeApprovalRequiredException(
      {required this.returnValue, required this.cap});

  String get message =>
      'قيمة المرتجع بلا فاتورة ${returnValue.toStringAsFixed(2)} تتجاوز الحدّ '
      '${cap.toStringAsFixed(0)} — يلزم موافقة مسؤول';

  @override
  String toString() => message;
}
