// سندُ صرف العميل من نافذة البيع السريع، ورقمُ السند كما حُفظ.
import '../data/database/database.dart';
import 'client_write_interceptor.dart';
import 'pos_customer_payment_rules.dart';
import 'pos_receipt_mode.dart';

class PosPaymentMode {
  const PosPaymentMode(this.till);

  /// الكاشير ودرجُ ورديته وفرعُها، كما في القبض.
  final ReceiptPosMode till;

  /// الجهةُ المزدوجة (عميل ومورد) يرفضها الاسترداد.
  bool acceptsParty(Party p) => till.acceptsParty(p) && !p.isSupplier;

  /// من جهاز العميل إلى المضيف وحدَه، وإلا محلّياً. الفحصُ كلُّه حيث يُكتب.
  Future<PosPaymentResult> save(
    AppDatabase db, {
    required double amount,
    required int partyId,
    required int safeId,
    required String reason,
    required String description,
    required String globalId,
  }) async {
    final PosPaymentRequest request = (
      userId: till.userId,
      partyId: partyId,
      safeId: safeId,
      amount: amount,
      reason: reason,
      description: description,
      globalId: globalId,
    );
    return await ClientPosPaymentInterceptor.submit(request) ??
        await PosCustomerPaymentRules.pay(db, request);
  }
}

/// رقمُ السند المحفوظ بمعرّفه [globalId]. ردُّ القبض من المضيف لا يحمل رقماً،
/// فيُنتظر وصولُ السند بالسحب حتى [wait]؛ و`null` إن لم يصل.
Future<String?> savedVoucherNumber(AppDatabase db, String globalId,
    {Duration wait = Duration.zero}) async {
  const step = Duration(milliseconds: 500);
  for (var left = wait;; left -= step) {
    final row = await (db.select(db.safeTransactions)
          ..where((t) => t.globalId.equals(globalId)))
        .getSingleOrNull();
    if (row != null && !row.voucherNumber.startsWith('CACHE-')) {
      return row.voucherNumber;
    }
    if (left <= Duration.zero) return null;
    await Future<void>.delayed(step);
  }
}
