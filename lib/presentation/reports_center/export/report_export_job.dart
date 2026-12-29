import 'dart:io';
import 'dart:typed_data';

import '../../../core/i18n/tr.dart';
import '../../../core/logging/app_logger.dart';
import '../../../domain/reporting/reporting.dart';
import '../../../services/reporting/export/report_file_builder.dart';
import '../../../services/reporting/export/report_sheet.dart';
import '../../../services/reporting/export/report_sheet_builder.dart';
import '../shell/report_session.dart';
import '../shell/reports_center_controller.dart';
import 'report_file_output.dart';

/// ما اختاره المستخدم في نافذة التصدير أو الطباعة.
class ReportExportChoice {
  const ReportExportChoice({
    required this.format,
    this.page = const ReportPageSetup(),
    this.selectedOnly = false,
  });

  final ReportFileFormat format;
  final ReportPageSetup page;
  final bool selectedOnly;
}

enum ReportExportStage { loading, writing, output }

enum ReportExportEnd { done, dismissed, cancelled, failed }

typedef ReportFileBuild = Future<Uint8List> Function(
  ReportSheet sheet,
  ReportFileFormat format, {
  ReportPageSetup page,
});

/// تصدير واحد أو طباعة واحدة لما يعرضه الجدول، بفلاتره المطبَّقة لا المعدَّلة.
class ReportExportJob {
  ReportExportJob({
    required this.session,
    required this.source,
    required this.output,
    required this.registry,
    this.build = buildReportFile,
  });

  final ReportSession session;
  final ReportExportSource source;
  final ReportFileOutput output;
  final ReportRegistry registry;
  final ReportFileBuild build;

  bool _cancelled = false;

  /// مسار الملف بعد الحفظ.
  String? path;
  String? failure;

  /// لا يوقف استعلاماً بدأ على الرئيسي، لكن لا يُكتب ملف بعده.
  void cancel() => _cancelled = true;

  /// يُسأل عن المسار أولاً: من يغلق النافذة لا ينتظر ملفاً ولا يُسجَّل عليه
  /// تصدير.
  Future<ReportExportEnd> export(
    ReportExportChoice choice,
    void Function(ReportExportStage) onStage,
  ) =>
      _guard(() async {
        final request = session.request(session.applied!);
        final target = await output.choosePath(
            reportFileName(session.definition, request, choice.format,
                title: session.title),
            choice.format);
        if (_cancelled) return ReportExportEnd.cancelled;
        if (target == null) return ReportExportEnd.dismissed;
        final (bytes, _) =
            await _produce(request, choice, ReportUse.export, onStage);
        if (_cancelled) return ReportExportEnd.cancelled;
        onStage(ReportExportStage.output);
        await output.save(target, bytes);
        path = target;
        return ReportExportEnd.done;
      });

  Future<ReportExportEnd> print(
    ReportExportChoice choice,
    void Function(ReportExportStage) onStage,
  ) =>
      _guard(() async {
        final request = session.request(session.applied!);
        final (bytes, sheet) =
            await _produce(request, choice, ReportUse.print, onStage);
        if (_cancelled) return ReportExportEnd.cancelled;
        onStage(ReportExportStage.output);
        final printed = await output.printPdf(
            bytes, sheet.title, choice.page.formatFor(sheet));
        return printed ? ReportExportEnd.done : ReportExportEnd.dismissed;
      });

  Future<(Uint8List, ReportSheet)> _produce(
    ReportRequest request,
    ReportExportChoice choice,
    ReportUse use,
    void Function(ReportExportStage) onStage,
  ) async {
    onStage(ReportExportStage.loading);
    final selection =
        choice.selectedOnly ? [...session.selection.values] : null;
    final order = [...session.layout.visible];
    final data = await source.load(request,
        use: use, selectedRows: selection?.length);
    final sheet = buildReportSheet(
      data: data,
      request: request,
      order: order,
      selection: selection,
      registry: registry,
      title: session.title,
    );
    if (_cancelled) return (Uint8List(0), sheet);
    onStage(ReportExportStage.writing);
    return (await build(sheet, choice.format, page: choice.page), sheet);
  }

  Future<ReportExportEnd> _guard(
      Future<ReportExportEnd> Function() action) async {
    try {
      return await action();
    } on FileSystemException catch (error, stack) {
      AppLogger.instance.error('تعذر حفظ ملف التقرير', error, stack);
      failure = tr('تعذر حفظ الملف. قد يكون مفتوحاً في برنامج آخر، أو لا تملك الكتابة في هذا المجلد.');
    } on ReportRejected catch (rejected) {
      failure = ReportsCenterController.failureText(rejected);
    } catch (error, stack) {
      AppLogger.instance
          .error('فشل تصدير التقرير ${session.definition.id}', error, stack);
      failure = tr('تعذر إنشاء الملف. تحقق من الاتصال ثم أعد المحاولة.');
    }
    return _cancelled ? ReportExportEnd.cancelled : ReportExportEnd.failed;
  }
}
