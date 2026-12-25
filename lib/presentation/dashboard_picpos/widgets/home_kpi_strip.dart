// شريطُ مؤشّرات الرئيسية العامّة (PicPos): الذمم المدينة · الذمم الدائنة ·
// إجمالي النقدية · عدد الفواتير. كلُّها تمرّ بمزوِّدات الحماية: بلا صلاحيّةٍ
// يُرجِع المزوِّدُ `FinanceLocked` دون استعلام، فتُرسَم البطاقةُ مقفلةً
// («غير متاح») بلا فتحٍ بكلمة مدير (قرار المالك Q3). هنا عرضٌ بحت.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/navigation/screen_id.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/readable_colors.dart';
import '../../../data/providers/auth_providers.dart'
    show hasPermissionProvider, userAllowedScreensProvider;
import '../../../data/providers/branch_scope_provider.dart';
import '../../../data/providers/dashboard_filter_provider.dart';
import '../../../data/providers/finance_dashboard_providers.dart';
import '../../../data/services/finance_dashboard_service.dart'
    show FinanceAccessDenied;
import '../../../domain/models/finance_dashboard_models.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'home_locked_value.dart';

/// عدّادُ فواتير فترة الرئيسية. يحتاج `dashboard_finance_view` لأنّ مصدرَه
/// الوحيدَ (`getSalesAnalytics` داخل `summary`) يمرّ بالخدمة المحروسة؛ ولا
/// مصدرَ عدٍّ غيرِ ماليٍّ محصورٍ بالفروع. بلا صلاحيّةٍ: `FinanceLocked`.
final homeInvoiceCountProvider =
    FutureProvider.autoDispose<FinanceResult<int>>((ref) async {
  final f = ref.watch(dashboardFilterProvider);
  final ok = await ref
      .watch(hasPermissionProvider(PermissionCodes.dashboardFinanceView).future);
  final uid = ref.watch(financeActorIdProvider);
  if (!ok || uid == null) return const FinanceLocked();
  final scope = await ref.watch(branchScopeProvider.future);
  try {
    final s = await ref.read(financeDashboardServiceProvider).summary(
          uid,
          (from: f.from, to: f.to, branchId: f.branchId),
          allowedBranchIds: scope.hasFullAccess ? null : scope.allowedBranchIds,
        );
    return FinanceData(s.invoiceCount);
  } on FinanceAccessDenied {
    return const FinanceLocked();
  }
});

/// (مقفل؟، نصّ) لنتيجةٍ محروسة: تحميل ← «...»، خطأ ← «—».
(bool, String) _show<T>(
        AsyncValue<FinanceResult<T>> v, String Function(T) fmt) =>
    v.when(
      loading: () => (false, '...'),
      error: (_, _) => (false, '—'),
      data: (r) => switch (r) {
        FinanceLocked<T>() => (true, ''),
        FinanceData<T>(:final value) => (false, fmt(value)),
      },
    );

class HomeKpiStrip extends ConsumerWidget {
  const HomeKpiStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fmt = NumberFormat.decimalPatternDigits(
        locale: 'ar', decimalDigits: AppConstants.decimalPlaces);
    final cur = AppConstants.currencySymbolEn;
    final branchId =
        ref.watch(dashboardFilterProvider.select((f) => f.branchId));
    final parties = ref.watch(homePartyBalancesProvider);
    final cash = ref.watch(homeCashTotalProvider);
    final count = ref.watch(homeInvoiceCountProvider);

    final rec = _show(parties, (p) => fmt.format(p.receivables));
    final pay = _show(parties, (p) => fmt.format(p.payables));
    final overdue = parties.asData?.value is FinanceData<PartyBalanceTotals>
        ? (parties.asData!.value as FinanceData<PartyBalanceTotals>)
            .value
            .overdueReceivables
        : 0.0;
    final tiles = <Widget>[
      HomeKpiTile(
        id: 'receivables',
        title: tr('الذمم المدينة'),
        locked: rec.$1,
        value: rec.$2,
        suffix: cur,
        icon: PhosphorIconsBold.arrowDownLeft,
        color: AppColors.success,
        caption: overdue > 0
            ? tr('متأخرة السداد: {p0}', {'p0': fmt.format(overdue)})
            : null,
      ),
      HomeKpiTile(
        id: 'payables',
        title: tr('الذمم الدائنة'),
        locked: pay.$1,
        value: pay.$2,
        suffix: cur,
        icon: PhosphorIconsBold.arrowUpRight,
        color: AppColors.warning,
      ),
      HomeKpiTile(
        id: 'cash',
        title: branchId == null ? tr('إجمالي النقدية') : tr('صناديق الفرع'),
        locked: _show(cash, (c) => '').$1,
        value: _show(cash, (c) => fmt.format(c.total)).$2,
        suffix: cur,
        icon: PhosphorIconsBold.wallet,
        color: AppColors.info,
      ),
      HomeKpiTile(
        id: 'invoices',
        title: tr('عدد الفواتير'),
        locked: _show(count, (c) => '').$1,
        value: _show(count, (c) => c.toString()).$2,
        suffix: tr('فاتورة'),
        icon: PhosphorIconsBold.receipt,
        color: AppColors.primary,
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.picposCard,
        border: Border.all(color: context.picposHairline),
        borderRadius: BorderRadius.circular(14),
      ),
      child: LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 760 ? 4 : 2;
        const gap = 10.0;
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final t in tiles) SizedBox(width: w, child: t)],
        );
      }),
    );
  }
}

/// بطاقةُ مؤشّر. [locked] ⇒ قفلٌ بدل القيمة (والمفتاح `home_kpi_<id>_locked`).
class HomeKpiTile extends StatelessWidget {
  const HomeKpiTile({
    super.key,
    required this.id,
    required this.title,
    required this.locked,
    required this.value,
    required this.suffix,
    required this.icon,
    required this.color,
    this.caption,
  });

  final String id;
  final String title;
  final bool locked;
  final String value;
  final String suffix;
  final IconData icon;
  final Color color;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final tileBg =
        Color.alphaBlend(color.withValues(alpha: 0.06), context.picposCard);
    final iconBg = Color.alphaBlend(color.withValues(alpha: 0.12), tileBg);
    final ink = readableOn(context, color, on: iconBg);
    final muted = readableOn(context, context.picposMuted, on: tileBg);
    return Container(
      key: Key(locked ? 'home_kpi_${id}_locked' : 'home_kpi_$id'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, color: ink, size: 17),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: FontScale.micro,
                        color: muted,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                if (locked)
                  HomeLockedValue(on: tileBg)
                else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: Text(value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: FontScale.bodyLarge,
                                fontWeight: FontWeight.w800,
                                color: ink)),
                      ),
                      const SizedBox(width: 3),
                      Text(suffix,
                          style: TextStyle(
                              fontSize: FontScale.micro,
                              color: muted,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                if (caption != null && !locked)
                  Text(caption!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: FontScale.compat105, color: muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// رابطٌ هادئ «عرض الأداء المالي ←» — يظهر فقط لمن يملك `dashboard_finance_view`
/// **وكانت الشاشةُ ضمن شاشاته المسموحة**.
class HomeFinanceLink extends ConsumerWidget {
  const HomeFinanceLink({super.key, this.onNavigate});

  final void Function(int)? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ok = ref
            .watch(hasPermissionProvider(PermissionCodes.dashboardFinanceView))
            .asData
            ?.value ??
        false;
    final target = ScreenId.financePerformance.navigationIndex;
    final allowed =
        ref.watch(userAllowedScreensProvider).asData?.value.contains(target) ??
            false;
    if (!ok || !allowed) return const SizedBox.shrink();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton(
        key: const Key('home_finance_link'),
        onPressed: () => onNavigate?.call(target),
        style: TextButton.styleFrom(
            foregroundColor: readableOn(context, context.picposBrandInk,
                on: Theme.of(context).scaffoldBackgroundColor)),
        child: Text('${tr('عرض الأداء المالي')} ←',
            style: const TextStyle(fontSize: FontScale.caption)),
      ),
    );
  }
}
