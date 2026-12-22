// استُخرجت من sales_invoices_table.dart (سقف حجم الملف): خليّةُ التحصيل وشارةُ المرتجع.
// منقولةٌ حرفياً بلا تغيير منطقي؛ نفسُ المكتبة عبر part.
part of 'sales_invoices_picpos_screen.dart';

/// خليّةُ التحصيل — المدفوعُ والمتبقي وشريطٌ يقسم الإجماليَّ بينهما.
class _CollectionCell extends StatelessWidget {
  const _CollectionCell({
    required this.paid,
    required this.remaining,
    required this.total,
    required this.returned,
  });

  final double paid;
  final double remaining;
  final double total;
  final double returned;

  @override
  Widget build(BuildContext context) {
    final muted = _mutedOf(context);
    // متبقٍّ سالبٌ يعني أن المرتجعَ تجاوز الرصيدَ غيرَ المسدَّد، فنحن مدينون
    // للعميل بالفرق — لونٌ مختلفٌ كي ينتبه الكاشير.
    final remainingColor = remaining > 0
        ? AppColors.error
        : remaining < 0
            ? AppColors.warning
            : AppColors.success;

    return PermissionGuard.allOf(
      allOf: kSalesFiguresCodes,
      fallback: _body(context, muted, masked: true, remainingColor: muted),
      child: _body(context, muted,
          masked: false, remainingColor: remainingColor),
    );
  }

  Widget _body(
    BuildContext context,
    Color muted, {
    required bool masked,
    required Color remainingColor,
  }) {
    String fmt(double v) => masked
        ? kMaskedValuePlaceholder
        : v.toStringAsFixed(AppConstants.decimalPlaces);
    final paidPct = (masked || total <= 0)
        ? 0.0
        : (paid / total * 100).clamp(0, 100).toDouble();
    final retPct = (masked || total <= 0)
        ? 0.0
        : (returned / total * 100).clamp(0, 100 - paidPct).toDouble();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Text(
                fmt(paid),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: FontScale.compat115,
                  fontWeight: FontWeight.w800,
                  color: AppColors.success,
                  fontFeatures: [ui.FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                tr('متبقي {p0}', {'p0': fmt(remaining)}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: FontScale.micro,
                  fontWeight: FontWeight.w700,
                  color: remainingColor,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        // ⚠️ عرضٌ محسوبٌ لا `Expanded(flex:)` — الوزنُ صفراً لا يُلغي القطعة
        // (‏`Flexible` يمنح عديمَ الوزن قياسَه الطبيعيّ)، فكان الشريطُ يفشي
        // النسبةَ بالعرض بعد أن حُجبت بالنصّ. نفسُ درسِ البطاقة الرئيسيّة.
        SizedBox(
          height: 5,
          child: LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth;
              final paidW = (w * paidPct / 100).clamp(0.0, w);
              final retW = (w * retPct / 100).clamp(0.0, w - paidW);
              return ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(
                        color: muted.withValues(alpha: .18),
                      ),
                    ),
                    PositionedDirectional(
                      start: 0,
                      width: paidW,
                      top: 0,
                      bottom: 0,
                      child: const ColoredBox(color: AppColors.success),
                    ),
                    PositionedDirectional(
                      start: paidW,
                      width: retW,
                      top: 0,
                      bottom: 0,
                      child: const ColoredBox(color: AppColors.warning),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Compact badge rendered next to an invoice number when the invoice's
/// status is `returned` or `partial_return`. Lets the cashier know to
/// look in "شاشة مرتجع المبيعات" for the matching return record
/// without having to open the invoice.
class _ReturnBadge extends StatelessWidget {
  final bool full;
  const _ReturnBadge({required this.full});

  @override
  Widget build(BuildContext context) {
    final color = full ? AppColors.error : AppColors.warning;
    return Tooltip(
      message: full
          ? tr('تم إرجاع الفاتورة بالكامل — راجع شاشة مرتجع المبيعات للتفاصيل')
          : tr('تم إرجاع جزء من الفاتورة — راجع شاشة مرتجع المبيعات للتفاصيل'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              full ? Icons.undo_rounded : Icons.rotate_left_rounded,
              size: 10,
              color: color,
            ),
            const SizedBox(width: 3),
            Text(
              full ? tr('مُرتجعة') : tr('مُرتجعة جزئياً'),
              style: TextStyle(
                fontSize: FontScale.micro,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
