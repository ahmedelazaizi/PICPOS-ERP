// مؤشّرات الرئيسية العامّة (PicPos) أسطراً دفترية (B): الذمم المدينة · الذمم
// الدائنة · إجمالي النقدية · عدد الفواتير. كلُّها تمرّ بمزوِّدات الحماية: بلا
// صلاحيّةٍ يُرجِع المزوِّدُ `FinanceLocked` دون استعلام، فيُرسَم السطرُ مقفلاً
// («غير متاح») بلا فتحٍ بكلمة مدير (قرار المالك Q3). هنا عرضٌ بحت.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/navigation/screen_id.dart';
import '../../../core/permissions/permission_codes.dart';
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
/// مصدرَ عدٍّ غيرُ ماليٍّ محصورٌ بالفروع. بلا صلاحيّة: `FinanceLocked`.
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
  const HomeKpiStrip({super.key, this.split});

  /// سطرُ الفترة: يفصل الأرصدةَ (لحظية) عن عدّاد فواتير الفترة.
  final Widget? split;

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        HomeKpiTile(
          id: 'receivables',
          title: tr('الذمم المدينة'),
          locked: rec.$1,
          value: rec.$2,
          suffix: cur,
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
        ),
        HomeKpiTile(
          id: 'cash',
          title: branchId == null ? tr('إجمالي النقدية') : tr('صناديق الفرع'),
          locked: _show(cash, (c) => '').$1,
          value: _show(cash, (c) => fmt.format(c.total)).$2,
          suffix: cur,
        ),
        ?split,
        HomeKpiTile(
          id: 'invoices',
          title: tr('عدد الفواتير'),
          locked: _show(count, (c) => '').$1,
          value: _show(count, (c) => c.toString()).$2,
          suffix: tr('فاتورة'),
        ),
      ],
    );
  }
}

/// سطرُ مؤشّر. [locked] ⇒ قفلٌ بدل القيمة (والمفتاح `home_kpi_<id>_locked`).
class HomeKpiTile extends StatelessWidget {
  const HomeKpiTile({
    super.key,
    required this.id,
    required this.title,
    required this.locked,
    required this.value,
    required this.suffix,
    this.caption,
  });

  final String id;
  final String title;
  final bool locked;
  final String value;
  final String suffix;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final card = context.picposCard;
    final muted = readableOn(context, context.picposMuted, on: card);
    return Container(
      key: Key(locked ? 'home_kpi_${id}_locked' : 'home_kpi_$id'),
      constraints: const BoxConstraints(minHeight: 58),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.picposHairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: FontScale.bodySmall,
                        color: context.picposText,
                        fontWeight: FontWeight.w700)),
                if (caption != null && !locked)
                  Text(caption!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: FontScale.micro, color: muted)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (locked)
            HomeLockedValue(on: card)
          else ...[
            Text(value,
                maxLines: 1,
                style: TextStyle(
                    fontSize: FontScale.section,
                    fontWeight: FontWeight.w800,
                    color: context.picposText,
                    fontFeatures: const [FontFeature.tabularFigures()])),
            const SizedBox(width: 4),
            Text(suffix,
                style: TextStyle(
                    fontSize: FontScale.micro,
                    color: muted,
                    fontWeight: FontWeight.w600)),
          ],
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
                on: context.picposCard)),
        child: Text('${tr('عرض الأداء المالي')} ←',
            style: const TextStyle(fontSize: FontScale.caption)),
      ),
    );
  }
}
