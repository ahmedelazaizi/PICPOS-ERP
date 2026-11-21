// قراءةُ «منع الحفظ عند تجاوز الحدّ الائتماني» لشريط الفاتورة السفلي.
//
// ⚠️ **لا قواعدَ جديدة هنا.** الحكمُ كلُّه من الأصلَين القائمَين:
//  • `CreditLimitStatus.compute` (domain) — الحدّ 0 ⇒ بلا حدّ، والتعرّض =
//    الرصيد + الجزء الآجل، والتجاوز بهامش 0.005 — وهو توأمُ `enforceCreditLimit`.
//  • `CreditLimitPolicy` (من `services/credit_limit_guard.dart`) — يُمرَّر من
//    المنادي كما قرأه من الإعداد `credit_limit_policy` / `supplier_credit_limit_policy`.
// وما يضيفه هذا الملفُّ شرطٌ واحدٌ منقولٌ حرفاً من الحارس: «لا فحصَ إن كان الجزءُ
// الآجل ≤ 0.01» (`newCredit <= 0.01`). والحارسُ الحقيقيُّ في الـDAO يبقى خطَّ
// الدفاع الأخير؛ هذا العرضُ يُظهر قراره قبل الحفظ لا يستبدله.
import '../../domain/models/credit_limit_status.dart';
import '../../services/credit_limit_guard.dart'
    show CreditLimitPolicy;

/// حالةُ تجاوزٍ قائمة (لا تُبنى إلّا عند وجود تجاوز فعليّ).
class PicPosCreditGate {
  const PicPosCreditGate({
    required this.status,
    required this.policy,
    required this.pendingCredit,
    required this.net,
    required this.paid,
  });

  final CreditLimitStatus status;
  final CreditLimitPolicy policy;

  /// الجزءُ الآجل من الفاتورة (الصافي − المدفوع).
  final double pendingCredit;
  final double net;
  final double paid;

  /// يمنع الحفظَ (سياسة «منع»).
  bool get blocks => policy == CreditLimitPolicy.block;

  /// يسمح مع تحذير (سياسة «تحذير»: الحارسُ يسجّل ولا يمنع).
  bool get warnsOnly => policy == CreditLimitPolicy.warn;

  /// المتبقي على الحساب (رصيدُ الطرف الحاليّ قبل هذه الفاتورة).
  double get accountBalance => status.balance;

  /// المتاحُ من الحدّ قبل هذه الفاتورة (لا يقلّ عن صفر).
  double get available {
    final a = status.limit - status.balance;
    return a < 0 ? 0 : a;
  }

  /// المتجاوَز = التعرّض − الحدّ.
  double get exceededBy => status.exposure - status.limit;

  /// أقلُّ مدفوعٍ كلّيٍّ يرفع الحجبَ: المدفوعُ الحاليّ + مقدارُ التجاوز، ولا يزيد
  /// عن الصافي (دفعُ الصافي كاملاً يجعل الجزءَ الآجلَ صفراً فلا يُفحَص).
  double get mustPay {
    final need = paid + exceededBy;
    return need > net ? net : need;
  }

  /// يُرجع حالةَ التجاوز، أو `null` إن لم يكن ثمّة ما يُعرَض.
  static PicPosCreditGate? evaluate({
    required CreditLimitPolicy policy,
    required double creditLimit,
    required double balance,
    required double net,
    required double paid,
    bool isCashParty = false,
  }) {
    if (isCashParty || policy == CreditLimitPolicy.off) return null;
    final pending = net - paid;
    if (pending <= 0.01) return null;
    final status = CreditLimitStatus.compute(
      limit: creditLimit,
      balance: balance,
      pendingCredit: pending,
    );
    if (status.level != CreditLimitLevel.exceeded) return null;
    return PicPosCreditGate(
      status: status,
      policy: policy,
      pendingCredit: pending,
      net: net,
      paid: paid,
    );
  }
}
