import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../grid/report_grid_cells.dart';
import '../shell/reports_center_controller.dart';

/// ينتظر [future]: هيكل تحميل، ثم المحتوى، أو سبب الفشل مع إعادة المحاولة.
/// لا رقم يُعرض قبل اكتمال النتيجة.
class ReportFutureView<T extends Object> extends StatelessWidget {
  const ReportFutureView({
    super.key,
    required this.future,
    required this.onRetry,
    required this.builder,
  });

  final Future<T> future;
  final VoidCallback onRetry;
  final Widget Function(BuildContext context, T value) builder;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Semantics(
              label: tr('جارٍ تنفيذ التقرير'),
              child: const SingleChildScrollView(
                physics: NeverScrollableScrollPhysics(),
                child: PicPosSkeleton(rows: 6, rowHeight: 32),
              ),
            );
          }
          final error = snapshot.error;
          if (error != null) {
            return PicPosEmptyState(
              icon: PhosphorIconsBold.warningCircle,
              title: ReportsCenterController.failureText(error),
              // المحجوب لا يفيده تكرار الطلب.
              action: error is ReportRejected
                  ? null
                  : FilledButton.icon(
                      key: const Key('report_analysis_retry'),
                      onPressed: onRetry,
                      icon: const Icon(PhosphorIconsBold.arrowClockwise),
                      label: Text(tr('إعادة المحاولة')),
                    ),
            );
          }
          return builder(context, snapshot.requireData);
        },
      );
}

/// شريط اختيارات العرض: قوائم في البداية وإجمالي في النهاية.
class ReportAnalysisBar extends StatelessWidget {
  const ReportAnalysisBar({super.key, required this.menus, this.trailing});

  final List<Widget> menus;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.picposHairline)),
        ),
        child: Row(
          children: [
            Expanded(child: Wrap(spacing: 4, children: menus)),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ],
        ),
      );
}

/// رقم بارز في نهاية الشريط: «المجموع 9,271.550 JOD».
class ReportAnalysisTotal extends StatelessWidget {
  const ReportAnalysisTotal({
    super.key,
    required this.label,
    required this.value,
    this.unit,
  });

  final String label;
  final String value;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(
      fontSize: FontScale.caption,
      fontWeight: FontWeight.w700,
      color: context.picposMuted,
    );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: small),
      const SizedBox(width: 8),
      Text(
        picposSigned(value),
        style: TextStyle(
          fontSize: FontScale.title,
          fontWeight: FontWeight.w800,
          color: context.picposText,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      if (unit != null) ...[const SizedBox(width: 4), Text(unit!, style: small)],
    ]);
  }
}

class ReportMiniColumn {
  const ReportMiniColumn(this.label, {this.flex = 1, this.numeric = true});

  final String label;
  final int flex;
  final bool numeric;
}

class ReportMiniRow {
  const ReportMiniRow(this.cells, {this.onOpen, this.key});

  final List<String> cells;

  /// يجعل الخلية الأولى رابطاً.
  final VoidCallback? onOpen;
  final Key? key;
}

/// جدول صغير برأس الجدول الرئيسي وألوانه، لصفوف قليلة لا تُفرز ولا تُرقَّم.
class ReportMiniTable extends StatelessWidget {
  const ReportMiniTable({
    super.key,
    required this.columns,
    required this.rows,
    this.total,
    this.shrink = false,
  });

  final List<ReportMiniColumn> columns;
  final List<ReportMiniRow> rows;
  final ReportMiniRow? total;

  /// داخل صفحة تُمرَّر كلها: الجدول بطول صفوفه.
  final bool shrink;

  @override
  Widget build(BuildContext context) {
    final list = ListView.builder(
      padding: EdgeInsets.zero,
      primary: false,
      shrinkWrap: shrink,
      physics: shrink ? const NeverScrollableScrollPhysics() : null,
      itemExtent: kReportGridRowHeight,
      itemCount: rows.length,
      itemBuilder: (context, i) => Material(
        key: rows[i].key,
        color: i.isEven
            ? context.picposCard
            : Color.alphaBlend(context.picposField.withValues(alpha: .55),
                context.picposCard),
        child: _line(rows[i]),
      ),
    );
    return Column(
      mainAxisSize: shrink ? MainAxisSize.min : MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: kReportGridHeaderHeight,
          color: AppColors.primaryDark,
          child: Row(children: [
            for (final c in columns)
              Expanded(
                flex: c.flex,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: c.numeric
                      ? Alignment.centerRight
                      : AlignmentDirectional.centerStart,
                  child: Text(
                    c.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: FontScale.compat125,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textOnDark,
                    ),
                  ),
                ),
              ),
          ]),
        ),
        if (shrink) list else Expanded(child: list),
        if (total case final row?)
          Container(
            height: kReportGridHeaderHeight,
            color:
                Color.alphaBlend(context.picposSel2, context.picposCard),
            child: _line(row, strong: true),
          ),
      ],
    );
  }

  Widget _line(ReportMiniRow row, {bool strong = false}) => Row(children: [
        for (final (i, c) in columns.indexed)
          Expanded(
            flex: c.flex,
            child: ReportGridValueCell(
              text: row.cells[i],
              numeric: c.numeric,
              strong: strong,
              tooltip: !c.numeric,
              onOpen: i == 0 ? row.onOpen : null,
            ),
          ),
      ]);
}
