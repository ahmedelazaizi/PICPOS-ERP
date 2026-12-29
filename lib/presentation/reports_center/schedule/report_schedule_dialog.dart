import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../export/report_file_output.dart';
import 'report_schedule_controller.dart';
import 'report_schedule_labels.dart';

/// موعد التقرير وفترته وصيغته. من [existing] تعديل جدولة بلا مساس بفلاترها،
/// ومن التقرير المفتوح جدولة جديدة لما يعرضه الآن.
///
/// يُغلق بعد نجاح الحفظ وحده.
Future<void> showReportScheduleDialog(
  BuildContext context, {
  required ReportScheduleController schedules,
  required ReportFileOutput output,
  ReportSchedule? existing,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _ReportScheduleDialog(
          schedules: schedules, output: output, existing: existing),
    );

class _ReportScheduleDialog extends StatefulWidget {
  const _ReportScheduleDialog({
    required this.schedules,
    required this.output,
    this.existing,
  });

  final ReportScheduleController schedules;
  final ReportFileOutput output;
  final ReportSchedule? existing;

  @override
  State<_ReportScheduleDialog> createState() => _ReportScheduleDialogState();
}

class _ReportScheduleDialogState extends State<_ReportScheduleDialog> {
  late final ReportDefinition _definition = switch (widget.existing) {
    final s? => widget.schedules.center.registry.report(s.reportId)!,
    null => widget.schedules.center.current!.definition,
  };
  late final TextEditingController _name = TextEditingController(
      text: widget.existing?.name ??
          widget.schedules.center.current!.title);
  late final List<ReportRelativePeriod> _periods =
      reportSchedulePeriods(_definition.timing);
  late ReportRelativePeriod _period =
      widget.existing?.period ?? _usualPeriod();
  late ReportFrequency _frequency =
      widget.existing?.recurrence.frequency ?? ReportFrequency.daily;
  late int _minute = widget.existing?.recurrence.minuteOfDay ?? 8 * 60;
  late Set<int> _weekdays = widget.existing?.recurrence.weekdays.isNotEmpty ==
          true
      ? widget.existing!.recurrence.weekdays
      : {DateTime.saturday};
  late int _monthDay = widget.existing?.recurrence.monthDay ?? 1;
  late ReportFileFormat _format =
      widget.existing?.format ?? ReportFileFormat.pdf;
  late String? _folder = widget.existing?.folder;
  late final TextEditingController _emails = TextEditingController(
      text: widget.existing?.emails.join(', ') ?? '');
  bool _busy = false;
  String? _failure;

  /// تقرير الصباح يكون عن أمس عادةً؛ وتقارير الفترات الأطول بفترتها.
  ReportRelativePeriod _usualPeriod() {
    final usual = _definition.defaultPeriod;
    if (_definition.timing == ReportTiming.current) return _periods.first;
    return usual == ReportRelativePeriod.today || !_periods.contains(usual)
        ? ReportRelativePeriod.yesterday
        : usual;
  }

  @override
  void dispose() {
    _name.dispose();
    _emails.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      return setState(() => _failure = tr('اكتب اسم الجدولة'));
    }
    if (_frequency == ReportFrequency.weekly && _weekdays.isEmpty) {
      return setState(() => _failure = tr('اختر يوماً واحداً على الأقل'));
    }
    setState(() {
      _busy = true;
      _failure = null;
    });
    // بعد تعارض تُحدَّث القائمة، فتُحسب الإعادة على آخر إصدار.
    final opened = widget.existing;
    final target =
        opened == null ? null : widget.schedules.schedule(opened.id) ?? opened;
    final failure = await widget.schedules.save(ReportScheduleDraft(
      id: target?.id,
      version: target?.version ?? 0,
      name: _name.text,
      reportId: _definition.id,
      config: target?.config ??
          widget.schedules.center.captureView(relativePeriod: _period),
      period: _period,
      recurrence: ReportRecurrence(
        frequency: _frequency,
        minuteOfDay: _minute,
        weekdays: _weekdays,
        monthDay: _monthDay,
      ),
      format: _format,
      isActive: target?.isActive ?? true,
      folder: _folder,
      emails: [
        for (final e in _emails.text.split(RegExp(r'[,;،\s]+')))
          if (e.isNotEmpty) e,
      ],
    ));
    if (!mounted) return;
    if (failure == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _busy = false;
        _failure = failure;
      });
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _minute ~/ 60, minute: _minute % 60),
    );
    if (picked != null && mounted) {
      setState(() => _minute = picked.hour * 60 + picked.minute);
    }
  }

  Future<void> _pickFolder() async {
    final folder = await widget.output.chooseFolder();
    if (folder != null && mounted) setState(() => _folder = folder);
  }

  @override
  Widget build(BuildContext context) {
    final failure = _failure;
    return PicPosDialog(
      icon: PhosphorIconsBold.calendarCheck,
      title: widget.existing == null
          ? tr('جدولة التقرير')
          : tr('تعديل الجدولة'),
      subtitle: _definition.title(),
      width: 560,
      onCancel: _busy ? null : () => Navigator.pop(context),
      primaryAction: PicPosDialogAction(
        label: tr('حفظ'),
        icon: PhosphorIconsBold.floppyDisk,
        busy: _busy,
        onPressed: _busy ? null : _save,
      ),
      body: [
        if (failure != null) ...[
          PicPosDialogBanner(
            icon: PhosphorIconsBold.warningCircle,
            text: failure,
            color: context.picposInk(PicPosTone.bad),
          ),
          const SizedBox(height: 12),
        ],
        PicPosDialogField(
          label: tr('اسم الجدولة'),
          required: true,
          boxed: false,
          child: TextField(
            key: const Key('report_schedule_name'),
            controller: _name,
            maxLength: 80,
            decoration: const InputDecoration(counterText: ''),
          ),
        ),
        const SizedBox(height: 12),
        _pair(
          _menu(
            'report_schedule_frequency',
            tr('التكرار'),
            _frequency,
            {for (final f in ReportFrequency.values) f: reportFrequencyLabel(f)},
            (value) => _frequency = value,
          ),
          PicPosDialogField(
            label: tr('الوقت'),
            boxed: false,
            child: OutlinedButton.icon(
              key: const Key('report_schedule_time'),
              onPressed: _pickTime,
              icon: const Icon(PhosphorIconsBold.clock),
              label: Text(reportClockLabel(_minute)),
            ),
          ),
        ),
        if (_frequency == ReportFrequency.weekly) ...[
          const SizedBox(height: 12),
          _weekdayChips(),
        ],
        if (_frequency == ReportFrequency.monthly) ...[
          const SizedBox(height: 12),
          _menu(
            'report_schedule_month_day',
            tr('اليوم من الشهر'),
            _monthDay,
            {for (var d = 1; d <= 31; d++) d: reportMonthDayLabel(d)},
            (value) => _monthDay = value,
          ),
        ],
        const SizedBox(height: 12),
        _pair(
          _periods.length == 1
              ? PicPosDialogField(
                  label: tr('الفترة'),
                  boxed: false,
                  child: Text(tr('الوضع وقت التنفيذ')),
                )
              : _menu(
                  'report_schedule_period',
                  tr('الفترة'),
                  _period,
                  {
                    for (final p in _periods)
                      p: reportSchedulePeriodLabel(p, _definition.timing),
                  },
                  (value) => _period = value,
                ),
          _menu(
            'report_schedule_format',
            tr('الصيغة'),
            _format,
            const {
              ReportFileFormat.pdf: 'PDF',
              ReportFileFormat.xlsx: 'Excel',
              ReportFileFormat.csv: 'CSV',
            },
            (value) => _format = value,
          ),
        ),
        const SizedBox(height: 12),
        _folderField(),
        if (widget.schedules.center.access
            .can(PermissionCodes.reportsShare)) ...[
          const SizedBox(height: 12),
          PicPosDialogField(
            label: tr('إرسال بالبريد إلى (اختياري)'),
            boxed: false,
            child: TextField(
              key: const Key('report_schedule_emails'),
              controller: _emails,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                  hintText: tr('يفصل بين العناوين فاصلة')),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Text(
          tr('يعمل على الجهاز الرئيسي والبرنامج مفتوح. وإن كان مغلقاً يُنفَّذ آخر موعد فائت عند فتحه.'),
          style: TextStyle(color: context.picposMuted),
        ),
      ],
    );
  }

  static Widget _pair(Widget first, Widget second) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          const SizedBox(width: 12),
          Expanded(child: second),
        ],
      );

  Widget _menu<T extends Object>(
    String key,
    String label,
    T value,
    Map<T, String> options,
    void Function(T) onPick,
  ) =>
      PicPosDialogField(
        label: label,
        boxed: false,
        child: DropdownButtonFormField<T>(
          key: Key(key),
          initialValue: value,
          isExpanded: true,
          items: [
            for (final MapEntry(:key, value: text) in options.entries)
              DropdownMenuItem(value: key, child: Text(text)),
          ],
          onChanged: (picked) => setState(() => onPick(picked!)),
        ),
      );

  Widget _weekdayChips() => PicPosDialogField(
        label: tr('الأيام'),
        boxed: false,
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final day in kReportWeekdays)
              FilterChip(
                key: ValueKey('report_schedule_day_$day'),
                label: Text(reportWeekdayLabel(day)),
                selected: _weekdays.contains(day),
                onSelected: (on) => setState(() => _weekdays = {
                      for (final d in kReportWeekdays)
                        if (d == day ? on : _weekdays.contains(d)) d,
                    }),
              ),
          ],
        ),
      );

  Widget _folderField() {
    final folder = _folder;
    final canChoose = widget.schedules.book.canChooseFolder;
    return PicPosDialogField(
      label: tr('نسخة في مجلد (اختياري)'),
      boxed: false,
      child: Row(children: [
        Expanded(
          child: Text(
            folder ??
                (canChoose
                    ? tr('بلا مجلد: الملف في «المجدولة» وحدها')
                    : tr('يُحدَّد من الجهاز الرئيسي نفسه')),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textDirection: folder == null ? null : TextDirection.ltr,
            textAlign: folder == null ? null : TextAlign.right,
          ),
        ),
        if (folder != null)
          PicPosIconButton(
            key: const Key('report_schedule_folder_clear'),
            icon: PhosphorIconsBold.x,
            tooltip: tr('بلا مجلد'),
            dense: true,
            onPressed: () => setState(() => _folder = null),
          ),
        if (canChoose) ...[
          const SizedBox(width: 6),
          OutlinedButton(
            key: const Key('report_schedule_folder'),
            onPressed: _pickFolder,
            child: Text(tr('اختيار مجلد')),
          ),
        ],
      ]),
    );
  }
}
