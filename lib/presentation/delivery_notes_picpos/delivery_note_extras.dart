// عناصرُ إذن التسليم المساندة: العنوانُ بشارة حالة المستند، وبطاقةُ «قواعد
// الاعتماد»، وشرائحُ الأذون السابقة (الرقمُ والتاريخُ والحالة؛ وغيرُ المعتمد باهتٌ
// مكتوبٌ «لا يُحتسب»؛ والنقرُ يفتح الإذن). عرضٌ خالص بلا حسابٍ ولا مخزن.
part of 'delivery_note_form.dart';

/// العنوانُ ورقمُ الإذن (بعد الحفظ فقط) وشارةُ حالة المستند والسطرُ التوضيحيّ.
class _DeliveryTitle extends StatelessWidget {
  const _DeliveryTitle({required this.density, required this.draft});
  final PicPosInvoiceDensity density;
  final DeliveryNoteDraft draft;

  @override
  Widget build(BuildContext context) {
    final muted = deliveryMuted(context);
    final number = draft.noteNumber;
    final status = draft.status;
    final color = deliveryStatusColor(status);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              PhosphorIconsBold.truck,
              size: 22,
              color: AppColors.primary,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                number == null
                    ? tr('إذن تسليم جديد')
                    : tr('إذن تسليم {p0}', {'p0': number}),
                key: const Key('delivery_note_title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: .12),
                border: Border.all(color: color.withValues(alpha: .6)),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(deliveryStatusIcon(status), size: 13, color: color),
                  const SizedBox(width: 4),
                  Text(
                    deliveryStatusLabel(status),
                    key: const Key('delivery_note_status_badge'),
                    style: TextStyle(
                      fontSize: density.fieldLabel,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          tr('إذن مرتبط بفاتورة مبيعات · لا يُنشئ حركة مخزون مستقلة'),
          key: const Key('delivery_note_subtitle'),
          style: TextStyle(fontSize: density.fieldLabel, color: muted),
        ),
      ],
    );
  }
}

/// «قواعد الاعتماد» — نصٌّ ثابتٌ يجيب عن قيد الشركة التجاريّ بصرياً.
class _DeliveryRulesCard extends StatelessWidget {
  const _DeliveryRulesCard({required this.density});
  final PicPosInvoiceDensity density;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const Key('delivery_note_rules'),
      padding: EdgeInsets.all(density.cellPad + 4),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: .05),
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                PhosphorIconsBold.info,
                size: 15,
                color: AppColors.primary,
              ),
              const SizedBox(width: 6),
              Text(
                tr('قواعد الاعتماد'),
                style: TextStyle(
                  fontSize: density.fieldText,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            tr(
              'يُسمح بالتسليم الجزئي. تُرفض أي كمية سالبة أو أكبر من المتبقي. يُمنع تكرار الاعتماد. ولا يتغير المخزون عند اعتماد الإذن.',
            ),
            key: const Key('delivery_note_rules_text'),
            style: TextStyle(
              fontSize: density.fieldLabel + 1,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// شرائحُ الأذون السابقة: كلُّ إذنٍ غيرِ محذوف. المحتسَبُ (المعتمد) وحدَه يدخل
/// «المسلَّم سابقاً»؛ غيرُه باهتٌ مكتوبٌ «لا يُحتسب» (قرارُ المالك س-8).
class _DeliveryPriorNotes extends StatelessWidget {
  const _DeliveryPriorNotes({required this.state});
  final _DeliveryNoteFormState state;

  @override
  Widget build(BuildContext context) {
    final d = state._density;
    final muted = deliveryMuted(context);
    final notes = state._draft.invoice!.priorNotes;
    final open = state.widget.onOpenNote;
    return Wrap(
      key: const Key('delivery_note_prior_notes'),
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          tr('أذون سابقة:'),
          style: TextStyle(
            fontSize: d.fieldLabel,
            fontWeight: FontWeight.w700,
            color: muted,
          ),
        ),
        for (final n in notes) _chip(context, n, open),
      ],
    );
  }

  Widget _chip(
    BuildContext context,
    DeliveryPriorNote n,
    ValueChanged<int>? open,
  ) {
    final d = state._density;
    final muted = deliveryMuted(context);
    final id = n.noteId;
    final color = n.counts ? AppColors.primary : muted;
    final statusColor = deliveryStatusColor(n.status);
    final label = TextStyle(
      fontSize: d.fieldLabel,
      fontWeight: FontWeight.w700,
      color: muted,
    );
    return Opacity(
      key: Key('delivery_note_prior_dim_$id'),
      opacity: n.counts ? 1 : .55,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: open == null ? null : () => open(id),
        child: Container(
          key: Key('delivery_note_prior_chip_$id'),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .10),
            border: Border.all(color: color.withValues(alpha: .35)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    n.noteNumber,
                    key: Key('delivery_note_prior_number_$id'),
                    style: TextStyle(
                      fontSize: d.fieldLabel + 1,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    n.itemCount == 1
                        ? tr('صنف واحد')
                        : tr('{p0} أصناف', {'p0': '${n.itemCount}'}),
                    key: Key('delivery_note_prior_items_$id'),
                    style: label,
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    fmtDeliveryDate(n.noteDate),
                    key: Key('delivery_note_prior_date_$id'),
                    style: label,
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(deliveryStatusIcon(n.status), size: 11, color: statusColor),
                      const SizedBox(width: 3),
                      Text(
                        deliveryStatusLabel(n.status),
                        key: Key('delivery_note_prior_status_$id'),
                        style: TextStyle(
                          fontSize: d.fieldLabel,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  if (!n.counts)
                    Text(
                      tr('لا يُحتسب'),
                      key: Key('delivery_note_prior_uncounted_$id'),
                      style: TextStyle(
                        fontSize: d.fieldLabel,
                        fontWeight: FontWeight.w800,
                        color: muted,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
