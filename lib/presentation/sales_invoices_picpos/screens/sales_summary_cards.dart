// ignore_for_file: library_private_types_in_public_api
// نسخةُ PicPos من صفِّ الإجماليات. المنطقُ (المصادر، الحجب، معادلةُ الصافي)
// يبقى مطابقاً لتوأمِ UralCash في
// `screens/widgets/sales_invoices/sales_summary_cards.dart` — وأيُّ إصلاحٍ
// منطقيٍّ يتصلّح في المصدر أوّلاً ثمّ patch (مصيدة النسخ §٥.٨).
//
// ⚠️ **والشكلُ وحدَه هو الذي تباعد** (التصميم B): سطرٌ دفتريٌّ واحدٌ —
// الإجمالي − المرتجعات = الصافي، ثمّ المحصَّلُ ونسبتُه والمتبقي والعدد — بدل
// البطاقات. ولا يُقاس على هذا التباعدِ منطق: `buildMaskedAmountKpiCard`
// تحتفظ بتوقيعها وبعقدها الثلاثيّ — `PermissionGuard(salesAmountsView)`،
// والقيمةُ تختفي، والعنوانُ يبقى — لأن
// `task_9_sales_documents_permission_gates_test` يستدعيها.
part of 'sales_invoices_picpos_screen.dart';

/// لونُ النصِّ الخافت — `--muted` في الوضعين.
Color _mutedOf(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF94A3B8)
        : context.picposMuted;

/// نسبةُ التغيّر بين [current] و[previous].
///
/// ‏`null` حين لا تُحسَب: لا فترةَ سابقة، أو كانت صفراً — والقسمةُ على صفرٍ
/// ليست «‏+100%» بل «لا أساسَ للمقارنة». وشارةٌ لا تُعرض أصدقُ من شارةٍ
/// تدّعي نموّاً لا مقامَ له.
@visibleForTesting
double? salesDeltaPct(double current, double? previous) {
  if (previous == null || previous == 0) return null;
  return (current - previous) / previous * 100;
}

/// خانةُ مبلغٍ محجوبةٌ بـ`sales_amounts_view`.
///
/// الحجبُ بنفس الكود، والعنوانُ يبقى ظاهراً كي يعرف المستخدمُ أن ثمّةَ
/// بياناتٍ لا أن القيمةَ صفر.
@visibleForTesting
Widget buildMaskedAmountKpiCard({
  required IconData icon,
  required String label,
  required String value,
  required Color color,
  double? deltaPct,
}) {
  Widget tile(String v, {double? delta}) =>
      _SalesKpiCell(label: label, value: v, deltaPct: delta);
  return PermissionGuard.allOf(
    allOf: kSalesFiguresCodes,
    // ولا شارةَ اتّجاهٍ عند الحجب: النسبةُ مشتقّةٌ من مبلغَين، فمن يعرف أحدَ
    // الطرفين يستنتج الآخرَ منها.
    fallback: tile(kMaskedValuePlaceholder),
    child: tile(value, delta: deltaPct),
  );
}

/// معادلةُ المبيعات للاختبار — النوعُ خاصٌّ بالمكتبة.
@visibleForTesting
Widget buildSalesTotalsHero({
  required double total,
  required double returns,
  required double collected,
}) =>
    _SalesEquation(total: total, returns: returns, collected: collected);

/// خانةٌ في السطر: تسميةٌ فوق رقمها، وشارةُ الاتّجاه بجانب الرقم.
class _SalesKpiCell extends StatelessWidget {
  const _SalesKpiCell({
    required this.label,
    required this.value,
    this.deltaPct,
    this.note,
    this.strong = false,
  });

  final String label;
  final String value;

  /// `null` ⇒ لا شارةَ اتّجاهٍ إطلاقاً — لا صفرٌ ولا شرطة.
  final double? deltaPct;

  /// ملحقٌ خافتٌ بعد الرقم (نسبةُ التحصيل).
  final String? note;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final muted = _mutedOf(context);
    final delta = deltaPct;
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: FontScale.micro,
            height: 16 / 11,
            fontWeight: FontWeight.w700,
            color: muted,
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontSize: strong ? FontScale.figure : FontScale.bodyLarge,
                  height: 1.38,
                  fontWeight: FontWeight.w800,
                  color: context.picposText,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
              if (note != null) ...[
                const SizedBox(width: 5),
                Text(
                  note!,
                  style: TextStyle(
                    fontSize: FontScale.micro,
                    fontWeight: FontWeight.w800,
                    color: muted,
                  ),
                ),
              ],
              if (delta != null) ...[
                const SizedBox(width: 6),
                Tooltip(
                  message: tr('مقابل الفترة السابقة'),
                  child: PicPosPill(
                    '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(0)}%',
                    tone: delta >= 0 ? PicPosTone.ok : PicPosTone.bad,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// الإجمالي − المرتجعات = الصافي · والمحصَّلُ ونسبتُه.
///
/// المبالغُ كلُّها محجوبةٌ بـ`sales_amounts_view`. والنسبةُ تُحجَب معها: هي
/// مشتقّةٌ من المبالغ فتُفشي مقدارَها لمن لا يحقّ له.
class _SalesEquation extends StatelessWidget {
  const _SalesEquation({
    required this.total,
    required this.returns,
    required this.collected,
    this.totalDelta,
    this.collectedDelta,
    this.returnsDelta,
    this.collectedTip,
  });

  final double total;
  final double returns;
  final double collected;

  /// تغيّرُ المبالغ عن الفترة السابقة — `null` ⇒ لا شارة.
  final double? totalDelta;
  final double? collectedDelta;
  final double? returnsDelta;

  /// تفصيلُ المحصَّل (فواتير + سندات) — يُحجَب مع المبالغ.
  final String? collectedTip;

  String _fmt(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);

  @override
  Widget build(BuildContext context) {
    return PermissionGuard.allOf(
      allOf: kSalesFiguresCodes,
      fallback: _body(context, masked: true),
      child: _body(context, masked: false),
    );
  }

  Widget _body(BuildContext context, {required bool masked}) {
    String amount(double v) => masked ? kMaskedValuePlaceholder : _fmt(v);
    final paidPct =
        total <= 0 ? 0.0 : (collected / total * 100).clamp(0, 100).toDouble();
    Widget op(String s) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            s,
            style: TextStyle(
              fontSize: FontScale.bodyLarge,
              fontWeight: FontWeight.w700,
              color: _mutedOf(context),
            ),
          ),
        );
    Widget collectedCell = _SalesKpiCell(
      label: tr('المحصّل'),
      value: amount(collected),
      note: masked ? kMaskedValuePlaceholder : '${paidPct.round()}%',
      deltaPct: masked ? null : collectedDelta,
    );
    if (!masked && collectedTip != null) {
      collectedCell = Tooltip(message: collectedTip!, child: collectedCell);
    }
    return Row(
      children: [
        Expanded(
          flex: 6,
          child: _SalesKpiCell(
            label: tr('إجمالي المبيعات (شامل الضريبة)'),
            value: amount(total),
            deltaPct: masked ? null : totalDelta,
          ),
        ),
        op('−'),
        Expanded(
          flex: 4,
          child: Tooltip(
            message: tr('إجمالي المرتجعات'),
            child: _SalesKpiCell(
              label: tr('المرتجعات'),
              value: amount(returns),
              deltaPct: masked ? null : returnsDelta,
            ),
          ),
        ),
        op('='),
        Expanded(
          flex: 5,
          child: _SalesKpiCell(
            label: tr('صافي المبيعات'),
            value: amount(total - returns),
            strong: true,
          ),
        ),
        Container(
          width: 1,
          height: 32,
          margin: const EdgeInsets.symmetric(horizontal: 10),
          color: context.picposHairline,
        ),
        Expanded(flex: 5, child: collectedCell),
      ],
    );
  }
}

/// سطرُ الإجماليات (٥٦): المعادلةُ ثمّ المتبقي والعدد.
class SalesSummaryRow extends ConsumerWidget {
  const SalesSummaryRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totalAmount = ref.watch(
        salesInvoicesControllerProvider.select((s) => s.totalAmount));
    final totalPaid =
        ref.watch(salesInvoicesControllerProvider.select((s) => s.totalPaid));
    // Issue 10 — receipt vouchers in the same filter set, summed in.
    final receiptVouchersTotal = ref.watch(
        salesInvoicesControllerProvider.select((s) => s.receiptVouchersTotal));
    final totalRemaining = ref.watch(
        salesInvoicesControllerProvider.select((s) => s.totalRemaining));
    final totalReturns = ref.watch(
        salesInvoicesControllerProvider.select((s) => s.totalReturns));
    final invoiceCount = ref.watch(
        salesInvoicesControllerProvider.select((s) => s.invoiceCount));

    // المحصّل = مدفوعات الفواتير + سندات القبض (Issue 10).
    final collected = totalPaid + receiptVouchersTotal;
    final hasReceiptVouchers = receiptVouchersTotal > 0;

    final prev = ref.watch(
        salesInvoicesControllerProvider.select((s) => s.previousPeriod));

    Widget divider() => Container(
          width: 1,
          height: 32,
          margin: const EdgeInsets.symmetric(horizontal: 10),
          color: context.picposHairline,
        );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: SizedBox(
        height: 56,
        child: PicPosBox(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  flex: 22,
                  child: _SalesEquation(
                    total: totalAmount,
                    returns: totalReturns,
                    collected: collected,
                    totalDelta:
                        salesDeltaPct(totalAmount, prev?.totalAmount),
                    collectedDelta: salesDeltaPct(collected, prev?.collected),
                    returnsDelta:
                        salesDeltaPct(totalReturns, prev?.totalReturns),
                    collectedTip: hasReceiptVouchers
                        ? tr('مدفوعات الفواتير: {p0}\nسندات القبض: {p1}', {
                            'p0': totalPaid
                                .toStringAsFixed(AppConstants.decimalPlaces),
                            'p1': receiptVouchersTotal
                                .toStringAsFixed(AppConstants.decimalPlaces),
                          })
                        : tr('مدفوعات الفواتير'),
                  ),
                ),
                divider(),
                Expanded(
                  flex: 4,
                  child: buildMaskedAmountKpiCard(
                    icon: PhosphorIconsBold.clock,
                    label: tr('المتبقي'),
                    value: totalRemaining
                        .toStringAsFixed(AppConstants.decimalPlaces),
                    deltaPct:
                        salesDeltaPct(totalRemaining, prev?.totalRemaining),
                    color: AppColors.warning,
                  ),
                ),
                divider(),
                // العددُ لا يُحجَب: `sales_amounts_view` تحرس المبالغَ لا وجودَ
                // العمل.
                Expanded(
                  flex: 3,
                  child: _SalesKpiCell(
                    label: tr('عدد الفواتير'),
                    value: '$invoiceCount',
                    deltaPct: salesDeltaPct(
                      invoiceCount.toDouble(),
                      prev?.invoiceCount.toDouble(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  AppConstants.currencySymbolEn,
                  style: TextStyle(
                    fontSize: FontScale.micro,
                    fontWeight: FontWeight.w700,
                    color: _mutedOf(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
