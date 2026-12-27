// 12 — حالةُ النظام والأجهزة، من فحصٍ فعليّ وحدَه.
//
// * الخادم على الفرعي: جوابُ آخر فحصٍ للرئيسي (`TableHostWatch`). وعلى الرئيسي:
//   هل خادمُه يعمل الآن.
// * الطابعتان: ما يقوله ويندوز عن الطابعة المضبوطة.
// * المطبخ: لا نبضةَ تصل من شاشته، فلا يُقال «متصل»؛ تُعرَض تذاكرُه المفتوحةُ
//   ووقتُ آخر إرسال.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/brand.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/design_system/spacing.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/utils/time_display.dart';
import '../../../data/providers/table_session_view_providers.dart';
import '../../../services/network_service.dart';
import '../../../services/tables_net/branch_table_gateway.dart';
import '../../../services/websocket_sync_client.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../widgets/table_host_status.dart';
import 'restaurant_frame.dart' show assistantGapOf;
import 'restaurant_style.dart';

enum SystemTone { ok, warn, bad, idle }

typedef SystemStatus = ({String text, SystemTone tone});

SystemStatus printerStatus(String label, PrinterReadiness? readiness) =>
    switch (readiness) {
      null => (text: tr('{p0}: جارٍ الفحص', {'p0': label}), tone: SystemTone.idle),
      PrinterReadiness.notConfigured => (
          text: tr('{p0}: غير مضبوطة', {'p0': label}),
          tone: SystemTone.warn
        ),
      PrinterReadiness.notFound => (
          text: tr('{p0}: غير موجودة في ويندوز', {'p0': label}),
          tone: SystemTone.bad
        ),
      PrinterReadiness.offline => (
          text: tr('{p0}: متوقفة', {'p0': label}),
          tone: SystemTone.bad
        ),
      PrinterReadiness.ready => (
          text: tr('{p0}: جاهزة', {'p0': label}),
          tone: SystemTone.ok
        ),
    };

/// من الجلسات الحيّة: ما ينتظر المطبخَ، وما يُحضَّر، وآخرُ إرسال.
SystemStatus kitchenStatus(Iterable<TableSessionSnapshot>? sessions) {
  if (sessions == null) {
    return (text: tr('المطبخ: جارٍ القراءة'), tone: SystemTone.idle);
  }
  final tickets = [
    for (final s in sessions)
      for (final t in s.tickets)
        if (!t.isCancel) t,
  ];
  if (tickets.isEmpty) {
    return (text: tr('المطبخ: لا تذاكر مفتوحة'), tone: SystemTone.idle);
  }
  int count(String status) => tickets.where((t) => t.status == status).length;
  final last = tickets
      .map((t) => t.createdAt)
      .reduce((a, b) => a.isAfter(b) ? a : b);
  return (
    text: tr('المطبخ: {p0} بانتظار · {p1} قيد التحضير · آخر إرسال {p2}', {
      'p0': count('pending'),
      'p1': count('preparing'),
      'p2': formatClock(last),
    }),
    tone: SystemTone.ok,
  );
}

class RestaurantStatusBar extends ConsumerWidget {
  const RestaurantStatusBar({super.key});

  static const double height = 28;

  SystemStatus _server(WidgetRef ref) {
    if (BranchTableGateway.isBranch) {
      final link = ref.watch(tableHostLinkProvider);
      if (link == null) {
        return (text: tr('الخادم: جارٍ الفحص'), tone: SystemTone.idle);
      }
      return link.problem == null
          ? (text: tr('الخادم: متصل'), tone: SystemTone.ok)
          : (text: tr('الخادم: غير متصل'), tone: SystemTone.bad);
    }
    final network = NetworkService.instance;
    if (!network.isServer) {
      return (text: tr('الخادم: جهاز مستقل'), tone: SystemTone.idle);
    }
    return network.isServerRunning
        ? (
            text: tr('الخادم: يعمل · {p0} أجهزة متصلة',
                {'p0': network.connectedClientCount}),
            tone: SystemTone.ok
          )
        : (text: tr('الخادم: متوقف'), tone: SystemTone.bad);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final branch = BranchTableGateway.isBranch;
    final sessions = ref.watch(liveTableSessionsProvider);
    return Container(
      height: height,
      padding: EdgeInsetsDirectional.only(
          start: Spacing.md, end: Spacing.md + assistantGapOf(ref) + 12),
      color: context.picposIsDark
          ? context.picposCard
          : const Color(0xFFE6EDF5),
      child: Row(
        children: [
          Text(
            Brand.name,
            style: TextStyle(
              fontSize: FontScale.micro,
              fontWeight: FontWeight.w800,
              color: context.picposText,
            ),
          ),
          const SizedBox(width: Spacing.lg),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _Item(_server(ref), key: const Key('status_server')),
                    if (branch)
                      ValueListenableBuilder<bool>(
                        valueListenable:
                            WebSocketSyncClient.instance.connected,
                        builder: (_, live, _) => _Item(
                          live
                              ? (
                                  text: tr('المزامنة: مباشرة'),
                                  tone: SystemTone.ok
                                )
                              : (
                                  text: tr('المزامنة: بالاستعلام كل 5 ثوانٍ'),
                                  tone: SystemTone.warn
                                ),
                          key: const Key('status_sync'),
                        ),
                      ),
                    _Item(
                      sessions.hasError
                          ? (
                              text: tr('المطبخ: تعذّرت قراءة التذاكر'),
                              tone: SystemTone.bad
                            )
                          : kitchenStatus(sessions.value?.values),
                      key: const Key('status_kitchen'),
                    ),
                    if (branch)
                      _Item(
                        (
                          text: tr('تذاكر المطبخ تُطبع من الجهاز الرئيسي'),
                          tone: SystemTone.idle
                        ),
                        key: const Key('status_kitchen_printer'),
                      )
                    else
                      _Item(
                        printerStatus(
                            tr('طابعة المطبخ'),
                            ref
                                .watch(printerReadinessProvider('kitchen'))
                                .value),
                        key: const Key('status_kitchen_printer'),
                      ),
                    _Item(
                      printerStatus(
                          tr('طابعة الحساب'),
                          ref
                              .watch(printerReadinessProvider('pos_receipt'))
                              .value),
                      key: const Key('status_receipt_printer'),
                    ),
                    _Item((
                      text: tr('{p0} · {p1} منازل عشرية', {
                        'p0': AppConstants.currencySymbolEn,
                        'p1': AppConstants.decimalPlaces,
                      }),
                      tone: SystemTone.idle
                    )),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item(this.status, {super.key});
  final SystemStatus status;

  @override
  Widget build(BuildContext context) {
    final dot = switch (status.tone) {
      SystemTone.ok => context.restaurantGreenInk,
      SystemTone.warn => context.restaurantAmberInk,
      SystemTone.bad => context.restaurantRedInk,
      SystemTone.idle => null,
    };
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: Spacing.lg),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            status.text,
            style: TextStyle(
              fontSize: FontScale.micro,
              fontWeight: status.tone == SystemTone.bad
                  ? FontWeight.w800
                  : FontWeight.w500,
              color: status.tone == SystemTone.bad
                  ? context.restaurantRedInk
                  : context.picposSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
