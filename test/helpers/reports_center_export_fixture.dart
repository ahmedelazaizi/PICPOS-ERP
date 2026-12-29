import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/reports_center/export/report_export_actions.dart';
import 'package:picpos_erp/presentation/reports_center/export/report_file_output.dart';
import 'package:picpos_erp/presentation/reports_center/library/report_library_controller.dart';
import 'package:picpos_erp/presentation/reports_center/reports_center_workspace.dart';
import 'package:picpos_erp/presentation/reports_center/schedule/report_schedule_actions.dart';
import 'package:picpos_erp/presentation/reports_center/schedule/report_schedule_controller.dart';
import 'package:picpos_erp/presentation/reports_center/shell/reports_center_controller.dart';
import 'package:picpos_erp/presentation/reports_center/shell/reports_center_slots.dart';

import 'reports_center_fixture.dart';
import 'reports_center_workspace_fixture.dart';

/// بيانات الملف من المنفّذ الوهمي نفسه. [before] يؤخر أو يرمي.
class FakeExportSource implements ReportExportSource {
  FakeExportSource(this.engine);

  final ReportEngine engine;
  final List<(ReportUse use, int? selected)> calls = [];
  Future<void> Function()? before;

  @override
  Future<ReportExportData> load(
    ReportRequest request, {
    required ReportUse use,
    int? selectedRows,
  }) async {
    calls.add((use, selectedRows));
    await before?.call();
    final result = await engine.run(
        selectedRows == null ? request.whole() : request.firstRow(),
        access: ReportAccess(can: (_) => true));
    return ReportExportData(
        result: result, company: const ReportCompany(name: 'شركة النخبة'));
  }
}

/// قرص وطابعة في الذاكرة.
class MemoryFileOutput implements ReportFileOutput {
  final Map<String, List<int>> saved = {};
  final List<(String name, PdfPageFormat page)> printed = [];
  final List<String> suggested = [];

  /// `null` = أغلق المستخدم نافذة الحفظ.
  String? path = r'D:\reports\sales.csv';
  bool accepts = true;
  Object? failure;

  @override
  Future<String?> choosePath(String name, ReportFileFormat format) async {
    suggested.add(name);
    return path;
  }

  @override
  Future<String?> chooseFolder() async => r'D:\reports';

  @override
  Future<void> save(String path, List<int> bytes) async {
    if (failure case final error?) throw error;
    saved[path] = bytes;
  }

  @override
  Future<bool> printPdf(Uint8List bytes, String name, PdfPageFormat page) async {
    printed.add((name, page));
    return accepts;
  }

  @override
  Future<void> reveal(String path) async {}
}

/// جداول في الذاكرة بقواعد الإصدار نفسها.
class MemoryScheduleStore implements ReportScheduleStore {
  MemoryScheduleStore({this.onHost = true});

  final bool onHost;
  final Map<String, ReportSchedule> all = {};
  Object? failure;
  var _serial = 0;

  @override
  Future<ReportScheduleBook> load() async => ReportScheduleBook(
      schedules: [...all.values], canChooseFolder: onHost);

  @override
  Future<void> save(ReportScheduleDraft d) async {
    if (failure case final error?) throw error;
    final id = d.id ?? 's${++_serial}';
    final old = all[id];
    if (d.id != null && old?.version != d.version) {
      throw const ReportScheduleRejected(ReportScheduleIssue.conflict);
    }
    all[id] = ReportSchedule(
      id: id,
      version: d.version + 1,
      name: d.name,
      reportId: d.reportId,
      config: ReportViewConfig.decode(d.config.encode()),
      period: d.period,
      recurrence: d.recurrence,
      format: d.format,
      isActive: d.isActive,
      folder: d.folder,
      emails: d.emails,
      nextRunAt:
          d.isActive ? d.recurrence.after(DateTime(2026, 12, 27, 10)) : null,
      runs: old?.runs ?? const [],
    );
  }

  @override
  Future<void> delete(String id, {required int version}) async =>
      all.remove(id);

  @override
  Future<List<int>> file(String runId) async => [1, 2, 3];
}

/// المركز بالتصدير والجدولة كما تصله ت15 بالبرنامج.
Future<void> pumpExportCenter(
  WidgetTester tester,
  ReportsCenterController center, {
  required ReportExportSource source,
  required MemoryFileOutput output,
  ReportScheduleController? schedules,
  Size size = const Size(1366, 768),
  bool dark = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final library =
      ReportLibraryController(store: MemoryLibraryStore(), center: center);
  addTearDown(library.dispose);
  final plans = schedules ??
      ReportScheduleController(store: MemoryScheduleStore(), center: center);
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: dark ? PicPosTheme.darkTheme : PicPosTheme.lightTheme,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        body: Builder(
          builder: (context) => ReportsCenterWorkspace(
            library: library,
            documents: MockupDocuments(),
            extra: ReportsCenterSlots(
              selectsRows: true,
              links: reportScheduleLinks(context, plans, output: output),
              resultActions: [
                ...reportExportActions(context,
                    controller: center, source: source, output: output),
                ...reportScheduleActions(context, plans, output: output),
              ],
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

ReportsCenterController exportController(
  ReportEngine engine, {
  Set<String> without = const {},
}) =>
    reportsController(
      engine: engine,
      access: ReportAccess(can: (code) => !without.contains(code)),
    )..open('sales_main');
