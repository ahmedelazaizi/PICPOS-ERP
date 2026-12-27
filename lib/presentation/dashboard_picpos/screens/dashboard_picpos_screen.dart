// شاشة الرئيسية العامّة (PicPos) — لوحة القيادة.
//
// عامّةٌ لا ماليّة: مؤشّراتٌ حسّاسةٌ محروسةٌ بلا فتحٍ بكلمة مدير (الذمم والنقدية
// وعدّاد الفواتير — راجع `widgets/home_kpi_strip.dart`) + تنبيهات + إجراءاتٌ سريعة
// مرشَّحةٌ بشاشات المستخدم. أُزيلت منها بطاقاتُ الإيراد/الربح وقوسُ الهامش ودونات
// الإيراد وإشعارُ المؤشّرات المؤجَّلة: مكانُها «الأداء المالي»
// (`finance_performance_picpos`) بصلاحيّة `dashboard_finance_view`.
// ⚠️ لا تقرأ هذه الشاشةُ `dashboardKpiProvider` ولا `dashboardCashBalanceProvider`
// (يعملان لكلّ من يفتح الشاشة): المزوِّداتُ المحروسةُ هي البابُ الوحيد.
// _DashboardFilterBar منسوخةٌ من dashboard_screen.dart؛ قائمةُ الفروع فيها
// مرشَّحةٌ بنطاق المستخدم (`branchScopeProvider.isAllowed`) كـ fin_filter_bar.

import 'package:picpos_erp/presentation/widgets/picpos_date_range_dialog.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/readable_colors.dart';
import '../../../data/providers/dashboard_filter_provider.dart';
import '../../../data/providers/manufacturing_providers.dart'
    show branchListProvider;
import '../../../data/providers/providers.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_page_header.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../widgets/getting_started_checklist.dart';
import '../widgets/home_alerts_panel.dart';
import '../widgets/home_kpi_strip.dart';
import '../widgets/home_quick_actions.dart';

/// muted مقروءٌ على الكرت.
Color _muted(BuildContext c) =>
    readableOn(c, c.picposMuted, on: c.picposCard);

class DashboardPicposScreen extends ConsumerWidget {
  const DashboardPicposScreen({super.key, this.onNavigate});

  final void Function(int)? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashFilter = ref.watch(dashboardFilterProvider);
    final period = Container(
      height: 32,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.picposHairline)),
      ),
      child: Row(
        children: [
          Icon(PhosphorIconsBold.calendarBlank,
              size: IconScale.compact, color: _muted(context)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _dashboardPeriodLabel(dashFilter.from, dashFilter.to),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: FontScale.caption,
                  fontWeight: FontWeight.w700,
                  color: _muted(context)),
            ),
          ),
        ],
      ),
    );

    return PicPosScreenScaffoldDashboard(
      onNavigate: onNavigate,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 16),
        child: _HomeLayout(
          aside: [
            const _DashboardFilterBar(),
            const SizedBox(height: 10),
            HomeKpiStrip(split: period),
          ],
          financeLink: HomeFinanceLink(onNavigate: onNavigate),
          quick: HomeQuickActions(onNavigate: onNavigate),
          alerts: HomeAlertsPanel(onNavigate: onNavigate),
          start: GettingStartedChecklist(onNavigate: onNavigate),
        ),
      ),
    );
  }
}

/// ترتيبُ B: عمودٌ رئيسيّ (إجراءات · تنبيهات · ابدأ) وعمودٌ جانبيّ للفلاتر
/// والأرصدة. التنبيهاتُ وحدها تتمرّر؛ وحين يضيق العرضُ أو الارتفاعُ تتمرّر
/// الصفحةُ (أو العمود) فيبقى كلُّ فعلٍ قابلاً للوصول.
class _HomeLayout extends StatelessWidget {
  const _HomeLayout({
    required this.aside,
    required this.financeLink,
    required this.quick,
    required this.alerts,
    required this.start,
  });

  final List<Widget> aside;
  final Widget financeLink;
  final Widget quick;
  final Widget alerts;
  final Widget start;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) {
          const gap = SizedBox(height: 8);
          final side = PicPosBox(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [...aside, financeLink],
            ),
          );
          if (c.maxWidth < 760) {
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [side, gap, quick, gap, alerts, gap, start],
              ),
            );
          }
          final main = c.maxHeight >= 500
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    quick,
                    gap,
                    Expanded(child: alerts),
                    gap,
                    start,
                  ],
                )
              : SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [quick, gap, alerts, gap, start],
                  ),
                );
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: main),
              const SizedBox(width: 12),
              SizedBox(
                width: c.maxWidth < 1000 ? 300 : 372,
                child: SingleChildScrollView(child: side),
              ),
            ],
          );
        },
      );
}

/// Short Arabic label for the dashboard KPI period — منسوخة حرفياً من
/// dashboard_screen.dart (الأصل).
String _dashboardPeriodLabel(DateTime from, DateTime to) {
  final now = DateTime.now();
  final todayStart = DateTime(now.year, now.month, now.day);
  final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59);
  final f = DateFormat('yyyy/MM/dd', uiLocaleCode);
  if (!from.isBefore(todayStart) && !to.isAfter(todayEnd)) {
    return tr('اليوم • {p0}', {'p0': f.format(from)});
  }
  return tr('الفترة: {p0} — {p1}', {
    'p0': f.format(from),
    'p1': f.format(to),
  });
}

// ═══════════════════════════════════════════════════════════════════════
// إطار PicPos لهذه الشاشة تحديداً — هيدر + محتوى، بدون Scaffold مزدوج
// ═══════════════════════════════════════════════════
class PicPosScreenScaffoldDashboard extends StatelessWidget {
  final void Function(int)? onNavigate;
  final Widget child;

  const PicPosScreenScaffoldDashboard({
    super.key,
    required this.onNavigate,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: ui.TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
             PicPosPageHeader(
              title: tr('الشاشة الرئيسية'),
              subtitle: tr('نظرة عامة على العمليات والتنبيهات والاختصارات'),
              icon: PhosphorIconsBold.gauge,
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// _DashboardFilterBar — منسوخة حرفياً من dashboard_screen.dart (الأصل).
// تكتب لـ dashboardFilterProvider بنفس الحقول (branch + warehouseIds +
// period)؛ أي إصلاح منطقي هنا يتصلّح بالمصدر أولاً ثم يُنقل بـ patch.
// ═══════════════════════════════════════════════════════════════════════
class _DashboardFilterBar extends ConsumerStatefulWidget {
  const _DashboardFilterBar();

  @override
  ConsumerState<_DashboardFilterBar> createState() =>
      _DashboardFilterBarState();
}

class _DashboardFilterBarState extends ConsumerState<_DashboardFilterBar> {
  late String _selectedPeriod;
  late DateTime _fromDate;
  late DateTime _toDate;
  int? _selectedBranchId;
  List<int>? _branchWarehouseIds;

  @override
  void initState() {
    super.initState();
    final current = ref.read(dashboardFilterProvider);
    _fromDate = current.from;
    _toDate = current.to;
    _selectedBranchId = current.branchId;
    _branchWarehouseIds = current.warehouseIds;
    _selectedPeriod = _periodOf(current.from, current.to);
  }

  String _periodOf(DateTime from, DateTime to) {
    final now = DateTime.now();
    final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59);
    if (!from.isBefore(DateTime(now.year, now.month, now.day)) &&
        !to.isAfter(todayEnd)) {
      return 'today';
    }
    if (from == DateTime(now.year, now.month, 1) && !to.isAfter(todayEnd)) {
      return 'month';
    }
    if (from == DateTime(now.year, 1, 1) && !to.isAfter(todayEnd)) {
      return 'year';
    }
    return 'custom';
  }

  void _onPeriodChanged(String period) {
    final now = DateTime.now();
    setState(() {
      _selectedPeriod = period;
      switch (period) {
        case 'yesterday':
          _fromDate = DateTime(now.year, now.month, now.day - 1);
          _toDate = DateTime(now.year, now.month, now.day - 1, 23, 59, 59);
          break;
        case 'month':
          _fromDate = DateTime(now.year, now.month, 1);
          _toDate = DateTime(now.year, now.month, now.day, 23, 59, 59);
          break;
        case 'year':
          _fromDate = DateTime(now.year, 1, 1);
          _toDate = DateTime(now.year, now.month, now.day, 23, 59, 59);
          break;
        case 'today':
        default:
          _fromDate = DateTime(now.year, now.month, now.day);
          _toDate = DateTime(now.year, now.month, now.day, 23, 59, 59);
      }
    });
    _apply();
  }

  Future<void> _pickDateRange() async {
    final picked = await showPicposDateRangePicker(
      context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialDateRange: DateTimeRange(start: _fromDate, end: _toDate),
      locale: const Locale('ar'),
    );
    if (picked == null) return;
    setState(() {
      _selectedPeriod = 'custom';
      _fromDate = picked.start;
      _toDate = DateTime(
        picked.end.year,
        picked.end.month,
        picked.end.day,
        23,
        59,
        59,
      );
    });
    _apply();
  }

  Future<void> _onBranchChanged(int? branchId) async {
    setState(() {
      _selectedBranchId = branchId;
      _branchWarehouseIds = null; // reset until resolved below
    });
    if (branchId == null) {
      _apply();
      return;
    }
    final warehouseIds =
        await ref.read(branchWarehouseIdsProvider(branchId).future);
    if (!mounted) return;
    setState(() => _branchWarehouseIds = warehouseIds);
    _apply();
  }

  void _apply() {
    ref.read(dashboardFilterProvider.notifier).update(
          branchId: _selectedBranchId,
          warehouseIds: _branchWarehouseIds,
          costCenterId: ref.read(dashboardFilterProvider).costCenterId,
          from: _fromDate,
          to: _toDate,
        );
  }

  @override
  Widget build(BuildContext context) {
      final dateFormat = DateFormat('yyyy/MM/dd', uiLocaleCode);
    final text = Theme.of(context)
        .textTheme
        .bodyMedium
        ?.copyWith(fontSize: FontScale.caption, color: context.picposText);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
          Builder(
              builder: (ctx) {
                // نطاقٌ لم يُحسَم ⇒ لا أسماء فروع؛ وغيرُ كامل الصلاحيّة يُرشَّح
                // بـ`isAllowed` (نفسُ قاعدة fin_filter_bar).
                final scope = ref.watch(branchScopeProvider).asData?.value;
                final all =
                    ref.watch(branchListProvider).asData?.value ?? const [];
                final branches = [
                  if (scope != null)
                    for (final b in all)
                      if (scope.isAllowed(b.id)) b,
                ];
                if (branches.isEmpty) return const SizedBox.shrink();
                final effectiveBranch =
                    branches.any((b) => b.id == _selectedBranchId)
                        ? _selectedBranchId
                        : null;
                return Container(
                  height: 36,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: context.picposField,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: DropdownButtonHideUnderline(
                  child: DropdownButton<int?>(
                    key: const Key('home_branch_dropdown'),
                    value: effectiveBranch,
                    isExpanded: true,
                    hint: Text(tr('الفرع'), style: text),
                    style: text,
                    items: [
                      DropdownMenuItem<int?>(
                          value: null, child: Text(tr('كل الفروع'))),
                      ...branches.map((b) => DropdownMenuItem<int?>(
                            value: b.id,
                            child:
                                Text(b.name, overflow: TextOverflow.ellipsis),
                          )),
                    ],
                    onChanged: _onBranchChanged,
                  ),
                  ),
                );
              },
          ),
          InkWell(
            onTap: _pickDateRange,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: context.picposField,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(PhosphorIconsBold.calendarBlank,
                      size: IconScale.compact,
                      color: context.picposIsDark
                          ? readableBrand(context)
                          : AppColors.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${dateFormat.format(_fromDate)} - ${dateFormat.format(_toDate)}',
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _periodChip('today', tr('اليوم'))),
              const SizedBox(width: 4),
              Expanded(child: _periodChip('yesterday', tr('أمس'))),
              const SizedBox(width: 4),
              Expanded(child: _periodChip('month', tr('الشهر'))),
              const SizedBox(width: 4),
              Expanded(child: _periodChip('year', tr('السنة'))),
            ],
          ),
        ],
    );
  }

  Widget _periodChip(String period, String label) {
    final isSelected = _selectedPeriod == period;
    return InkWell(
      onTap: () => _onPeriodChanged(period),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : context.picposField,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? AppColors.primary : context.picposHairline,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : context.picposText,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            fontSize: FontScale.caption,
          ),
        ),
      ),
    );
  }
}
