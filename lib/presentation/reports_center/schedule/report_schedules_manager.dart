import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../export/report_file_output.dart';
import '../grid/report_value_format.dart';
import 'report_schedule_controller.dart';
import 'report_schedule_dialog.dart';
import 'report_schedule_labels.dart';

/// جداول المستخدم: إيقاف وتعديل وحذف، وسجل كل جدولة وملفاتها.
Future<void> showReportSchedulesManager(
  BuildContext context, {
  required ReportScheduleController schedules,
  required ReportFileOutput output,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _SchedulesManager(schedules, output),
    );

class _SchedulesManager extends StatefulWidget {
  const _SchedulesManager(this.schedules, this.output);

  final ReportScheduleController schedules;
  final ReportFileOutput output;

  @override
  State<_SchedulesManager> createState() => _SchedulesManagerState();
}

class _SchedulesManagerState extends State<_SchedulesManager> {
  ReportSchedule? _deleting;
  String? _failure;

  /// الجدولة المفتوح سجلها.
  String? _openId;

  ReportScheduleController get _schedules => widget.schedules;

  @override
  void initState() {
    super.initState();
    _run(_schedules.load());
  }

  Future<void> _run(Future<String?> action) async {
    final failure = await action;
    if (mounted) setState(() => _failure = failure);
  }

  Future<void> _saveFile(ReportSchedule schedule, ReportScheduleRun run) async {
    final format = run.format ?? schedule.format;
    final path = await widget.output.choosePath(
        '${schedule.name} ${ReportValueFormat.day(run.dueAt)}'
        '.${format.extension}',
        format);
    if (path == null) return;
    await _run(_schedules.withFile(
        run, (bytes) => widget.output.save(path, bytes)));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _schedules,
        builder: (context, _) {
          final all = _schedules.book.schedules;
          return PicPosDialog(
            icon: PhosphorIconsBold.calendarCheck,
            title: tr('التقارير المجدولة'),
            width: 760,
            scrollable: false,
            cancelLabel: tr('إغلاق'),
            onCancel: () => Navigator.pop(context),
            ask: _ask(),
            body: [
              if (_failure case final failure?) ...[
                PicPosDialogBanner(
                  icon: PhosphorIconsBold.warningCircle,
                  text: failure,
                  color: context.picposInk(PicPosTone.bad),
                ),
                const SizedBox(height: 10),
              ],
              SizedBox(
                height: 420,
                child: !_schedules.isLoaded
                    ? _failure == null
                        ? const PicPosSkeleton(rows: 4)
                        : null
                    : all.isEmpty
                        ? PicPosEmptyState(
                            icon: PhosphorIconsBold.calendarCheck,
                            title: tr('لا تقارير مجدولة'),
                            hint: tr('اعرض تقريراً ثم اضغط «جدولة».'),
                          )
                        : ListView(children: [
                            for (final s in all) ...[
                              _tile(context, s),
                              if (s.id == _openId) _history(context, s),
                              Divider(height: 1, color: context.picposHairline),
                            ],
                          ]),
              ),
            ],
          );
        },
      );

  Widget? _ask() {
    final deleting = _deleting;
    if (deleting == null) return null;
    return PicPosDialogAsk(
      title: tr('حذف الجدولة «{name}»؟', {'name': deleting.name}),
      message: tr('لن تُنفَّذ بعد الآن، ولن تظهر ملفاتها السابقة هنا.'),
      actions: [
        OutlinedButton(
          onPressed: () => setState(() => _deleting = null),
          child: Text(tr('إلغاء')),
        ),
        FilledButton(
          key: const Key('report_schedule_delete_confirm'),
          style: PicPosButtonStyles.danger(),
          onPressed: () {
            setState(() => _deleting = null);
            _run(_schedules.delete(deleting));
          },
          child: Text(tr('حذف')),
        ),
      ],
    );
  }

  Widget _tile(BuildContext context, ReportSchedule s) {
    final open = s.id == _openId;
    final next = s.nextRunAt;
    return SizedBox(
      key: ValueKey('report_schedule_${s.name}'),
      height: 72,
      child: Row(children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _openId = open ? null : s.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(children: [
                Icon(
                    open
                        ? PhosphorIconsBold.caretUp
                        : PhosphorIconsBold.caretDown,
                    size: IconScale.small,
                    color: context.picposMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: FontScale.body,
                          fontWeight: FontWeight.w800,
                          color: context.picposText,
                        ),
                      ),
                      _caption(context, [
                        _schedules.reportTitle(s.reportId),
                        s.format.name.toUpperCase(),
                        reportRecurrenceLabel(s.recurrence),
                      ].join(' • ')),
                      _caption(
                          context,
                          next == null
                              ? tr('موقوفة')
                              : tr('التالي: {time}', {'time': ltrMoment(next)})),
                    ],
                  ),
                ),
                if (s.runs.firstOrNull case final last?)
                  _state(context, last.state),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Switch(
          key: ValueKey('report_schedule_active_${s.name}'),
          value: s.isActive,
          onChanged: (on) => _run(_schedules.setActive(s, active: on)),
        ),
        const SizedBox(width: 4),
        PicPosIconButton(
          key: ValueKey('report_schedule_edit_${s.name}'),
          icon: PhosphorIconsBold.pencilSimple,
          tooltip: tr('تعديل الجدولة'),
          dense: true,
          onPressed: () => showReportScheduleDialog(context,
              schedules: _schedules, output: widget.output, existing: s),
        ),
        const SizedBox(width: 4),
        PicPosIconButton(
          key: ValueKey('report_schedule_delete_${s.name}'),
          icon: PhosphorIconsBold.trash,
          tooltip: tr('حذف'),
          dense: true,
          tone: PicPosTone.bad,
          onPressed: () => setState(() => _deleting = s),
        ),
        const SizedBox(width: 10),
      ]),
    );
  }

  Widget _caption(BuildContext context, String text) => Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: FontScale.caption,
          fontWeight: FontWeight.w600,
          color: context.picposMuted,
        ),
      );

  Widget _state(BuildContext context, ReportRunState state) => Text(
        state.label,
        style: TextStyle(
          fontSize: FontScale.caption,
          fontWeight: FontWeight.w800,
          color: context.picposInk(switch (state) {
            ReportRunState.succeeded => PicPosTone.ok,
            ReportRunState.failed || ReportRunState.denied => PicPosTone.bad,
            ReportRunState.partial || ReportRunState.missed => PicPosTone.warn,
            ReportRunState.queued ||
            ReportRunState.running ||
            ReportRunState.cancelled =>
              PicPosTone.brand,
          }),
        ),
      );

  Widget _history(BuildContext context, ReportSchedule s) => Container(
        color: context.picposField,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (s.runs.isEmpty) _caption(context, tr('لم تُنفَّذ بعد')),
            for (final run in s.runs)
              SizedBox(
                key: ValueKey('report_run_${run.id}'),
                height: 32,
                child: Row(children: [
                  SizedBox(
                      width: 170, child: _caption(context, ltrMoment(run.dueAt))),
                  SizedBox(width: 150, child: _state(context, run.state)),
                  Expanded(child: _caption(context, _detail(run))),
                  if (run.hasFile)
                    PicPosIconButton(
                      key: ValueKey('report_run_file_${run.id}'),
                      icon: PhosphorIconsBold.downloadSimple,
                      tooltip: tr('حفظ الملف'),
                      dense: true,
                      onPressed: () => _saveFile(s, run),
                    ),
                ]),
              ),
          ],
        ),
      );

  static String _detail(ReportScheduleRun run) => [
        if (run.rowCount case final rows?)
          tr('{count} صف', {'count': ReportValueFormat.count(rows)}),
        if (run.attempts > 1)
          tr('المحاولات: {count}', {'count': '${run.attempts}'}),
        ?run.error?.message,
      ].join(' • ');
}
