// «الأداء المالي» (لوحة المدير المالي) — PicPos وحدَها.
//
// الصلاحيّةُ `PermissionCodes.dashboardFinanceView` للشاشة **ولكلّ** بياناتها.
// بلا صلاحيّةٍ: قفلٌ و«غير متاح»، ولا يُبنى أيُّ ودجتٍ يراقب مزوِّداً ماليّاً —
// فلا يجري أيُّ استعلام (والمزوِّداتُ نفسُها تُرجِع `FinanceLocked` والخدمةُ
// تتحقّق من القاعدة مرّةً ثالثة).
//
// البياناتُ من `finance_dashboard_providers.dart` وحدَها؛ لا قراءةَ مباشرةً من
// `dashboardKpiProvider` ولا من DAOs. الصفوفُ ساكنةٌ (Q12: لا فتحَ للمستندات).
//
// التخطيطُ بحسب عرض المحتوى لا النافذة: < ٩٠٠ كلُّ شيءٍ عموديّ؛ ≥ ٩٠٠ المخطّطُ
// بجانب الدونات (٣:٢) والمستنداتُ بجانب المتابعة (٣:٢).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/permissions/permission_codes.dart';
import '../../core/theme/readable_colors.dart';
import '../../data/providers/auth_providers.dart' show hasPermissionProvider;
import '../../data/providers/finance_dashboard_providers.dart';
import '../../data/providers/providers.dart' show branchScopeProvider;
import '../picpos_shell/picpos_empty_state.dart';
import '../picpos_shell/picpos_screen_scaffold.dart';
import '../widgets/async_value_widget.dart';
import 'finance_charts.dart';
import 'finance_filter_bar.dart';
import 'finance_follow_up_card.dart';
import 'finance_kpi_strip.dart';
import 'finance_tables.dart';

class FinancePerformancePicposScreen extends ConsumerWidget {
  const FinancePerformancePicposScreen({super.key});

  static const double _wideFrom = 900;
  static const double _gap = 14;

  void _refreshAll(WidgetRef ref) {
    ref
      ..invalidate(financeSummaryProvider)
      ..invalidate(financeMonthlyProvider)
      ..invalidate(financeExpensesProvider)
      ..invalidate(financeFollowUpProvider)
      ..invalidate(financeSalesDocsProvider)
      ..invalidate(financeMovementsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = tr('الأداء المالي');
    final subtitle = tr('مؤشرات المبيعات والربحية والنقدية حسب صلاحياتك');
    PicPosScreenScaffold frame({Widget? toolbar, required Widget body}) =>
        PicPosScreenScaffold(
          title: title,
          subtitle: subtitle,
          icon: Icons.insights_outlined,
          toolbar: toolbar,
          body: body,
        );

    final allowed = ref.watch(
      hasPermissionProvider(PermissionCodes.dashboardFinanceView),
    );
    // الفشلُ يُقفِل: خطأٌ في فحص الصلاحيّة لا يفتح الشاشة.
    if (allowed.hasError) return frame(body: const _LockedBody());
    if (!allowed.hasValue) return frame(body: const AppLoadingIndicator());
    if (allowed.requireValue != true) return frame(body: const _LockedBody());

    // نطاقُ الفروع يُحسم قبل أيّ شريطٍ أو بيانات.
    final scopeAsync = ref.watch(branchScopeProvider);
    final scope = scopeAsync.asData?.value;
    if (scope == null || scope.isEmptyScope) {
      return frame(
        body: scopeAsync.hasError
            ? AppErrorWidget(
                message: tr('تعذر تحديد الفروع المسموحة لحسابك'),
                onRetry: () => ref.invalidate(branchScopeProvider),
              )
            : scope == null
                ? const AppLoadingIndicator()
                : PicPosEmptyState(
                    icon: Icons.lock_outline,
                    title: tr('لا فروعَ مُسنَدةٌ لحسابك'),
                    hint: tr(
                        'اطلب من مدير النظام إسنادَ فرعٍ واحدٍ على الأقل لحسابك ليظهر لك التحليل المالي.'),
                  ),
      );
    }

    return frame(
      toolbar: FinanceFilterBar(onRefresh: () => _refreshAll(ref)),
      body: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= _wideFrom;
        const gap = SizedBox(height: _gap);
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _InfoStrip(),
              gap,
              const FinanceKpiStrip(),
              gap,
              ..._pair(wide, const FinanceMonthlyChartCard(),
                  const FinanceExpenseCard()),
              gap,
              ..._pair(wide, const FinanceSalesDocsTable(),
                  const FinanceFollowUpCard()),
              gap,
              const FinanceMovementsTable(),
              const SizedBox(height: 8),
            ],
          ),
        );
      }),
    );
  }

  /// بطاقتان: جنباً إلى جنب بنسبة ٣:٢ في العريض، وإلا عموديّتان.
  List<Widget> _pair(bool wide, Widget a, Widget b) {
    if (!wide) {
      return [a, const SizedBox(height: _gap), b];
    }
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: a),
          const SizedBox(width: _gap),
          Expanded(flex: 2, child: b),
        ],
      ),
    ];
  }
}

class _InfoStrip extends StatelessWidget {
  const _InfoStrip();

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(PhosphorIconsBold.info, size: IconScale.compact, color: readableLabel(context)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr('أرقام الفترة من القيود المرحّلة، وأرصدة النقدية والذمم لحظية.'),
              style: TextStyle(fontSize: FontScale.compat115, color: readableLabel(context)),
            ),
          ),
        ],
      );
}

class _LockedBody extends StatelessWidget {
  const _LockedBody();

  @override
  Widget build(BuildContext context) => PicPosEmptyState(
        icon: Icons.lock_outline,
        title: tr('غير متاح'),
        hint: tr('لا تملك صلاحية عرض هذه القيمة'),
      );
}
