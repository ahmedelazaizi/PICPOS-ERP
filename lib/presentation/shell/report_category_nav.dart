// lib/presentation/shell/report_category_nav.dart
//
// أقسامُ التقارير في الشريط الجانبيّ، ومداخلُها في بحثه.
//
// المصدرُ مسجّلُ مركز التقارير (`ReportRegistry`) مُرشَّحاً بصلاحيات المستخدم
// وإصدار الجهاز: ما لا يفتحه لا يُذكر اسمُه. وملفٌّ مستقلٌّ عن `app_shell.dart`
// كي تصل إليه اختباراتُ الودجت.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../data/providers/report_center_providers.dart';
import '../../domain/models/nav_search.dart';
import '../../domain/reporting/reporting.dart';
import '../providers/pending_picpos_report.dart';

/// تقاريرُ المستخدم الحاليّ على هذا الجهاز. فارغةٌ حتى تُقرأ صلاحياتُه.
List<ReportDefinition> watchReportMenu(WidgetRef ref) {
  final access = ref.watch(reportMenuAccessProvider).value;
  final environment = ref.watch(reportEnvironmentProvider).value;
  return access == null || environment == null
      ? const []
      : ReportRegistry.standard.available(access, environment);
}

(IconData, Color) _styleOf(ReportSection section) => switch (section) {
      ReportSection.sales => (PhosphorIconsBold.chartLineUp, AppColors.success),
      ReportSection.purchases => (
          PhosphorIconsBold.shoppingCart,
          AppColors.warningDark
        ),
      ReportSection.inventory => (PhosphorIconsBold.warehouse, AppColors.info),
      ReportSection.accounting => (
          PhosphorIconsBold.scales,
          AppColors.primaryLight
        ),
      ReportSection.profit => (PhosphorIconsBold.money, AppColors.successDark),
      ReportSection.parties => (PhosphorIconsBold.users, AppColors.booking),
      ReportSection.operations => (PhosphorIconsBold.factory, AppColors.warning),
      ReportSection.control => (
          PhosphorIconsBold.listChecks,
          AppColors.errorDark
        ),
    };

/// رؤوسُ أقسام التقارير تحت مجموعة «التقارير»، وتحت كلِّ رأسٍ تقاريرُه.
///
/// ⚠️ **الشريطُ يطلب ولا يفتح**: [onOpen] تُسجّل طلباً يستهلكه المركزُ، وهو
/// الذي يفحص الصلاحيةَ عند الفتح وعند كلِّ تنفيذ.
class ReportCategoryNav extends ConsumerStatefulWidget {
  /// قسمُ التقرير ومعرّفُه. يُسجَّل الطلبُ ويُنتقَل إلى شاشة التقارير.
  final void Function(String categoryId, String? reportId) onOpen;

  const ReportCategoryNav({super.key, required this.onOpen});

  @override
  ConsumerState<ReportCategoryNav> createState() => _ReportCategoryNavState();
}

class _ReportCategoryNavState extends ConsumerState<ReportCategoryNav> {
  ReportSection? _openSection;

  /// مفتاحُ رأسِ كلِّ قسمٍ — للتمرير إليه عند فتحه.
  final _headKeys = <ReportSection, GlobalKey>{};

  /// يُمرِّر رأسَ القسم المفتوح إلى أعلى النافذة فتظهر تقاريرُه تحته.
  ///
  /// ⚠️ **وهذا ليس تزييناً.** الشريطُ قائمةٌ مُمرَّرةٌ أطولُ من النافذة،
  /// ورأسٌ عند حدّها الأسفل تُفتَح تقاريرُه **أسفلَ الحدّ** — فلا يتغيّر
  /// شيءٌ في المرئيّ، والنقرةُ تبدو ميّتة.
  void _revealHead(ReportSection section) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _headKeys[section]?.currentContext;
      if (ctx == null || !mounted) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.0, // الرأسُ إلى أعلى النافذة
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final reports = watchReportMenu(ref);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final section in ReportSection.values)
          if ([
            for (final r in reports)
              if (r.section == section) r,
          ]
              case final own when own.isNotEmpty)
            ..._buildSection(section, own),
      ],
    );
  }

  List<Widget> _buildSection(
    ReportSection section,
    List<ReportDefinition> reports,
  ) {
    final isOpen = _openSection == section;
    final headKey = _headKeys.putIfAbsent(section, GlobalKey.new);
    final (icon, color) = _styleOf(section);
    return [
      InkWell(
        key: headKey,
        onTap: () {
          setState(() => _openSection = isOpen ? null : section);
          if (!isOpen) _revealHead(section);
        },
        child: Container(
          height: 32,
          margin: const EdgeInsetsDirectional.only(start: 18, end: 6, bottom: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: isOpen
                ? Colors.white.withValues(alpha: 0.07)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            children: [
              Icon(icon, size: 13, color: color.withValues(alpha: 0.9)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  section.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: isOpen ? 0.95 : 0.72),
                    fontSize: FontScale.compat115,
                    fontWeight: isOpen ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              AnimatedRotation(
                turns: isOpen ? 0.25 : 0,
                duration: const Duration(milliseconds: 180),
                child: Icon(
                  PhosphorIconsBold.caretLeft,
                  size: 10,
                  color: Colors.white.withValues(alpha: 0.3),
                ),
              ),
            ],
          ),
        ),
      ),
      if (isOpen)
        for (final r in reports)
          InkWell(
            onTap: () => widget.onOpen(section.name, r.id),
            child: Container(
              height: 28,
              margin: const EdgeInsetsDirectional.only(start: 30, end: 6, bottom: 1),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.7),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      r.title(),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.62),
                        fontSize: FontScale.micro,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
    ];
  }
}

final RegExp _digit = RegExp('[0-9\u0660-\u0669\u06F0-\u06F9]');

/// يحوّل [reports] إلى مداخلَ يفهمها بحثُ الشريط: الأقسامُ والتقارير، وفتحُ
/// مستندٍ برقمه حين يحوي [query] رقماً.
///
/// كلُّها تحمل [reportsScreenIndex]: لا `ScreenId` لتقرير، والوجهةُ شاشةُ
/// التقارير نفسُها مع طلبٍ تستهلكه. ووصفُ التقرير كلمةُ بحثٍ أيضاً. ومدخلُ
/// المستند لا يقول إنه موجود: البحثُ عنه يقع بعد الضغط، بصلاحيات المستخدم.
List<NavSearchEntry> reportSearchEntries({
  required int reportsScreenIndex,
  required List<ReportDefinition> reports,
  String query = '',
}) {
  final number = query.trim();
  return [
    if (reports.isNotEmpty && number.contains(_digit))
      NavSearchEntry(
        index: reportsScreenIndex,
        label: tr('فتح المستند رقم {number}', {'number': number}),
        group: 'reports',
        kind: NavSearchKind.report,
        reportCategoryId: kReportDocumentRequest,
        reportId: number,
      ),
    for (final section in ReportSection.values)
      if (reports.any((r) => r.section == section)) ...[
        NavSearchEntry(
          index: reportsScreenIndex,
          label: section.label,
          group: 'reports',
          kind: NavSearchKind.reportCategory,
          reportCategoryId: section.name,
        ),
        for (final r in reports)
          if (r.section == section)
            NavSearchEntry(
              index: reportsScreenIndex,
              label: r.title(),
              group: 'reports',
              kind: NavSearchKind.report,
              reportCategoryId: section.name,
              reportId: r.id,
              parentLabel: section.label,
              keywords: [r.subtitle()],
            ),
      ],
  ];
}
