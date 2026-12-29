import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../../services/reporting/export/report_file_builder.dart';
import '../../../services/reporting/export/report_pdf.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../grid/report_value_format.dart';
import 'report_export_job.dart';

/// صيغة الملف وصفوفه وورقه، ثم حالة الإنشاء. لا يُغلق قبل أن يعرف المستخدم
/// النتيجة.
Future<void> showReportExportDialog(
  BuildContext context, {
  required ReportExportJob Function() newJob,
  required bool printing,
}) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ReportExportDialog(newJob: newJob, printing: printing),
    );

class _ReportExportDialog extends StatefulWidget {
  const _ReportExportDialog({required this.newJob, required this.printing});

  final ReportExportJob Function() newJob;
  final bool printing;

  @override
  State<_ReportExportDialog> createState() => _ReportExportDialogState();
}

class _ReportExportDialogState extends State<_ReportExportDialog> {
  late ReportExportJob _job = widget.newJob();
  late ReportFileFormat _format =
      widget.printing ? ReportFileFormat.pdf : ReportFileFormat.xlsx;
  late bool _selectedOnly = _job.session.selection.isNotEmpty;
  late bool _landscape =
      _job.session.definition.orientation == ReportOrientation.landscape;
  ReportPaper _paper = ReportPaper.a4;
  ReportExportStage? _stage;
  String? _failure;
  String? _path;

  bool get _busy => _stage != null;

  @override
  void dispose() {
    _job.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final job = _job = widget.newJob();
    void onStage(ReportExportStage stage) {
      if (mounted && _job == job) setState(() => _stage = stage);
    }

    setState(() {
      _failure = null;
      // نافذة الحفظ تظهر أولاً، ويبقى الزر معطلاً خلفها.
      _stage = ReportExportStage.loading;
    });
    final choice = ReportExportChoice(
      format: _format,
      page: ReportPageSetup(paper: _paper, landscape: _landscape),
      selectedOnly: _selectedOnly,
    );
    final end = widget.printing
        ? await job.print(choice, onStage)
        : await job.export(choice, onStage);
    if (!mounted || _job != job) return;
    setState(() {
      _stage = null;
      _failure = end == ReportExportEnd.failed ? job.failure : null;
      _path = end == ReportExportEnd.done ? job.path : null;
    });
    if (widget.printing && end == ReportExportEnd.done) Navigator.pop(context);
  }

  void _stop() {
    _job.cancel();
    setState(() {
      _job = widget.newJob();
      _stage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final failure = _failure, path = _path;
    return PicPosDialog(
      icon: widget.printing
          ? PhosphorIconsBold.printer
          : PhosphorIconsBold.export,
      title: widget.printing ? tr('طباعة التقرير') : tr('تصدير التقرير'),
      subtitle: _job.session.definition.title(),
      width: 520,
      cancelLabel: _busy
          ? tr('إيقاف')
          : path == null
              ? null
              : tr('إغلاق'),
      onCancel: _busy ? _stop : () => Navigator.pop(context),
      primaryAction: path == null
          ? PicPosDialogAction(
              label: widget.printing ? tr('طباعة') : tr('تصدير'),
              icon: widget.printing
                  ? PhosphorIconsBold.printer
                  : PhosphorIconsBold.export,
              busy: _busy,
              onPressed: _busy ? null : _start,
            )
          : PicPosDialogAction(
              label: tr('فتح مكان الملف'),
              icon: PhosphorIconsBold.folderOpen,
              onPressed: () => _job.output.reveal(path),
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
        if (path != null)
          PicPosDialogBanner(
            icon: PhosphorIconsBold.checkCircle,
            // معزول الاتجاه: المسار لاتيني داخل جملة عربية.
            text: tr('حُفظ الملف: {path}', {'path': '\u2066$path\u2069'}),
            color: context.picposInk(PicPosTone.ok),
          )
        else if (_busy)
          _progress()
        else
          ..._options(),
      ],
    );
  }

  Widget _progress() => Semantics(
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(switch (_stage!) {
              ReportExportStage.loading => tr('جارٍ تحميل صفوف التقرير…'),
              ReportExportStage.writing => tr('جارٍ إنشاء الملف…'),
              ReportExportStage.output => widget.printing
                  ? tr('جارٍ فتح نافذة الطباعة…')
                  : tr('جارٍ حفظ الملف…'),
            }),
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
        ),
      );

  List<Widget> _options() {
    final selected = _job.session.selection.length;
    final total = _job.session.result?.rowCount ?? 0;
    return [
      if (!widget.printing) ...[
        _choices(tr('الصيغة'), _format, {
          ReportFileFormat.xlsx: 'Excel',
          ReportFileFormat.pdf: 'PDF',
          ReportFileFormat.csv: 'CSV',
        }, (value) => _format = value),
        const SizedBox(height: 14),
      ],
      if (selected > 0) ...[
        _choices(tr('الصفوف'), _selectedOnly, {
          true: tr('المحددة ({count})',
              {'count': ReportValueFormat.count(selected)}),
          false: tr('كل النتائج ({count})',
              {'count': ReportValueFormat.count(total)}),
        }, (value) => _selectedOnly = value),
        const SizedBox(height: 14),
      ],
      if (_format == ReportFileFormat.pdf) ...[
        _choices(tr('اتجاه الصفحة'), _landscape, {
          false: tr('طولي'),
          true: tr('عرضي'),
        }, (value) => _landscape = value),
        const SizedBox(height: 14),
        _choices(tr('حجم الورق'), _paper, const {
          ReportPaper.a4: 'A4',
          ReportPaper.a3: 'A3',
        }, (value) => _paper = value),
      ],
      if (_format == ReportFileFormat.csv)
        Text(tr('رؤوس وصفوف فقط، بلا عنوان ولا إجمالي، لاستيرادها في برنامج آخر.')),
    ];
  }

  Widget _choices<T extends Object>(
    String label,
    T value,
    Map<T, String> options,
    void Function(T) onPick,
  ) =>
      PicPosDialogField(
        label: label,
        boxed: false,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: SegmentedButton<T>(
            showSelectedIcon: false,
            segments: [
              for (final MapEntry(:key, value: text) in options.entries)
                ButtonSegment(value: key, label: Text(text)),
            ],
            selected: {value},
            onSelectionChanged: (picked) =>
                setState(() => onPick(picked.single)),
          ),
        ),
      );
}
