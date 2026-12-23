// خلايا سطر الفاتورة (عرضُ الكمّيّة وحبّةُ الضريبة) — نُقلت من
// picpos_invoice_lines.dart (سقفُ حجم الملف). والحقولُ الرقميّةُ نفسُها في
// picpos_line_number_field.dart.
//
// ── بلاغُ المالك (2026-08-23) ─────────────────────────────────────────────
// «الكمّيّةُ لا تُكتب في فاتورة جديدة» — كانت `Text` بين زرَّي `+`/`−`،
// فإدخالُ ٥٠ يعني ٤٩ نقرة.
part of 'picpos_invoice_form.dart';

/// صحيحةٌ تُعرَض بلا كسر، وكسريّةٌ تُعرَض بكسرها — الوزنُ `1.25` قائم.
String _formatQty(double q) =>
    q == q.roundToDouble() ? q.toInt().toString() : q.toString();

/// رقمُ الدفعة وتاريخُ الصلاحية — سطرٌ ثانٍ للأصناف المتتبَّعة في المشتريات.
class _PicPosLotRow extends StatelessWidget {
  const _PicPosLotRow({required this.line, required this.onEdit});

  final PicPosInvoiceLine line;
  final void Function(PicPosInvoiceLine Function(PicPosInvoiceLine)) onEdit;

  @override
  Widget build(BuildContext context) {
    final expiry = line.expiryDate;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 38, top: 8, end: 42),
      child: Row(children: [
        Expanded(
          child: TextFormField(
            key: ValueKey('batch_${line.productId}'),
            initialValue: line.batchNumber ?? '',
            decoration: InputDecoration(
              isDense: true,
              labelText: tr('رقم الدفعة'),
            ),
            onChanged: (value) =>
                onEdit((l) => l.copyWith(batchNumber: value)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: expiry ?? DateTime.now(),
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
              );
              if (picked != null) {
                onEdit((l) => l.copyWith(expiryDate: picked));
              }
            },
            icon: const Icon(PhosphorIconsBold.calendarBlank,
                size: IconScale.small),
            label: Text(expiry == null
                ? tr('تاريخ الصلاحية')
                : '${tr('تاريخ الصلاحية')}: ${expiry.toIso8601String().substring(0, 10)}'),
          ),
        ),
      ]),
    );
  }
}

/// حبّةُ الضريبة — مشتعلةٌ أو مطفأة، والنسبةُ تُعرض حين تُشتعل.
class _TaxPill extends StatelessWidget {
  const _TaxPill({
    required this.enabled,
    required this.rate,
    required this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
  });

  final bool enabled;
  final double rate;

  /// النقرُ يبدّل التفعيلَ (كما كان).
  final VoidCallback onTap;

  /// النقرُ المطوَّلُ / الزرُّ الأيمنُ يفتح اختيارَ نسبةِ السطر.
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final muted = _fMuted(context);
    final on = enabled && rate > 0;
    final color = on ? AppColors.info : muted;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTap: onSecondaryTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 36, // هدفُ لمسٍ ≥36 (المرحلة 2)
          padding: const EdgeInsets.symmetric(horizontal: 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .12),
            border: Border.all(color: color.withValues(alpha: .35)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                on ? PhosphorIconsBold.checkCircle : PhosphorIconsBold.prohibit,
                size: 11,
                color: color,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  // النسبةُ من الصنف أو من إعداد النظام — لا «١٤٪» مطبوعة.
                  on ? '${rate.toStringAsFixed(0)}%' : tr('بلا'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.micro,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
