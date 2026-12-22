// شريطُ فلاتر «الأداء المالي»: فتراتٌ جاهزة (اليوم/أمس/الشهر/السنة) + فترةٌ
// مخصّصة + الفرع. حالتُه في `financeFilterProvider` **لا** في
// `dashboardFilterProvider` (قرارُ المالك Q5: فرعٌ وفترةٌ فقط، بلا شركة).
//
// الفروعُ المعروضةُ محصورةٌ بنطاق المستخدم (`BranchScope.isAllowed`)؛ و«كل الفروع»
// لا تظهر إلا لمن يملك وصولاً كاملاً أو أكثرَ من فرعٍ — صاحبُ فرعٍ واحدٍ يرى
// فرعَه وحدَه.
import 'package:picpos_erp/presentation/widgets/picpos_date_range_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../data/providers/finance_dashboard_providers.dart';
import '../../data/providers/manufacturing_providers.dart'
    show branchListProvider;
import '../../data/providers/providers.dart' show branchScopeProvider;
import '../picpos_shell/picpos_filter_strip.dart';
import '../picpos_shell/picpos_surface.dart';
import '../widgets/report_components.dart' show DateRangeFilter;

enum _Preset { today, yesterday, month, year }

class FinanceFilterBar extends ConsumerWidget {
  const FinanceFilterBar({super.key, required this.onRefresh});

  final VoidCallback onRefresh;

  static (DateTime, DateTime) _range(_Preset p, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return switch (p) {
      _Preset.today => (today, DateRangeFilter.normalizeEnd(today)),
      _Preset.yesterday => (
          today.subtract(const Duration(days: 1)),
          DateRangeFilter.normalizeEnd(today.subtract(const Duration(days: 1))),
        ),
      _Preset.month => (
          DateTime(now.year, now.month, 1),
          DateRangeFilter.normalizeEnd(today),
        ),
      _Preset.year => (
          DateTime(now.year, 1, 1),
          DateRangeFilter.normalizeEnd(today),
        ),
    };
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static _Preset? _activePreset(DateTime from, DateTime to, DateTime now) {
    for (final p in _Preset.values) {
      final (f, t) = _range(p, now);
      if (_sameDay(from, f) && _sameDay(to, t)) return p;
    }
    return null;
  }

  static String _label(_Preset p) => switch (p) {
        _Preset.today => tr('اليوم'),
        _Preset.yesterday => tr('أمس'),
        _Preset.month => tr('الشهر'),
        _Preset.year => tr('السنة'),
      };

  Future<void> _pickRange(BuildContext context, WidgetRef ref) async {
    final f = ref.read(financeFilterProvider);
    final picked = await showPicposDateRangePicker(
      context,
      initialDateRange: DateTimeRange(start: f.from, end: f.to),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    ref.read(financeFilterProvider.notifier).update(
          from: DateRangeFilter.normalizeStart(picked.start),
          to: DateRangeFilter.normalizeEnd(picked.end),
          branchId: f.branchId,
        );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(financeFilterProvider);
    final notifier = ref.read(financeFilterProvider.notifier);
    final fmt = DateFormat('yyyy-MM-dd', 'en');
    final active = _activePreset(f.from, f.to, DateTime.now());
    final brand = context.picposBrandInk;

    // نطاقٌ لم يُحسَم ⇒ لا أسماءَ فروع (نفسُ سلوك `FinancialFilterBar`).
    final scope = ref.watch(branchScopeProvider).asData?.value;
    final branches = ref.watch(branchListProvider).asData?.value ?? const [];
    final visible = [
      if (scope != null)
        for (final b in branches)
          if (scope.isAllowed(b.id)) b,
    ];
    final canSeeAll =
        scope != null && (scope.hasFullAccess || visible.length > 1);
    // صاحبُ فرعٍ واحدٍ: يُعرَض فرعُه مختاراً (والاستعلامُ محصورٌ به أصلاً).
    final value = visible.any((b) => b.id == f.branchId)
        ? f.branchId
        : (canSeeAll || visible.isEmpty ? null : visible.first.id);

    return PicPosFilterStrip(
      children: [
        for (final p in _Preset.values)
          PicPosFilterPill(
            icon: Icons.event_outlined,
            label: _label(p),
            tone: active == p ? brand : null,
            onTap: () {
              final (from, to) = _range(p, DateTime.now());
              notifier.update(from: from, to: to, branchId: f.branchId);
            },
          ),
        PicPosFilterPill(
          icon: Icons.date_range,
          label: active == null
              ? '${fmt.format(f.from)}  →  ${fmt.format(f.to)}'
              : tr('فترة مخصصة'),
          tabular: active == null,
          tone: active == null ? brand : null,
          onTap: () => _pickRange(context, ref),
        ),
        if (visible.isNotEmpty)
          Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: context.picposField,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: context.picposHairline),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int?>(
                key: const ValueKey('finance-branch-dropdown'),
                value: value,
                icon: Icon(Icons.expand_more, color: context.picposMuted),
                style: TextStyle(
                  fontSize: FontScale.compat125,
                  fontWeight: FontWeight.w700,
                  color: context.picposText,
                ),
                items: [
                  if (canSeeAll)
                    DropdownMenuItem<int?>(
                      value: null,
                      child: Text(tr('كل الفروع')),
                    ),
                  for (final b in visible)
                    DropdownMenuItem<int?>(
                      value: b.id,
                      child: Text(trData(b.name)),
                    ),
                ],
                onChanged: (v) =>
                    notifier.update(from: f.from, to: f.to, branchId: v),
              ),
            ),
          ),
        IconButton(
          icon: Icon(Icons.refresh, color: brand),
          tooltip: tr('تحديث البيانات'),
          onPressed: onRefresh,
        ),
      ],
    );
  }
}
