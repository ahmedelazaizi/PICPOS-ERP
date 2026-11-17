// حارسُ «المستلَم والباقي» لبيع الهاتف M1 — استخراجٌ من api_routes_m1_pos.dart
// حتى لا يكبر ملفٌّ خاضعٌ لسقف الحجم. المحاسبةُ على المستحَق وحدَه؛ المستلَمُ
// عرضٌ للإيصال (انظر CashTenderTag).
import '../../domain/printing/cash_tender_tag.dart';

/// مفتاحُ `request.context` الذي يحمل الوسمَ الموثوقَ من M1 إلى `postSale`.
/// لا يستطيع العميلُ كتابةَ سياقِ الطلب، فلا يُزوَّر عبر الجسم.
const String kTrustedCashTenderContextKey = 'picposCashTender';

const List<String> _clientTextKeys = [
  'notes',
  'adhocCustomerName',
  'adhocCustomerPhone',
  'adhocCustomerNote',
  'orderNote',
  'adhocNote',
];

/// يعقّم كلَّ نصٍّ قادمٍ من العميل من أيّ شكلٍ يشبه وسمَ المستلَم/الباقي.
void scrubClientTenderText(Map<String, dynamic> sale) {
  for (final k in _clientTextKeys) {
    final v = sale[k];
    if (v is String) sale[k] = CashTenderTag.scrub(v);
  }
  final parts = sale['paymentParts'];
  if (parts is List) {
    for (final p in parts) {
      if (p is Map && p['reference'] is String) {
        p['reference'] = CashTenderTag.scrub(p['reference'] as String);
      }
    }
  }
}

/// نتيجةُ فحص المستلَم: [tag] صالحٌ أو [error] برمز الرفض 422.
typedef M1TenderResult = ({CashTenderTag? tag, String? error});

/// يحسب المستحَقَّ نقداً في الخادم ويتحقّق من [tendered].
///
/// - `cash`: المستحَقُّ = `paid`؛ و`cashAmount` إن أُرسل يطابقه وإلا رُفض.
/// - `mixed`: يلزم شقٌّ `cash` بمبلغٍ موجب؛ المستحَقُّ = مبلغُه.
M1TenderResult resolveM1Tender({
  required double tendered,
  required String method,
  required double paid,
  required double? cashAmount,
  required List<Map> parts,
}) {
  double due;
  if (method == 'cash') {
    if (cashAmount != null && (cashAmount - paid).abs() > 0.005) {
      return (tag: null, error: 'invalid_cash_tender');
    }
    due = paid;
  } else if (method == 'mixed') {
    final cash = parts
        .where((p) => '${p['method']}' == 'cash')
        .map((p) => double.tryParse('${p['amount']}') ?? 0)
        .fold<double>(0, (a, b) => a + b);
    if (cash <= 0) return (tag: null, error: 'invalid_cash_tender');
    due = cash;
  } else {
    return (tag: null, error: 'invalid_cash_tender');
  }
  final tag = CashTenderTag.forDue(tendered: tendered, due: due);
  if (tag != null) return (tag: tag, error: null);
  final below = (tendered * 1000).round() < (due * 1000).round();
  return (
    tag: null,
    error: below ? 'cash_tender_below_due' : 'invalid_cash_tender',
  );
}
