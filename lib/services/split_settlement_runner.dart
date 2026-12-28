import '../core/constants/app_constants.dart';
import '../core/errors/app_exceptions.dart';
import '../core/i18n/tr.dart';
import '../domain/models/split_plan.dart';
import '../domain/models/table_charge_check.dart';

/// نتيجةُ محاولة تسوية.
enum SplitRunStatus {
  /// سُوِّيت كلُّ الحصص الباقية.
  success,

  /// لا حصّةَ باقية — التقسيمُ كان مكتملاً قبل هذه المحاولة.
  alreadyComplete,

  /// رُفضت المتابعةُ **قبل** ترحيل أيّ فاتورة. لا شيءَ يحتاج تسوية.
  aborted,

  /// فاتورةٌ رُحِّلت (محاسبةً ومخزوناً) ثم تعذّر تسجيلُ دفعتها على الطلب.
  /// هذه وحدَها تستحقّ سطراً دائماً في السجل.
  reconcileNeeded,
}

class SplitRunResult {
  const SplitRunResult({
    required this.status,
    required this.settledCount,
    this.message,
    this.orphanInvoiceId,
    this.orphanAmount,
  });

  final SplitRunStatus status;

  /// كم حصّةً سُوِّيت فعلاً في هذه الجولة.
  final int settledCount;

  /// رسالةٌ تُعرَض كما هي — تحمل الرقمين والفرقَ حين يكون الرفضُ لفرقٍ نقديّ.
  final String? message;

  final int? orphanInvoiceId;
  final double? orphanAmount;
}

/// رُفض البيعُ ولم تصدر فاتورة. يرميه [SplitCharge] فتُحرَّر الحجوز؛ وأيُّ خطأٍ
/// غيرِه يُبقيها، فقد تكون الفاتورةُ صدرت.
class SplitSaleRejected implements Exception {
  const SplitSaleRejected(this.message);
  final String message;
  @override
  String toString() => message;
}

/// يُرحّل فاتورةَ السلّة المملوءة بطريقةِ دفعٍ اختيرت، ويعيد رقمَها.
typedef SplitCharge = Future<int> Function();

/// ما تحتاجه [SplitSettlementRunner] من العالم الخارجيّ.
///
/// حلقةُ التسوية هي الموضعُ الذي يمسّ الدفاتر: تُصدر فواتيرَ حقيقيّةً
/// وتسجّل دفعات. وكانت تعيش في دوالَّ خاصّةٍ داخل حالةِ ودجت، فلم يكن
/// لها اختبارٌ واحد — وشاشاتُ هذا المستودع لا تُركَّب في اختبارات الويدجت
/// أصلاً (`db.close()` ينتظر مؤقّت drift في المنطقة الوهميّة). فُصلت
/// خلفَ هذا المنفذ لتُقاد بمنفذٍ وهميٍّ بلا قاعدةٍ ولا واجهة.
abstract class SplitSettlementPort {
  /// الخطّةُ الرسميّةُ مبنيّةً من حالة الطلب في القاعدة.
  Future<SplitPlan> buildPlan();

  /// الحصصُ التي لم تُسوَّ بعد. ترمي إن تغيّرت تركيبةُ التقسيم عمّا سُوّي.
  Future<List<SplitPart>> unsettledParts(SplitPlan plan);

  /// رقمُ الفاتورة التي سُوِّيت عليها الحصصُ السابقة، أو `null`.
  Future<int?> settledInvoiceId();

  /// يحجز حصّةً على الطلب — **كلُّ الحراس هنا، وقبل أيِّ ترحيل**. يعيد رقمَ
  /// الحجز. يرمي إن رفض حارس، ولا شيءَ يكون قد رُحِّل.
  Future<int> reservePart(SplitPart part);

  /// يحجز حصصَ **فاتورةٍ واحدةٍ** معاً: كلُّها أو لا شيءَ منها، ويعيد أرقامَها
  /// بترتيبها. للطلب حجزٌ معلّقٌ واحدٌ في كلّ وقت، فالحجزُ حصّةً حصّةً يرفضه
  /// حارسُه عند الثانية.
  Future<List<int>> reserveParts(List<SplitPart> parts);

  /// يربط حجزاً بفاتورةٍ صدرت. لا حسابَ مالٍ فيه فلا تردّه قاعدةُ عمل.
  Future<void> confirmPart(int reservationId, int invoiceId);

  /// يُحرِّر حجوزاً لم تصدر فاتورتُها — تراجُعٌ أو فشلُ ترحيل.
  Future<void> releaseReservations(List<int> reservationIds);

  /// يملأ السلّةَ بالأصناف المطلوبة ويعيد إجماليَّها **كما سيُشحَن** —
  /// بلا أيّ ترحيل. `null` تعني كلَّ أصناف الطلب.
  Future<double> fillCart(Map<int, double>? itemQuantities);

  /// يأخذ طريقةَ الدفع من الكاشير **ولا يُرحّل شيئاً**: ينتظر إنساناً، فلا يُنادى
  /// تحت حجز. `null` = تراجَع. والدالّةُ العائدةُ تُرحّل بعد الحجز، وترمي
  /// [SplitSaleRejected] إن رُفض البيع.
  Future<SplitCharge?> choosePayment(double chargeTotal);

  /// تقدُّمٌ للعرض بعد كلّ حصّةٍ سُوِّيت.
  void onPartSettled(SplitPart part);
}

/// منفذٌ يملك سلّةً حقيقيّة: يطابق المملوءةَ بحصّةِ صاحبها حين لا يفرقهما إلا
/// تقريبُ الأسطر، ويعيد إجماليَّها. تقريبُ حصّتين لا يجمع دائماً تقريبَ الصنف كلِّه.
abstract interface class SplitShareAligner {
  double alignCart(double share);
}

/// حلقةُ تسوية التقسيم — استئنافٌ لا إعادةُ بدء، ورفضٌ قبل الترحيل لا بعده.
///
/// ولكلّ فاتورةٍ: السلّةُ ← طريقةُ الدفع ← الحجزُ ← الترحيل، كما في التحصيل الكامل.
/// الحجزُ يقفل الطاولةَ على كلّ الأجهزة، فلا يُؤخَذ والزبونُ يعدّ نقودَه.
class SplitSettlementRunner {
  const SplitSettlementRunner(this._port);

  final SplitSettlementPort _port;

  /// [previewSum] إجماليُّ الخطّة كما رآه الكاشيرُ في المعاينة. اختلافُه عن
  /// الخطّة الطازجة يعني أن الطلبَ تغيّر والشاشةُ مفتوحة.
  Future<SplitRunResult> run({required double previewSum}) async {
    final plan = await _port.buildPlan();
    final freshSum = plan.parts.fold<double>(0, (s, p) => s + p.amount);
    if (tableMoneyUnits(freshSum) != tableMoneyUnits(previewSum)) {
      return const SplitRunResult(
        status: SplitRunStatus.aborted,
        settledCount: 0,
        message: 'تغيّر الطلبُ منذ فتح شاشة التقسيم — أعِد فتحها وحاول من '
            'جديد',
      );
    }

    final unsettled = await _port.unsettledParts(plan);
    if (unsettled.isEmpty) {
      return const SplitRunResult(
        status: SplitRunStatus.alreadyComplete,
        settledCount: 0,
      );
    }

    return plan.producesSeparateInvoices
        ? _runPerPartInvoices(unsettled)
        : _runSingleInvoice(plan, unsettled);
  }

  /// يملأ سلّةَ [part] ويعيد سببَ الرفض إن لم تساوِ حصّتَه، وإلّا `null`.
  Future<String?> _fillShare(SplitPart part) async {
    var total = await _port.fillCart(part.itemQuantities);
    if (_port case final SplitShareAligner cart) {
      total = cart.alignCart(part.amount);
    }
    final mismatch = checkTableCharge(charged: total, expected: part.amount);
    if (mismatch == null) return null;
    // فلوسُ تقريبٍ لا سببَ لها في الطلب، فلا يُبحَث عنها فيه.
    final reason = mismatch.difference.abs() < 0.01
        ? tr(
            'لا تنقسم أصنافُه بالفلس ({p0} على الفاتورة و{p1} حصّته). أسنِد الصنف كاملاً لشخص واحد أو قسّم بالتساوي.',
            {
                'p0': total.toStringAsFixed(AppConstants.decimalPlaces),
                'p1': part.amount.toStringAsFixed(AppConstants.decimalPlaces),
              })
        : mismatch.message;
    return 'حصّةُ ${part.label}: $reason';
  }

  /// بالأصناف: لكلّ حصّةٍ فاتورتُها الخاصّة بأصنافها هي.
  Future<SplitRunResult> _runPerPartInvoices(List<SplitPart> unsettled) async {
    // كلُّ الحصص قبل أوّل فاتورة: حصّةٌ تُرفَض بعد أن دفع غيرُها تُعلِّق الطاولة —
    // لا تُكمَل، ولا تُحصَّل كاملةً، ولا تُلغى.
    if (unsettled.length > 1) {
      for (final part in unsettled) {
        if (await _fillShare(part) case final refused?) {
          return SplitRunResult(
              status: SplitRunStatus.aborted, settledCount: 0, message: refused);
        }
      }
    }
    var settledCount = 0;
    for (final part in unsettled) {
      if (await _fillShare(part) case final refused?) {
        return SplitRunResult(
          status: SplitRunStatus.aborted,
          settledCount: settledCount,
          message: refused,
        );
      }

      final charge = await _port.choosePayment(part.amount);
      if (charge == null) {
        return SplitRunResult(
          status: SplitRunStatus.aborted,
          settledCount: settledCount,
          message: 'أُلغيت طريقةُ الدفع عند حصّة ${part.label} — لم تُصدَر '
              'فاتورة',
        );
      }

      // الحجزُ قبل الترحيل: كلُّ الحراس تعمل الآن، فإن رفضت لم تصدر فاتورة.
      final int reservationId;
      try {
        reservationId = await _port.reservePart(part);
      } catch (e) {
        return SplitRunResult(
          status: SplitRunStatus.aborted,
          settledCount: settledCount,
          message: 'حصّةُ ${part.label} رُفضت قبل الترحيل: $e',
        );
      }

      final invoiceId = await _post(charge, [reservationId]);

      try {
        await _port.confirmPart(reservationId, invoiceId);
      } catch (e) {
        // لا يُحرَّر الحجز: فاتورتُه صدرت، وتحريرُه يمحو دفعةً حقيقيّة.
        return SplitRunResult(
          status: SplitRunStatus.reconcileNeeded,
          settledCount: settledCount,
          orphanInvoiceId: invoiceId,
          orphanAmount: part.amount,
          message: 'فاتورةُ حصّة ${part.label} صدرت والمبلغُ محجوزٌ، وتعذّر '
              'ربطُهما: $e',
        );
      }
      settledCount++;
      _port.onPartSettled(part);
    }
    return SplitRunResult(
      status: SplitRunStatus.success,
      settledCount: settledCount,
    );
  }

  /// فاتورةُ الحصص المحجوزة، وتحريرُها إن عُرف أنها لم تصدر (رفضٌ، أو لا ورديّة).
  Future<int> _post(SplitCharge charge, List<int> reservationIds) async {
    try {
      return await charge();
    } on SplitSaleRejected {
      await _port.releaseReservations(reservationIds);
      rethrow;
    } on ShiftRequiredException {
      await _port.releaseReservations(reservationIds);
      rethrow;
    }
  }

  /// بالتساوي وبمبلغ: فاتورةٌ واحدةٌ لكلّ الأصناف، وإيصالُ حصّةٍ لكلّ دافع.
  /// وعند الاستئناف تُعاد الفاتورةُ الأصليّةُ نفسُها — لا فاتورةٌ ثانيةٌ
  /// بالأصناف نفسِها (بيعٌ مضاعَفٌ حقيقيّ: مخزونٌ وقيودٌ مكرّرة).
  Future<SplitRunResult> _runSingleInvoice(
    SplitPlan plan,
    List<SplitPart> unsettled,
  ) async {
    final resuming = unsettled.length < plan.parts.length;
    final expected = unsettled.fold<double>(0, (s, p) => s + p.amount);

    // قبل الحجز: لا فاتورةَ تُستأنَف ⇒ لا حجزَ يبقى معلّقاً بلا سبب.
    final existing = resuming ? await _port.settledInvoiceId() : null;
    if (resuming && existing == null) {
      return const SplitRunResult(
        status: SplitRunStatus.aborted,
        settledCount: 0,
        message: 'تعذّر العثور على رقم الفاتورة الأصليّة للاستئناف',
      );
    }

    SplitCharge? charge;
    if (existing == null) {
      final cartTotal = await _port.fillCart(null);
      final mismatch =
          checkTableCharge(charged: cartTotal, expected: expected);
      if (mismatch != null) {
        return SplitRunResult(
          status: SplitRunStatus.aborted,
          settledCount: 0,
          message: mismatch.message,
        );
      }
      charge = await _port.choosePayment(expected);
      if (charge == null) {
        return const SplitRunResult(
          status: SplitRunStatus.aborted,
          settledCount: 0,
          message: 'أُلغيت طريقةُ الدفع — لم تُصدَر فاتورة',
        );
      }
    }

    // ── تُحجَز **كلُّ** الحصص الباقية قبل الترحيل ───────────────────────────
    // فتعمل حراسُها جميعاً قبل أن تُرحَّل فاتورةٌ واحدة، وتُحجَز معاً فلا
    // يبقى بعضُها إن رُفض — بدل أن تُرحَّل الفاتورةُ ثم يُكتشَف الرفضُ وقد
    // فات الأوان.
    final List<int> reservationIds;
    try {
      reservationIds = await _port.reserveParts(unsettled);
    } catch (e) {
      return SplitRunResult(
        status: SplitRunStatus.aborted,
        settledCount: 0,
        message: 'رُفض حجزُ الحصص قبل الترحيل: $e',
      );
    }

    final invoiceId =
        charge == null ? existing! : await _post(charge, reservationIds);

    var settledCount = 0;
    var recorded = 0.0;
    for (var i = 0; i < unsettled.length; i++) {
      final part = unsettled[i];
      try {
        await _port.confirmPart(reservationIds[i], invoiceId);
      } catch (e) {
        // استئنافٌ ⇒ لا فاتورةَ صدرت في هذه الجولة، فلا شيءَ يتيم.
        if (resuming) {
          return SplitRunResult(
            status: SplitRunStatus.aborted,
            settledCount: settledCount,
            message: 'تعذّر ربطُ حصّة ${part.label}: $e',
          );
        }
        return SplitRunResult(
          status: SplitRunStatus.reconcileNeeded,
          settledCount: settledCount,
          orphanInvoiceId: invoiceId,
          orphanAmount: expected - recorded,
          message: 'الفاتورةُ صدرت والمبالغُ محجوزةٌ، وتعذّر ربطُ حصّة '
              '${part.label}: $e',
        );
      }
      recorded += part.amount;
      settledCount++;
      _port.onPartSettled(part);
    }
    return SplitRunResult(
      status: SplitRunStatus.success,
      settledCount: settledCount,
    );
  }
}
