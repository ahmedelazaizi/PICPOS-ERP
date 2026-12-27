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
import '../../../core/theme/readable_colors.dart';
import '../../../data/providers/finance_dashboard_providers.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/models/due_cheques_summary.dart';
import '../../../domain/models/finance_dashboard_models.dart';
import '../../picpos_shell/b/picpos_b.dart';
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
    required this.tone,
    required this.text,
    this.count,
    this.onView,
  });

  final String rowKey;
  final IconData icon;
  final PicPosTone tone;
  final String text;

  /// عددُ التنبيه في صدر السطر؛ بلا عددٍ ⇒ الأيقونة.
  final int? count;
  final VoidCallback? onView;

  @override
  Widget build(BuildContext context) {
    final card = context.picposCard;
    final ink = readableOn(context, context.picposInk(tone), on: card);
    return Container(
      key: Key('home_alert_$rowKey'),
      constraints: const BoxConstraints(minHeight: 46),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.picposHairline)),
      ),
      child: Row(children: [
        SizedBox(
          width: 48,
          child: Center(
            child: count == null
                ? Icon(icon, size: IconScale.medium, color: ink)
                : Text('$count',
                    maxLines: 1,
                    style: TextStyle(
                        fontSize: FontScale.section,
                        fontWeight: FontWeight.w800,
                        color: ink)),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: FontScale.bodySmall,
                  fontWeight: FontWeight.w700,
                  color: context.picposText)),
        ),
        if (onView != null) ...[
          const SizedBox(width: 8),
          OutlinedButton(
              onPressed: onView,
              child: Text(tr('عرض'),
                  style: const TextStyle(fontSize: FontScale.caption))),
        ],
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
          tone: PicPosTone.warn,
          count: n,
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
          tone: PicPosTone.brand,
          count: n,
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
        tone: PicPosTone.bad,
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
        tone: PicPosTone.warn,
        count: cheques.value.count,
        text: tr('{p0} شيكات مستحقة خلال 7 أيام', {'p0': cheques.value.count}),
        onView: go(ScreenId.reports),
      ));
    }

    final unread = ref.watch(unreadNotificationsCountProvider).asData?.value ?? 0;
    if (unread > 0) {
      rows.add(_AlertRow(
        rowKey: 'notifications',
        icon: PhosphorIconsBold.bell,
        tone: PicPosTone.brand,
        count: unread,
        text: tr('{p0} إشعارات غير مقروءة', {'p0': unread}),
      ));
    }

    final header = Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(tr('التنبيهات'),
          style: TextStyle(
              fontSize: FontScale.bodyLarge,
              fontWeight: FontWeight.w700,
              color: context.picposText)),
    );
    final empty = Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: Text(tr('لا توجد تنبيهات'),
            style: TextStyle(
                fontSize: FontScale.compat125,
                color: readableOn(context, context.picposMuted,
                    on: context.picposCard))),
      ),
    );
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: rows.isEmpty ? [empty] : rows,
    );

    return PicPosBox(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      // في ارتفاعٍ محدود يثبت العنوانُ وتتمرّر الأسطرُ وحدها.
      child: LayoutBuilder(
        builder: (context, c) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            header,
            if (c.hasBoundedHeight)
              Flexible(child: SingleChildScrollView(child: list))
            else
              list,
          ],
        ),
      ),
    );
  }
}
