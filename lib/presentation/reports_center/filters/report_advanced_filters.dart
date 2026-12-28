import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../shell/reports_center_controller.dart';
import 'report_filter_draft.dart';
import 'report_filter_field.dart';

/// ما يعود من نافذة التصفية المتقدمة: المسوّدة، وهل يُنفَّذ التقرير بها.
typedef ReportAdvancedResult = ({ReportFilterDraft draft, bool run});

/// بقية فلاتر التقرير. التعديل على نسخة: الإلغاء لا يغيّر شيئاً.
Future<ReportAdvancedResult?> showReportAdvancedFilters(
  BuildContext context, {
  required ReportsCenterController controller,
  required List<ReportFilter> filters,
  required ReportFilterDraft draft,
}) =>
    showDialog<ReportAdvancedResult>(
      context: context,
      builder: (_) => _AdvancedFilters(
        controller: controller,
        filters: filters,
        draft: draft,
      ),
    );

class _AdvancedFilters extends StatefulWidget {
  const _AdvancedFilters({
    required this.controller,
    required this.filters,
    required this.draft,
  });

  final ReportsCenterController controller;
  final List<ReportFilter> filters;
  final ReportFilterDraft draft;

  @override
  State<_AdvancedFilters> createState() => _AdvancedFiltersState();
}

class _AdvancedFiltersState extends State<_AdvancedFilters> {
  late ReportFilterDraft _draft = widget.draft;

  void _close({required bool run}) =>
      Navigator.pop(context, (draft: _draft, run: run));

  void _clear() => setState(() {
        for (final f in widget.filters) {
          _draft = _draft.withValues(f.id, const [], widget.controller.registry);
        }
      });

  Widget _field(ReportFilter filter) => ReportFilterField(
        key: ValueKey('report_advanced_${filter.id}'),
        controller: widget.controller,
        filter: filter,
        draft: _draft,
        onChanged: (next) => setState(() => _draft = next),
      );

  @override
  Widget build(BuildContext context) {
    final filters = widget.filters;
    final isSet = filters.any((f) => _draft.valuesOf(f.id).isNotEmpty);
    return PicPosDialog(
      icon: PhosphorIconsBold.funnel,
      title: tr('تصفية متقدمة'),
      subtitle: tr('لا تتغير النتائج قبل عرض التقرير'),
      width: 640,
      onCancel: () => Navigator.pop(context),
      primaryAction: PicPosDialogAction(
        label: tr('عرض التقرير'),
        icon: PhosphorIconsBold.play,
        onPressed: () => _close(run: true),
      ),
      secondaryActions: [
        PicPosDialogAction(
          label: tr('مسح'),
          onPressed: isSet ? _clear : null,
        ),
        PicPosDialogAction(
          label: tr('تم'),
          onPressed: () => _close(run: false),
        ),
      ],
      body: [
        for (var i = 0; i < filters.length; i += 2)
          PicPosDialogRow(children: [
            _field(filters[i]),
            if (i + 1 < filters.length)
              _field(filters[i + 1])
            else
              const SizedBox.shrink(),
          ]),
      ],
    );
  }
}