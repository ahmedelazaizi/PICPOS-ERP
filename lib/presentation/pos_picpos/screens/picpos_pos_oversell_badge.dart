part of 'picpos_pos_screen.dart';

/// شارة «بيع بالسالب مسموح» — بتظهر فقط لما `CartState.allowOversell` مفتوح.
///
/// ── ليه بتظهر وتختفي بدل ما تكون سويتش دائم ──────────────────────────────
/// السماح ده حالة **استثنائية** عمرها فاتورة واحدة. سويتش دائم في الشريط كان
/// معناه إن الكاشير يفتحه مرة وينساه مفتوح، وساعتها الرفض اللي بيحمي المخزون
/// ما بيشتغلش تاني — وهو بالظبط اللي المسار القديم («اضغط آجل الأول») كان
/// بيعمله بلا قصد.
///
/// فبتظهر بس بعد ما السماح يُفتح فعلاً، بلون تحذير، وقابلة للضغط عشان يُقفل.
/// و`clearCart` بيصفّر السماح، فالشارة بتختفي لوحدها مع كل فاتورة جديدة.
class _OversellBadge extends ConsumerWidget {
  const _OversellBadge();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allowed = ref.watch(
      cartControllerProvider.select((s) => s.allowOversell),
    );
    if (!allowed) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 5),
      child: Tooltip(
        message: tr(
          'مسموح بيع أصناف غير متوفرة في هذه الفاتورة — اضغط للإلغاء',
        ),
        child: InkWell(
          onTap: () =>
              ref.read(cartControllerProvider.notifier).setAllowOversell(false),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: AppColors.warning.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  PhosphorIconsBold.warningDiamond,
                  size: IconScale.micro,
                  color: AppColors.warning,
                ),
                const SizedBox(width: 4),
                Text(
                  tr('بيع بالسالب'),
                  style: PicPosText.v(context, 10, color: AppColors.warning),
                ),
                const SizedBox(width: 3),
                const Icon(
                  PhosphorIconsBold.x,
                  size: 9,
                  color: AppColors.warning,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
