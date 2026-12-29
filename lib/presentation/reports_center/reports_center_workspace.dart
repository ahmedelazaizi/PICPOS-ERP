import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/i18n/tr.dart';
import '../../core/permissions/permission_codes.dart';
import '../../core/widgets/app_toast.dart';
import '../../domain/reporting/reporting.dart';
import '../picpos_shell/picpos_header_actions.dart';
import 'analysis/report_breakdown.dart';
import 'analysis/report_chart_view.dart';
import 'analysis/report_comparison_view.dart';
import 'drill/report_document_dialog.dart';
import 'drill/report_document_search.dart';
import 'drill/report_drill.dart';
import 'drill/report_drill_view.dart';
import 'grid/report_grid.dart';
import 'library/report_library_controller.dart';
import 'library/report_view_dialog.dart';
import 'library/report_views_manager.dart';
import 'shell/reports_center_shell.dart';
import 'shell/reports_center_slots.dart';

/// مركز التقارير بمكتبته ورسمه ومقارنته ومسار تفاصيله.
///
/// [extra] ما تضيفه بقية الوحدات (التصدير، الجدولة، لوحة الإدارة)، ويأتي بعد
/// ما هنا.
class ReportsCenterWorkspace extends StatelessWidget {
  const ReportsCenterWorkspace({
    super.key,
    required this.library,
    required this.documents,
    this.extra = const ReportsCenterSlots(),
  });

  static const String drillViewId = 'drill';

  /// يملكه المستدعي مع متحكم المركز، فتبقى حالتهما عند العودة.
  final ReportLibraryController library;
  final ReportDocumentSource documents;
  final ReportsCenterSlots extra;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: library,
        builder: (context, _) => ReportsCenterShell(
          controller: library.center,
          slots: ReportsCenterSlots(
            links: [..._links(context), ...extra.links],
            resultActions: [
              if (_savesOpen) _saveAction(context),
              ...extra.resultActions,
            ],
            views: [..._views(context), ...extra.views],
            favorites: library.isLoaded
                ? ReportFavorites(
                    ids: library.library.favorites.toSet(),
                    onToggle: (key) =>
                        _report(context, library.toggleFavorite(key)),
                  )
                : null,
            onOpenDocument: (cell) => _openDocument(context, cell),
            onFindDocument: (number) =>
                findReportDocument(context, documents, number),
            selectsRows: extra.selectsRows,
          ),
        ),
      );

  // ── المكتبة ──────────────────────────────────────────────────────────────

  List<PicPosHeaderAction> _links(BuildContext context) => [
        PicPosHeaderAction(
          buttonKey: const Key('report_favorites'),
          icon: PhosphorIconsBold.star,
          label: tr('المفضلة'),
          priority: 2,
          choices: _entries(library.library.favorites, tr('لا مفضلة بعد')),
        ),
        PicPosHeaderAction(
          buttonKey: const Key('report_recent'),
          icon: PhosphorIconsBold.clockCounterClockwise,
          label: tr('الأخيرة'),
          priority: 3,
          choices: _entries(library.library.recent, tr('لم تفتح تقريراً بعد')),
        ),
        PicPosHeaderAction(
          buttonKey: const Key('report_saved_views'),
          icon: PhosphorIconsBold.bookmarks,
          label: tr('العروض المحفوظة'),
          priority: 4,
          onPressed: () async {
            // أحدث ما على الرئيسي: قد يكون حُفظ عرض من جهاز آخر.
            await _report(context, library.load());
            if (context.mounted) await showReportViewsManager(context, library);
          },
        ),
      ];

  List<PicPosHeaderChoice> _entries(List<String> keys, String empty) {
    final entries = [
      for (final key in keys)
        if (library.titleOf(key) case final title?)
          PicPosHeaderChoice(
              label: title, onSelected: () => library.open(key)),
    ];
    return entries.isEmpty
        ? [PicPosHeaderChoice(label: empty, onSelected: () {}, enabled: false)]
        : entries;
  }

  /// تقرير المصمم المشترك يفتحه من شورك معه، ويحفظه من يصمم وحده.
  bool get _savesOpen =>
      !(library.center.current?.definition.isCustom ?? false) ||
      library.center.access.can(PermissionCodes.reportsDesign);

  PicPosHeaderAction _saveAction(BuildContext context) => PicPosHeaderAction(
        buttonKey: const Key('report_save_view'),
        icon: PhosphorIconsBold.bookmarkSimple,
        label: tr('حفظ العرض'),
        priority: 3,
        onPressed: () => showReportViewDialog(context, library: library),
      );

  static Future<void> _report(
    BuildContext context,
    Future<String?> action,
  ) async {
    final failure = await action;
    if (failure != null && context.mounted) {
      AppToast.show(context, failure, type: ToastType.error);
    }
  }

  // ── العروض الأخرى للنتيجة ────────────────────────────────────────────────

  List<ReportsCenterView> _views(BuildContext context) {
    final center = library.center;
    return [
      ReportsCenterView(
        id: 'chart',
        label: tr('التحليل البياني'),
        appliesTo: (session) => ReportBreakdowns(center.registry, session)
            .chartMeasures
            .isNotEmpty,
        builder: (_) => ReportChartView(
          controller: center,
          session: center.current!,
          onDrill: _drill,
        ),
      ),
      ReportsCenterView(
        id: 'comparison',
        label: tr('المقارنة'),
        appliesTo: (session) =>
            ReportBreakdowns(center.registry, session).measures.isNotEmpty,
        builder: (_) => ReportComparisonView(
          controller: center,
          session: center.current!,
        ),
      ),
      ReportsCenterView(
        id: drillViewId,
        label: tr('مسار التفاصيل'),
        appliesTo: (session) => center.drillPathOf(session).isAvailable,
        builder: (context) => ReportDrillView(
          controller: center,
          session: center.current!,
          onOpenDocument: (cell) => _openDocument(context, cell),
        ),
      ),
    ];
  }

  void _drill(ReportField by, BreakdownItem item) {
    final center = library.center;
    final session = center.current!;
    center.drillFrom(
      session,
      ReportDrillStep(
        dimension: by.id,
        recordId: item.recordId ?? kNoRecordId,
        label: item.label,
        amount: item.totals[center.drillPathOf(session).lead.id],
      ),
      drillViewId,
    );
  }

  void _openDocument(BuildContext context, ReportDocumentRef cell) {
    if (cell.row['${cell.fieldId}.id'] case final int id) {
      showReportDocument(
        context,
        source: documents,
        reportId: library.center.current!.definition.id,
        documentId: id,
        number: '${cell.row[cell.fieldId]}',
      );
    }
  }
}
