// LAN-1 — ما فعله المضيفُ بتوزيع سندٍ أرسله جهازُ عميل: كم وُزّع، وكم بقي على
// الحساب، ولماذا. يكتبه المضيفُ في الردّ ويقرؤه العميل.
import 'package:flutter/foundation.dart';

import '../core/constants/app_constants.dart';
import '../core/i18n/tr.dart';
import '../core/utils/financial_utils.dart';
import '../presentation/treasury_picpos/screens/voucher_allocation_guard.dart';

/// لماذا لم يُسدَّد من الفاتورة ما طُلب. الاسمُ يسافر في الردّ فلا يُغيَّر.
enum AllocationSkipReason {
  /// لا فاتورةَ بهذا المعرّف العامّ عند المضيف.
  notFound,
  otherParty,

  /// مسدَّدةٌ أو ملغاةٌ أو مرتجعةٌ كاملاً.
  closed,

  /// المتبقي منها أقلُّ من المطلوب، فأُخذ المتبقي.
  exceedsOpen,

  /// مبلغُ السند نفد قبلها.
  exceedsVoucher,

  /// شيكٌ محفوظٌ سدّد فواتيرَ أخرى من قبل.
  chequeUsed,
  invalidAmount;

  String get label => switch (this) {
        notFound => tr('غير موجودة على الجهاز الرئيسي'),
        otherParty => tr('ليست لهذا الطرف'),
        closed => tr('سُدّدت أو أُلغيت من قبل'),
        exceedsOpen => tr('المتبقي منها أقل'),
        exceedsVoucher => tr('تتجاوز مبلغ السند'),
        chequeUsed => tr('الشيك سدّد فواتير أخرى من قبل'),
        invalidAmount => tr('مبلغ غير صالح'),
      };
}

/// فاتورةٌ لم يُسدَّد منها كلُّ ما طُلب؛ [amount] ما لم يُوزَّع عليها.
typedef AllocationSkip = ({
  String invoiceNumber,
  AllocationSkipReason reason,
  double amount,
});

class VoucherAllocationReply {
  const VoucherAllocationReply({
    required this.requested,
    required this.applied,
    required this.onAccount,
    this.skipped = const [],
    this.hostTooOld = false,
  });

  final double requested;
  final double applied;

  /// ما بقي من السند على حساب الطرف، وفيه الزائدُ الذي لم يُطلَب توزيعُه.
  final double onAccount;
  final List<AllocationSkip> skipped;

  /// مضيفٌ أقدمُ تجاهل القائمةَ وحفظ السندَ على الحساب.
  final bool hostTooOld;

  bool get complete =>
      FinancialUtils.toMinorUnits(applied) >=
      FinancialUtils.toMinorUnits(requested);

  /// ما يُقال للمستخدم؛ `null` حين وُزّع كلُّ ما طُلب.
  String? get notice {
    if (complete) return null;
    if (hostTooOld) {
      return tr('الجهاز الرئيسي بإصدار أقدم: حُفظ المبلغ على حساب الطرف ولم يُوزَّع على الفواتير.');
    }
    String money(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);
    final why = [
      for (final s in skipped) '${s.invoiceNumber} (${s.reason.label})',
    ].join(tr('، '));
    final text = tr('وُزّع على الفواتير {p0} من {p1}، وبقي {p2} على حساب الطرف.',
        {'p0': money(applied), 'p1': money(requested), 'p2': money(onAccount)});
    return why.isEmpty ? text : '$text $why';
  }

  /// سندُ شيكاتٍ يعود ردُّه ورقةً ورقة.
  VoucherAllocationReply operator +(VoucherAllocationReply? other) =>
      other == null
          ? this
          : VoucherAllocationReply(
              requested: requested + other.requested,
              applied: applied + other.applied,
              onAccount: onAccount + other.onAccount,
              skipped: [...skipped, ...other.skipped],
              hostTooOld: hostTooOld || other.hostTooOld,
            );

  Map<String, dynamic> toJson() => {
        'requested': requested,
        'applied': applied,
        'onAccount': onAccount,
        'skipped': [
          for (final s in skipped)
            {
              'invoiceNumber': s.invoiceNumber,
              'reason': s.reason.name,
              'amount': s.amount,
            },
        ],
      };

  /// ردُّ المضيف [body] على توزيعٍ مجموعُه [requested]؛ `null` حين لم يُطلَب توزيع.
  static VoucherAllocationReply? read(
      Map<String, dynamic> body, double requested) {
    if (requested <= 0) return null;
    final raw = body['allocation'];
    if (raw is! Map) {
      return VoucherAllocationReply(
          requested: requested,
          applied: 0,
          onAccount: requested,
          hostTooOld: true);
    }
    double number(Object? v) => v is num ? v.toDouble() : 0;
    return VoucherAllocationReply(
      requested: number(raw['requested']),
      applied: number(raw['applied']),
      onAccount: number(raw['onAccount']),
      skipped: [
        for (final s in (raw['skipped'] as List? ?? const []).whereType<Map>())
          (
            invoiceNumber: '${s['invoiceNumber'] ?? ''}',
            reason: AllocationSkipReason.values.asNameMap()[s['reason']] ??
                AllocationSkipReason.closed,
            amount: number(s['amount']),
          ),
      ],
    );
  }

  /// آخرُ سندٍ صُرّف من الصندوق الصادر ولم يُوزَّع كلُّه: صاحبُه لم يعد أمام
  /// الحوار، فتعرضه القشرة.
  static final lateNotice = ValueNotifier<String?>(null);

  /// يقرأ ردَّ إعادة الإرسال ويُعلم به إن نقص توزيعُه.
  static void announceReplay(
      Map<String, dynamic> payload, Map<String, dynamic> body) {
    final notice = read(body, requestedIn(payload['allocations']))?.notice;
    if (notice == null) return;
    lateNotice
      ..value = null // النصُّ نفسُه لسندين متتاليين يُعرَض مرّتين.
      ..value = notice;
  }

  static double requestedIn(Object? rows) => rows is! List
      ? 0
      : FinancialUtils.fromMinorUnits(rows.whereType<Map>().fold(0, (s, r) {
          final amount = r['amount'];
          return amount is num && amount.isFinite && amount > 0
              ? s + FinancialUtils.toMinorUnits(amount.toDouble())
              : s;
        }));
}

double allocatedTotal(List<VoucherAllocationGuardRow> rows) =>
    FinancialUtils.fromMinorUnits(rows.fold(
        0, (s, r) => s + FinancialUtils.toMinorUnits(r.amount)));
