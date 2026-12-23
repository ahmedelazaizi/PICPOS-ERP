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
import '../../picpos_shell/picpos_page_header.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../widgets/getting_started_checklist.dart';
import '../widgets/home_alerts_panel.dart';
import '../widgets/home_kpi_strip.dart';
import '../widgets/home_quick_actions.dart';

/// muted مقروءٌ على الكرت (أو الصفحة عند [page]).
Color _muted(BuildContext c, {bool page = false}) =>
    readableOn(c, c.picposMuted,
        on: page ? Theme.of(c).scaffoldBackgroundColor : c.picposCard);

class DashboardPicposScreen extends ConsumerWidget {
  const DashboardPicposScreen({super.key, this.onNavigate});

  final void Function(int)? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashFilter = ref.watch(dashboardFilterProvider);
    final sectionTitle = TextStyle(
      fontSize: FontScale.bodyLarge,
      fontWeight: FontWeight.w700,
      color: Theme.of(context).textTheme.titleLarge?.color,
      letterSpacing: -0.3,
    );

    return PicPosScreenScaffoldDashboard(
      onNavigate: onNavigate,
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _DashboardFilterBar(),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Icon(PhosphorIconsBold.calendarBlank,
                      size: IconScale.compact, color: _muted(context, page: true)),
                  const SizedBox(width: 6),
                  Text(
                    _dashboardPeriodLabel(dashFilter.from, dashFilter.to),
                    style: TextStyle(
                        fontSize: FontScale.caption, color: _muted(context, page: true)),
                  ),
                ],
              ),
            ),
            const HomeKpiStrip(),
            HomeFinanceLink(onNavigate: onNavigate),
            const SizedBox(height: 4),
            // بلا Expanded/IntrinsicHeight: الصفُّ داخل SingleChildScrollView
            // (ارتفاعٌ غيرُ محدود).
            LayoutBuilder(builder: (context, c) {
              final alerts = HomeAlertsPanel(onNavigate: onNavigate);
              final actions = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10, top: 4),
                    child: Text(tr('إجراءات سريعة'), style: sectionTitle),
                  ),
                  HomeQuickActions(onNavigate: onNavigate),
                ],
              );
              if (c.maxWidth < 900) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [alerts, const SizedBox(height: 12), actions],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: alerts),
                  const SizedBox(width: 16),
                  Expanded(flex: 4, child: actions),
                ],
              );
            }),
            const SizedBox(height: 12),
            GettingStartedChecklist(onNavigate: onNavigate),
          ],
        ),
      ),
    );
  }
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: context.picposCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.picposHairline),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 8,
        children: [
          InkWell(
            onTap: _pickDateRange,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                border: Border.all(color: context.picposHairline),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(PhosphorIconsBold.calendarBlank,
                      size: IconScale.compact,
                      color: context.picposIsDark
                          ? readableBrand(context)
                          : AppColors.primary),
                  const SizedBox(width: 6),
                  Text(
                    '${dateFormat.format(_fromDate)} - ${dateFormat.format(_toDate)}',
                    style: const TextStyle(fontSize: FontScale.caption),
                  ),
                ],
              ),
            ),
          ),
          _periodChip('today', tr('اليوم')),
          _periodChip('yesterday', tr('أمس')),
          _periodChip('month', tr('الشهر')),
          _periodChip('year', tr('السنة')),
          SizedBox(
            width: 170,
            child: Builder(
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
                return DropdownButtonHideUnderline(
                  child: DropdownButton<int?>(
                    key: const Key('home_branch_dropdown'),
                    value: effectiveBranch,
                    isExpanded: true,
                    hint: Text(tr('الفرع'), style: const TextStyle(fontSize: FontScale.caption)),
                    style:
                        TextStyle(fontSize: FontScale.caption, color: context.picposText),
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
                );
              },
            ),          ),
        ],
      ),
    );
  }

  Widget _periodChip(String period, String label) {
    final isSelected = _selectedPeriod == period;
    return InkWell(
      onTap: () => _onPeriodChanged(period),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
