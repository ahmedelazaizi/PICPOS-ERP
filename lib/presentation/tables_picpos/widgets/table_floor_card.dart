// 04 — بطاقةُ الطاولة: لونُ الحالة شريطٌ علويٌّ وشارةٌ بنصّها، وإطارُ التحديد
// الأزرق مستقلٌّ عنه.
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/spacing.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/table_status_palette.dart';
import '../../../core/theme/table_status_style.dart';
import '../../../data/providers/providers.dart' show RestaurantTable;
import '../../../data/providers/table_session_view_providers.dart';
import '../../../domain/models/table_status.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../screens/tables/widgets/table_status_info.dart';
import 'restaurant_style.dart';

/// جلسةُ الطاولة كما تُعرَض. الخروجُ من طلبٍ فارغٍ يعيد الطاولةَ «متاحة» ويُبقي
/// صفَّ الطلب؛ فالمتاحةُ لا جلسةَ لها مهما بقي.
TableSessionSnapshot? shownSessionOf(
  RestaurantTable table,
  Map<int, TableSessionSnapshot> sessions,
) =>
    const {TableStatus.available, TableStatus.reserved, TableStatus.outOfService}
            .contains(table.status)
        ? null
        : sessions[table.id];

/// شارةُ الحالة: نقطةٌ ونصّ.
class TableStatusPill extends StatelessWidget {
  const TableStatusPill(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final style = TableStatusStyle.of(Theme.of(context).brightness, status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: style.fill,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration:
                BoxDecoration(color: style.border, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            tableStatusInfoOf(context, status).label,
            style: TextStyle(
              fontSize: FontScale.micro,
              fontWeight: FontWeight.w700,
              color: style.foreground,
            ),
          ),
        ],
      ),
    );
  }
}

class TableFloorCard extends StatelessWidget {
  const TableFloorCard({
    super.key,
    required this.table,
    required this.session,
    required this.selected,
    required this.onTap,
    this.sectionName,
  });

  final RestaurantTable table;
  final TableSessionSnapshot? session;
  final bool selected;
  final VoidCallback onTap;
  final String? sectionName;

  static const double height = 136;

  @override
  Widget build(BuildContext context) {
    final tone = TableStatusPalette.of(context, table.status);
    final muted = TextStyle(
      fontSize: FontScale.caption,
      color: context.picposMuted,
      height: 1.4,
    );
    final session = this.session;
    return Semantics(
      button: true,
      selected: selected,
      label: '${table.name} ${tableStatusInfoOf(context, table.status).label}',
      child: Material(
        color: selected ? context.restaurantBlueFill : context.picposCard,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: selected
              ? BorderSide(color: context.restaurantBlueInk, width: 2)
              : BorderSide(color: context.picposHairline),
        ),
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(height: 4, color: tone),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              table.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: FontScale.title,
                                fontWeight: FontWeight.w800,
                                color: context.picposText,
                                height: 1.3,
                              ),
                            ),
                          ),
                          const SizedBox(width: Spacing.xs),
                          TableStatusPill(table.status),
                        ],
                      ),
                      Text(
                        [
                          if (sectionName?.isNotEmpty ?? false) sectionName!,
                          tr('{p0} مقاعد', {'p0': table.capacity}),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted,
                      ),
                      if (session != null)
                        Row(
                          children: [
                            Icon(PhosphorIconsBold.clock,
                                size: IconScale.micro,
                                color: context.picposMuted),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                [
                                  elapsedText(session.openedAt),
                                  tr('{p0} ضيوف', {'p0': session.guestCount}),
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: muted,
                              ),
                            ),
                          ],
                        ),
                      const Spacer(),
                      if (session == null)
                        Text(_idleText(table.status),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: muted)
                      else
                        _amount(context, session, muted),
                      if (session != null && session.partlyPaid)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            tr('مدفوع {p0} · متبقٍ {p1}', {
                              'p0': money(session.paid),
                              'p1': money(session.due),
                            }),
                            style: TextStyle(
                              fontSize: FontScale.micro,
                              fontWeight: FontWeight.w700,
                              color: context.restaurantAmberInk,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _amount(BuildContext context, TableSessionSnapshot session,
          TextStyle muted) =>
      Row(
        children: [
          Expanded(
            child: Text(
              table.status == TableStatus.paid
                  ? tr('المدفوع')
                  : tr('الإجمالي'),
              style: muted,
            ),
          ),
          MoneyText(
            table.status == TableStatus.paid ? session.paid : session.total,
            size: FontScale.section,
          ),
        ],
      );

  static String _idleText(String status) => switch (status) {
        TableStatus.available => tr('جاهزة لاستقبال الضيوف'),
        TableStatus.reserved => tr('محجوزة'),
        TableStatus.outOfService => tr('غير قابلة لاستقبال الطلبات'),
        _ => tr('لا طلب مفتوح'),
      };
}
