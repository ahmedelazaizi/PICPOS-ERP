// لوحةُ «التنبيهات» في الرئيسية العامّة. كلُّ صفٍّ خلف بوّابته: صفٌّ لا يحقّ
// للمستخدم رؤيتُه **يُحذف** (لا يُقفَل) ولا يُنفَّذ استعلامُه:
//  • نقص المخزون — `dashboard_alerts` (المصدرُ القديمُ نفسُه `lowStockProductsProvider`).
//  • موافقاتٌ بانتظارك — إن كانت شاشةُ الموافقات مسموحةً؛ طلباتُ المستخدم نفسِه.
//  • ذممٌ متأخّرة — من `homePartyBalancesProvider` (محروسٌ بالصلاحيّة والفرع).
//  • إشعاراتٌ غير مقروءة — إشعاراتُ المستخدم نفسِه.
//  • شيكاتٌ مستحقة خلال ٧ أيام — من `homeDueChequesProvider` (v200: `branch_id`،
//    محروسٌ بـ`dashboard_finance_view` والفرع؛ الأوراق بلا فرع في «كل الفروع» فقط).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/navigation/screen_id.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/readable_colors.dart';
import '../../../data/providers/finance_dashboard_providers.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/models/due_cheques_summary.dart';
import '../../../domain/models/finance_dashboard_models.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../widgets/notifications/providers/notification_provider.dart';

/// عددُ طلبات الموافقة المعلّقة على المستخدم الحاليّ.
final homePendingApprovalsProvider =
    FutureProvider.autoDispose<int>((ref) async {
  final uid = ref.watch(authProvider.select((a) => a.user?.id));
  if (uid == null) return 0;
  final rows = await ref.watch(databaseProvider).getPendingApprovalsForUser(uid);
  return rows.length;
});

class _AlertRow extends StatelessWidget {
  const _AlertRow({
    required this.rowKey,
    required this.icon,
    required this.color,
    required this.text,
    this.onView,
  });

  final String rowKey;
  final IconData icon;
  final Color color;
  final String text;
  final VoidCallback? onView;

  @override
  Widget build(BuildContext context) {
    final bg = Color.alphaBlend(color.withValues(alpha: 0.08), context.picposCard);
    return Container(
      key: Key('home_alert_$rowKey'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(children: [
        Icon(icon, size: IconScale.action, color: readableOn(context, color, on: bg)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text,
              style: TextStyle(
                  fontSize: FontScale.bodySmall,
                  fontWeight: FontWeight.w500,
                  color: context.picposText)),
        ),
        if (onView != null)
          TextButton(
              onPressed: onView,
              style: TextButton.styleFrom(
                  foregroundColor:
                      readableOn(context, context.picposBrandInk, on: bg)),
              child: Text(tr('عرض'), style: const TextStyle(fontSize: FontScale.caption))),
      ]),
    );
  }
}

class HomeAlertsPanel extends ConsumerWidget {
  const HomeAlertsPanel({super.key, this.onNavigate});

  final void Function(int)? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allowed =
        ref.watch(userAllowedScreensProvider).asData?.value ?? const <int>[];
    VoidCallback? go(ScreenId s) => allowed.contains(s.navigationIndex)
        ? () => onNavigate?.call(s.navigationIndex)
        : null;

    final rows = <Widget>[];

    final alertsOk = ref
            .watch(hasPermissionProvider(PermissionCodes.dashboardAlerts))
            .asData
            ?.value ??
        false;
    if (alertsOk) {
      final n = ref.watch(lowStockProductsProvider).asData?.value.length ?? 0;
      if (n > 0) {
        rows.add(_AlertRow(
          rowKey: 'low_stock',
          icon: PhosphorIconsBold.warning,
          color: AppColors.warning,
          text: tr('تنبيه: {p0} صنف وصل للحد الأدنى من المخزون', {'p0': n}),
          onView: go(ScreenId.inventory),
        ));
      }
    }

    if (allowed.contains(ScreenId.approvals.navigationIndex)) {
      final n = ref.watch(homePendingApprovalsProvider).asData?.value ?? 0;
      if (n > 0) {
        rows.add(_AlertRow(
          rowKey: 'approvals',
          icon: PhosphorIconsBold.checkCircle,
          color: AppColors.info,
          text: tr('{p0} موافقات بانتظارك', {'p0': n}),
          onView: go(ScreenId.approvals),
        ));
      }
    }

    final parties = ref.watch(homePartyBalancesProvider).asData?.value;
    if (parties is FinanceData<PartyBalanceTotals> &&
        parties.value.overdueReceivables > 0) {
      rows.add(_AlertRow(
        rowKey: 'overdue',
        icon: PhosphorIconsBold.clockCountdown,
        color: AppColors.error,
        text: tr('ذمم مدينة متأخرة السداد'),
        onView: go(ScreenId.reports),
      ));
    }

    // شيكات مستحقة خلال 7 أيام: `dashboard_finance_view` + نطاق الفروع (الخدمة).
    final cheques = ref.watch(homeDueChequesProvider).asData?.value;
    if (cheques is FinanceData<DueChequesSummary> && cheques.value.count > 0) {
      rows.add(_AlertRow(
        rowKey: 'due_cheques',
        icon: PhosphorIconsBold.money,
        color: AppColors.warning,
        text: tr('{p0} شيكات مستحقة خلال 7 أيام', {'p0': cheques.value.count}),
        onView: go(ScreenId.reports),
      ));
    }

    final unread = ref.watch(unreadNotificationsCountProvider).asData?.value ?? 0;
    if (unread > 0) {
      rows.add(_AlertRow(
        rowKey: 'notifications',
        icon: PhosphorIconsBold.bell,
        color: AppColors.primary,
        text: tr('{p0} إشعارات غير مقروءة', {'p0': unread}),
      ));
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.picposCard,
        border: Border.all(color: context.picposHairline),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(tr('التنبيهات'),
                style: TextStyle(
                    fontSize: FontScale.bodyLarge,
                    fontWeight: FontWeight.w700,
                    color: context.picposText)),
          ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(tr('لا توجد تنبيهات'),
                    style: TextStyle(
                        fontSize: FontScale.compat125,
                        color: readableOn(context, context.picposMuted,
                            on: context.picposCard))),
              ),
            )
          else
            ...rows,
        ],
      ),
    );
  }
}
