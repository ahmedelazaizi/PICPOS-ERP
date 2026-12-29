import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../filters/report_filter_bar.dart';
import '../grid/report_value_format.dart';
import 'report_library_controller.dart';

/// اسم العرض وفترته ومن يراه. يُغلق بعد نجاح الحفظ وحده، والفشل يبقى فيه كي لا
/// يضيع ما كُتب.
///
/// من [existing] وحده: تعديل اسم عرض ومشاركته من «إدارة العروض» بلا مساس
/// بفلاتره. ومن التقرير المفتوح: حفظ ما يعرضه الآن.
Future<void> showReportViewDialog(
  BuildContext context, {
  required ReportLibraryController library,
  SavedReportView? existing,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _ReportViewDialog(library: library, existing: existing),
    );

class _ReportViewDialog extends StatefulWidget {
  const _ReportViewDialog({required this.library, this.existing});

  final ReportLibraryController library;
  final SavedReportView? existing;

  @override
  State<_ReportViewDialog> createState() => _ReportViewDialogState();
}

/// من يرى العرض: خاص، أو فرع بعينه، أو الكل.
typedef _Audience = (ReportViewVisibility, int?);

class _ReportViewDialogState extends State<_ReportViewDialog> {
  /// العرض الذي يُعدَّل: المطلوب، أو المفتوح الآن إن كان لهذا المستخدم.
  late final SavedReportView? _view = widget.existing ??
      switch (widget.library.center.current?.saved) {
        final view? when view.isMine => view,
        _ => null,
      };
  late final TextEditingController _name =
      TextEditingController(text: _view?.name ?? '');
  late _Audience _audience = (
    _view?.visibility ?? ReportViewVisibility.private,
    _view?.branchId,
  );
  late bool _isDefault = _view?.isDefault ?? false;
  late final List<ReportRelativePeriod> _periods = _matchingPeriods();
  late ReportRelativePeriod? _period = _view?.config.relativePeriod != null &&
          _periods.contains(_view!.config.relativePeriod)
      ? _view.config.relativePeriod
      : _periods.firstOrNull;
  bool _busy = false;
  String? _failure;

  bool get _keepsConfig => widget.existing != null;

  String get _reportId =>
      widget.existing?.reportId ?? widget.library.center.current!.definition.id;

  bool get _isCustom =>
      widget.library.center.registry.report(_reportId)?.isCustom ?? false;

  /// الفترات النسبية التي تساوي فترة التقرير اليوم، وفترته الافتراضية أولاً.
  List<ReportRelativePeriod> _matchingPeriods() {
    if (_keepsConfig) return const [];
    final center = widget.library.center;
    final session = center.current!;
    final period = (session.applied ?? session.draft).period;
    if (period == null) return const [];
    final usual = session.definition.defaultPeriod;
    return [
      for (final p in {usual, ...ReportRelativePeriod.values})
        if (p.resolve(center.today) == period) p,
    ];
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save({required bool asNew}) async {
    if (_name.text.trim().isEmpty) {
      setState(() => _failure = tr('اكتب اسم العرض'));
      return;
    }
    setState(() {
      _busy = true;
      _failure = null;
    });
    // بعد تعارض تُحدَّث المكتبة، فتُحسب الإعادة على آخر إصدار لا على ما فُتح.
    final opened = _view;
    final target =
        asNew || opened == null ? null : widget.library.view(opened.key) ?? opened;
    final failure = await widget.library.save(ReportViewDraft(
      id: target?.id,
      version: target?.version ?? 0,
      reportId: _reportId,
      name: _name.text,
      config: _keepsConfig
          ? target!.config
          : widget.library.center.captureView(relativePeriod: _period),
      visibility: _audience.$1,
      branchId: _audience.$2,
      isDefault: _isDefault,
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

  @override
  Widget build(BuildContext context) {
    final session = widget.library.center.current;
    final failure = _failure;
    return PicPosDialog(
      icon: PhosphorIconsBold.bookmarkSimple,
      title: _keepsConfig
          ? tr('تعديل العرض')
          : _isCustom
              ? tr('حفظ التقرير المخصص')
              : tr('حفظ العرض'),
      subtitle: widget.library.reportTitle(_reportId),
      width: 480,
      onCancel: _busy ? null : () => Navigator.pop(context),
      primaryAction: PicPosDialogAction(
        label: _view == null ? tr('حفظ') : tr('حفظ التعديل'),
        icon: PhosphorIconsBold.floppyDisk,
        busy: _busy,
        onPressed: _busy ? null : () => _save(asNew: _view == null),
      ),
      secondaryActions: [
        if (_view != null && !_keepsConfig)
          PicPosDialogAction(
            label: tr('حفظ كعرض جديد'),
            onPressed: _busy ? null : () => _save(asNew: true),
          ),
      ],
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
          label: tr('اسم العرض'),
          required: true,
          boxed: false,
          child: TextField(
            key: const Key('report_view_name'),
            controller: _name,
            autofocus: true,
            maxLength: 80,
            decoration: const InputDecoration(counterText: ''),
            onSubmitted: (_) => _save(asNew: _view == null),
          ),
        ),
        const SizedBox(height: 12),
        if (session?.definition.timing == ReportTiming.period &&
            !_keepsConfig) ...[
          PicPosDialogField(
            label: tr('الفترة عند فتح العرض'),
            boxed: false,
            child: _periodPicker(),
          ),
          const SizedBox(height: 12),
        ],
        if (_audiences.length > 1) ...[
          PicPosDialogField(
            label: tr('من يراه'),
            boxed: false,
            child: DropdownButtonFormField<_Audience>(
              key: const Key('report_view_audience'),
              initialValue: _audience,
              isExpanded: true,
              items: [
                for (final MapEntry(:key, :value) in _audiences.entries)
                  DropdownMenuItem(value: key, child: Text(value)),
              ],
              onChanged: (value) => setState(() => _audience = value!),
            ),
          ),
          const SizedBox(height: 4),
        ],
        // المخصص يُفتح باسمه، ولا تقرير تحته يُفتح به.
        if (!_isCustom)
          CheckboxListTile(
            key: const Key('report_view_default'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _isDefault,
            title: Text(tr('افتح به هذا التقرير دائماً')),
            onChanged: (value) => setState(() => _isDefault = value!),
          ),
      ],
    );
  }

  /// المشاركة لمن يملك صلاحيتها؛ والمشارَك سابقاً يبقى ظاهراً كي يُلغى.
  late final Map<_Audience, String> _audiences = {
    (ReportViewVisibility.private, null): tr('أنا فقط'),
    for (final MapEntry(:key, :value)
        in widget.library.library.shareBranches.entries)
      (ReportViewVisibility.branch, key): tr('مستخدمو فرع {name}', {'name': value}),
    if (widget.library.library.canShareWithAll)
      (ReportViewVisibility.all, null): tr('كل المستخدمين'),
    if (_audience.$1 != ReportViewVisibility.private &&
        !widget.library.library.canShareWithAll &&
        !widget.library.library.shareBranches.containsKey(_audience.$2))
      _audience: tr('مشترك حالياً'),
  };

  Widget _periodPicker() {
    final session = widget.library.center.current!;
    final filters = session.applied ?? session.draft;
    final fixed = '\u2066${ReportValueFormat.day(filters.from!)} – '
        '${ReportValueFormat.day(filters.to!)}\u2069';
    return DropdownButtonFormField<ReportRelativePeriod?>(
      key: const Key('report_view_period'),
      initialValue: _period,
      isExpanded: true,
      items: [
        for (final p in _periods)
          DropdownMenuItem(value: p, child: Text(reportPeriodLabel(p))),
        DropdownMenuItem(child: Text(tr('ثابتة: {range}', {'range': fixed}))),
      ],
      onChanged: (value) => setState(() => _period = value),
    );
  }
}
