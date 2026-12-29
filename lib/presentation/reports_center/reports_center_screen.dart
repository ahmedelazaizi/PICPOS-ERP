import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/i18n/tr.dart';
import '../../core/logging/app_logger.dart';
import '../../core/permissions/permission_codes.dart';
import '../../core/widgets/app_toast.dart';
import '../../data/providers/feature_settings_providers.dart';
import '../../data/providers/providers.dart';
import '../../data/providers/report_center_providers.dart';
import '../../domain/reporting/reporting.dart';
import '../picpos_shell/b/picpos_b.dart';
import '../picpos_shell/picpos_empty_state.dart';
import '../providers/pending_picpos_report.dart';
import '../providers/screen_prefill.dart';
import '../users_picpos/screens/users_management_picpos_screen.dart';
import '../widgets/permission_guard.dart';
import 'dashboard/report_dashboard_actions.dart';
import 'designer/report_designer_actions.dart';
import 'drill/report_document_search.dart';
import 'export/report_export_actions.dart';
import 'grid/report_grid_layout.dart';
import 'library/report_library_controller.dart';
import 'reports_center_operations.dart';
import 'reports_center_requests.dart';
import 'reports_center_workspace.dart';
import 'schedule/report_schedule_actions.dart';
import 'schedule/report_schedule_controller.dart';
import 'share/report_share_actions.dart';
import 'shell/reports_center_controller.dart';
import 'shell/reports_center_slots.dart';

/// شاشة «التقارير»: المركز موصولاً بمستخدم هذا الجهاز وقاعدته أو رئيسيه.
///
/// تُفتح من الملاحة، وتستهلك طلبات الشريط الجانبي والمساعد
/// ([pendingPicposReport]). والقائمة هنا للعرض: كل تنفيذ يعيد فحص الصلاحية
/// والفروع على الرئيسي.
class ReportsCenterScreen extends ConsumerStatefulWidget {
  const ReportsCenterScreen({super.key}) : designs = false;

  /// شاشة «إعداد وتصميم التقارير»: المركز نفسه في تاب مستقل، يبدأ بالمصمم ولا
  /// يستهلك طلبات الشريط.
  const ReportsCenterScreen.designer({super.key}) : designs = true;

  final bool designs;

  @override
  ConsumerState<ReportsCenterScreen> createState() =>
      _ReportsCenterScreenState();
}

/// متحكمات مستخدم واحد بصلاحيات واحدة. تغيّر أي منهما يعني مجموعة جديدة، فلا
/// تبقى على الشاشة نتيجة لم يعد يحق عرضها.
class _OpenCenter {
  _OpenCenter({
    required this.userId,
    required this.grants,
    required this.engine,
    required this.center,
    required this.library,
    required this.schedules,
  });

  final int? userId;
  final String grants;
  final ReportEngine engine;
  final ReportsCenterController center;
  final ReportLibraryController library;
  final ReportScheduleController schedules;

  void dispose() {
    schedules.dispose();
    library.dispose();
    center.dispose();
  }
}

class _ReportsCenterScreenState extends ConsumerState<ReportsCenterScreen> {
  _OpenCenter? _open;

  @override
  void initState() {
    super.initState();
    if (!widget.designs) pendingPicposReport.addListener(_consumePending);
  }

  @override
  void dispose() {
    pendingPicposReport.removeListener(_consumePending);
    _open?.dispose();
    super.dispose();
  }

  // ── المتحكمات ────────────────────────────────────────────────────────────

  /// ما تراه الواجهة من صلاحيات المستخدم وفروعه وميزات الجهاز، نصاً يُقارن:
  /// إعادة قراءة الصلاحيات نفسها لا تُضيّع ما فتحه المستخدم.
  static String _grantsOf(ReportAccess access, ReportEnvironment environment) {
    final registry = ReportRegistry.standard;
    final codes = {
      PermissionCodes.reportsView,
      PermissionCodes.reportsExport,
      PermissionCodes.reportsShare,
      PermissionCodes.reportsSchedule,
      PermissionCodes.reportsDesign,
      for (final d in registry.definitions) ...d.permissions,
      for (final m in registry.measures) ?m.permission,
    };
    return [
      for (final c in codes)
        if (access.can(c)) c,
      '|',
      ...?access.allowedBranchIds?.map((id) => '$id'),
      if (access.allowedBranchIds == null) '*',
      '|',
      for (final d in registry.definitions)
        if (environment.allows(d)) d.id,
    ].join(' ');
  }

  _OpenCenter _centerFor(
    int? userId,
    ReportAccess access,
    ReportEnvironment environment,
  ) {
    final engine = ref.watch(reportEngineProvider);
    final options = ref.watch(reportFilterOptionSourceProvider);
    final libraryStore = ref.watch(reportLibraryStoreProvider);
    final scheduleStore = ref.watch(reportScheduleStoreProvider);
    final grants = _grantsOf(access, environment);
    final before = _open;
    if (before != null &&
        before.userId == userId &&
        before.grants == grants &&
        identical(before.engine, engine)) {
      return before;
    }
    final center = ReportsCenterController(
      engine: engine,
      optionSource: options,
      layoutStore: DeviceReportGridLayoutStore(userId: userId ?? -1),
      access: access,
      environment: environment,
    );
    final next = _open = _OpenCenter(
      userId: userId,
      grants: grants,
      engine: engine,
      center: center,
      library: ReportLibraryController(store: libraryStore, center: center),
      schedules:
          ReportScheduleController(store: scheduleStore, center: center),
    );
    unawaited(next.library.load());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      before?.dispose();
      if (!mounted || _open != next) return;
      // تغيّرت الصلاحيات والمستخدم نفسه: التقرير نفسه بلا نتيجته، أو سبب منعه.
      final current = before?.center.current?.definition;
      final report = current == null || current.isCustom ? null : current.id;
      if (report != null && before!.userId == userId) center.open(report);
      if (widget.designs) {
        if (before == null && canDesignReports(center)) {
          unawaited(designReport(context, center));
        }
        return;
      }
      _consumePending();
    });
    return next;
  }

  // ── الطلبات ──────────────────────────────────────────────────────────────

  /// يبقى الطلب معلّقاً حتى تُعرف صلاحيات المستخدم.
  void _consumePending() {
    final open = _open;
    if (!mounted || open == null) return;
    final request = pendingPicposReport.take();
    if (request == null) return;
    unawaited(_serve(open.center, request));
  }

  Future<void> _serve(
    ReportsCenterController center,
    PicposReportRequest request,
  ) async {
    final id = request.reportId;
    if (id == null) {
      final section = reportSectionOf(request.categoryId);
      if (section != null && center.sections.contains(section)) {
        center.selectSection(section);
      }
      return;
    }
    if (request.categoryId == kReportDocumentRequest) {
      return findReportDocument(
          context, ref.read(reportDocumentSourceProvider), id);
    }
    if (opensUsersScreen(id)) return _openUsers();
    center.open(reportIdFor(center, id));
    final prefill = request.prefill;
    if (prefill != null && center.current != null) {
      await _prefill(center, prefill);
    }
  }

  Future<void> _prefill(
    ReportsCenterController center,
    ScreenPrefill prefill,
  ) async {
    final session = center.current!;
    try {
      final filled = await prefilledDraft(center, prefill);
      if (!mounted || center.current != session) return;
      center
        ..showView(null)
        ..setDraft(filled.draft);
      if (filled.isComplete) return center.run();
      AppToast.show(context, tr('اختر الاسم المطلوب من الفلاتر ثم اعرض التقرير'),
          type: ToastType.info);
    } catch (error, stack) {
      AppLogger.instance.error('تعذرت تعبئة فلاتر التقرير', error, stack);
      if (!mounted) return;
      AppToast.show(context, ReportsCenterController.failureText(error),
          type: ToastType.error);
    }
  }

  Future<void> _openUsers() async {
    final granted = await ensurePermission(
      ref,
      context,
      PermissionCodes.usersManage,
      actionName: tr('صلاحيات المستخدمين'),
    );
    if (!granted || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const UsersManagementPicposScreen()));
  }

  // ── العرض ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(authProvider.select((s) => s.user?.id));
    final access = ref.watch(reportMenuAccessProvider);
    final environment = ref.watch(reportEnvironmentProvider);
    final granted = access.value, device = environment.value;
    // صلاحيات مستخدم سابق ما زالت في المزوّد لا تُعرض لمن بعده.
    final isStale = access.isLoading && _open?.userId != userId;
    final Widget body;
    if (granted != null && device != null && !isStale) {
      final open = _centerFor(userId, granted, device);
      body = widget.designs && !canDesignReports(open.center)
          ? PicPosEmptyState(
              icon: PhosphorIconsBold.lockSimple,
              title: tr('لا تملك صلاحية تصميم التقارير'),
            )
          : _workspace(open);
    } else if (access.hasError || environment.hasError) {
      body = PicPosEmptyState(
        icon: PhosphorIconsBold.warningCircle,
        title: tr('تعذر فتح مركز التقارير'),
        action: OutlinedButton(
          onPressed: () => ref
            ..invalidate(reportMenuAccessProvider)
            ..invalidate(reportEnvironmentProvider),
          child: Text(tr('إعادة المحاولة')),
        ),
      );
    } else {
      body = const Padding(
        padding: EdgeInsets.all(10),
        child: PicPosSkeleton(rowHeight: 38),
      );
    }
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: body,
    );
  }

  Widget _workspace(_OpenCenter open) {
    final center = open.center;
    final exports = ref.watch(reportExportSourceProvider);
    final documents = ref.watch(reportDocumentSourceProvider);
    final shares = ref.watch(reportShareStoreProvider);
    final countryCode = ref.watch(whatsAppCountryCodeProvider).value ?? '';
    // إجراءات المصمم تتبع التقرير المفتوح.
    return ListenableBuilder(
      key: ObjectKey(open),
      listenable: center,
      builder: (context, _) => ReportsCenterWorkspace(
        library: open.library,
        documents: documents,
        extra: ReportsCenterSlots(
          selectsRows: true,
          links: [
            ...reportOperationLinks(context, controller: center),
            ...reportDashboardLinks(context, controller: center),
            ...reportDesignerLinks(context, controller: center),
            ...reportScheduleLinks(context, open.schedules),
          ],
          resultActions: [
            ...reportDesignerActions(context, controller: center),
            ...reportExportActions(context,
                controller: center, source: exports),
            ...reportShareActions(
              context,
              controller: center,
              shares: shares,
              source: exports,
              countryCode: countryCode,
            ),
            ...reportScheduleActions(context, open.schedules),
          ],
        ),
      ),
    );
  }
}
