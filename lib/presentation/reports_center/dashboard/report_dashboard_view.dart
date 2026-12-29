import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/logging/app_logger.dart';
import '../../../data/reporting/kpi/dashboard_engine.dart';
import '../../../data/reporting/kpi/dashboard_model.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../filters/report_filter_draft.dart';
import '../shell/reports_center_controller.dart';
import 'report_dashboard_cards.dart';
import 'report_dashboard_panels.dart';

/// لوحة الإدارة: المؤشرات الثمانية واتجاهها وتوزيعها وتنبيهاتها، وكل جزء يفتح
/// تقريره.
class ReportDashboardView extends StatefulWidget {
  const ReportDashboardView({
    super.key,
    required this.controller,
    required this.onOpen,
    required this.onClose,
  });

  final ReportsCenterController controller;

  /// الطلب الذي خرج منه الرقم المضغوط.
  final ValueChanged<ReportRequest> onOpen;
  final VoidCallback onClose;

  @override
  State<ReportDashboardView> createState() => _ReportDashboardViewState();
}

class _ReportDashboardViewState extends State<ReportDashboardView> {
  static const List<ReportRelativePeriod> _periods = [
    ReportRelativePeriod.today,
    ReportRelativePeriod.thisWeek,
    ReportRelativePeriod.thisMonth,
    ReportRelativePeriod.lastMonth,
    ReportRelativePeriod.thisYear,
  ];

  late final DashboardEngine _engine = DashboardEngine(
    run: widget.controller.analyse,
    environment: widget.controller.environment,
    registry: widget.controller.registry,
  );

  ReportRelativePeriod _preset = ReportRelativePeriod.thisMonth;
  int? _branchId;
  List<ReportFilterOption> _branches = const [];
  DashboardData? _data;
  bool _failed = false;

  /// رقم آخر تحميل: ما يصل متأخراً يُهمل.
  int _load = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadBranches());
    unawaited(_refresh());
  }

  Future<void> _loadBranches() async {
    final controller = widget.controller;
    final report = controller.registry.report(DashboardEngine.byBranch)!;
    final filter = controller
        .filtersOf(report)
        .where((f) => f.id == kBranchFilterId)
        .firstOrNull;
    if (filter == null) return;
    try {
      final options =
          await controller.loadOptions(filter, const ReportFilterDraft());
      if (mounted) setState(() => _branches = options);
    } catch (error, stack) {
      // بلا قائمة تبقى اللوحة على كل الفروع.
      AppLogger.instance.error('تعذرت قراءة فروع لوحة الإدارة', error, stack);
    }
  }

  Future<void> _refresh() async {
    final load = ++_load;
    setState(() {
      _data = null;
      _failed = false;
    });
    try {
      final data = await _engine.load(
          _preset.resolve(widget.controller.today),
          branchId: _branchId);
      if (mounted && load == _load) setState(() => _data = data);
    } catch (error, stack) {
      AppLogger.instance.error('تعذر تحميل لوحة الإدارة', error, stack);
      if (mounted && load == _load) setState(() => _failed = true);
    }
  }

  void _open(String reportId) {
    final data = _data!;
    final report = widget.controller.registry.report(reportId)!;
    widget.onOpen(_engine.requestFor(report, data.period, data.branchId));
  }

  static String _presetLabel(ReportRelativePeriod p) => switch (p) {
        ReportRelativePeriod.today => tr('اليوم'),
        ReportRelativePeriod.thisWeek => tr('هذا الأسبوع'),
        ReportRelativePeriod.thisMonth => tr('هذا الشهر'),
        ReportRelativePeriod.lastMonth => tr('الشهر الماضي'),
        _ => tr('هذه السنة'),
      };

  String get _branchName => _branchId == null
      ? (widget.controller.access.allowedBranchIds == null
          ? tr('كل الفروع')
          : tr('فروعك'))
      : _branches.where((o) => o.value == _branchId).firstOrNull?.label ?? '';

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      key: const Key('report_dashboard_view'),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context),
            const SizedBox(height: 8),
            Expanded(
              child: _failed
                  ? Center(
                      child: TextButton.icon(
                        onPressed: _refresh,
                        icon: const Icon(PhosphorIconsBold.arrowClockwise),
                        label: Text(tr('تعذر تحميل اللوحة. أعد المحاولة.')),
                      ),
                    )
                  : data == null
                      ? const Center(child: CircularProgressIndicator())
                      : _body(data),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final data = _data;
    final muted =
        TextStyle(fontSize: FontScale.micro, color: context.picposMuted);
    String two(int v) => v.toString().padLeft(2, '0');
    String day(DateTime d) => '${two(d.day)}-${two(d.month)}-${d.year}';
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          tr('لوحة الإدارة'),
          style: TextStyle(
              fontSize: FontScale.title,
              fontWeight: FontWeight.w800,
              color: context.picposText),
        ),
        for (final p in _periods)
          ChoiceChip(
            key: ValueKey('dashboard_period_${p.name}'),
            label: Text(_presetLabel(p)),
            selected: _preset == p,
            onSelected: (_) {
              _preset = p;
              _refresh();
            },
          ),
        if (_branches.isNotEmpty)
          PopupMenuButton<Object>(
            key: const Key('dashboard_branch'),
            tooltip: tr('الفرع'),
            onSelected: (value) {
              // الصفر = كل الفروع: لا فرع رقمه صفر.
              _branchId = value == kNoRecordId ? null : value as int;
              _refresh();
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: kNoRecordId, child: Text(tr('كل الفروع'))),
              for (final o in _branches)
                PopupMenuItem(value: o.value, child: Text(o.label)),
            ],
            child: Chip(
              avatar: const Icon(PhosphorIconsBold.storefront, size: IconScale.small),
              label: Text(_branchName),
            ),
          ),
        IconButton(
          key: const Key('dashboard_refresh'),
          tooltip: tr('تحديث'),
          onPressed: _refresh,
          icon: const Icon(PhosphorIconsBold.arrowClockwise),
        ),
        IconButton(
          key: const Key('dashboard_close'),
          tooltip: tr('إغلاق'),
          onPressed: widget.onClose,
          icon: const Icon(PhosphorIconsBold.x),
        ),
        if (data != null)
          Text(
            '${tr('الفترة')}: ${day(data.period.from)} – ${day(data.period.to)}'
            '  ·  ${tr('العملة')}: ${data.currencyCode}'
            '  ·  ${tr('النطاق')}: $_branchName'
            '  ·  ${tr('آخر تحديث')}: '
            '${two(data.extractedAt.hour)}:${two(data.extractedAt.minute)}',
            key: const Key('dashboard_meta'),
            style: muted,
          ),
      ],
    );
  }

  Widget _body(DashboardData data) => SingleChildScrollView(
        // شريط التمرير بجانب البطاقات لا فوقها.
        padding: const EdgeInsetsDirectional.only(end: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DashboardCards(
              data: data,
              registry: widget.controller.registry,
              onOpen: _open,
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: DashboardTrendPanel(data: data, onOpen: _open),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: DashboardBranchPanel(data: data, onOpen: _open),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (data.reorder case final alert?)
                  Expanded(
                    child: DashboardAlertPanel(
                      panelKey: const Key('dashboard_reorder'),
                      title: tr('تنبيهات إعادة الطلب'),
                      countText: tr('{count} صنف تحت حد الطلب',
                          {'count': alert.count}),
                      alert: alert,
                      decimalPlaces: data.decimalPlaces,
                      money: false,
                      onOpen: _open,
                    ),
                  ),
                const SizedBox(width: 8),
                if (data.overdue case final alert?)
                  Expanded(
                    child: DashboardAlertPanel(
                      panelKey: const Key('dashboard_overdue'),
                      title: tr('ذمم متأخرة أكثر من 30 يوماً'),
                      countText:
                          tr('{count} عميل متأخر', {'count': alert.count}),
                      alert: alert,
                      decimalPlaces: data.decimalPlaces,
                      money: true,
                      onOpen: _open,
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
}
