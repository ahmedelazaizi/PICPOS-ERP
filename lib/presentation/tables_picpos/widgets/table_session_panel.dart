// 05 و06 و07 — تفاصيلُ الطاولة المختارة بلا فتح الطلب: السطورُ وحالُها في
// المطبخ، ورقمُ الجلسة، والمبالغ، وكلُّ الأفعال. الطلبُ يتمرّر، والمبلغُ والأزرارُ
// ثابتة.
//
// أيُّ زرٍّ يعمل تقرّره `actionsForStatus` وصلاحيّتُه `permissionForAction`، وكلُّ
// فعلٍ يمرّ بـ`TableActionsRunner`.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/spacing.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../data/providers/providers.dart'
    show RestaurantTable, currentUserPermissionsProvider;
import '../../../data/providers/table_desk_providers.dart';
import '../../../data/providers/table_session_view_providers.dart';
import '../../../domain/models/table_actions.dart';
import '../../../domain/models/table_status.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../pos/widgets/table_pos/table_held_payment.dart';
import '../../screens/tables/table_action_gate.dart';
import '../../screens/tables_screen.dart' show TableActionsRunner;
import 'kitchen_reprint_dialog.dart';
import 'restaurant_frame.dart' show assistantGapOf;
import 'restaurant_style.dart';
import 'table_bookings_section.dart';
import 'table_floor_card.dart';
import 'table_session_pin_card.dart';

class TableSessionPanel extends ConsumerWidget {
  const TableSessionPanel({
    super.key,
    required this.table,
    required this.session,
    required this.actions,
    this.sectionName,
    this.bookings = const [],
    this.compact = false,
  });

  final RestaurantTable? table;
  final TableSessionSnapshot? session;
  final TableActionsRunner actions;
  final String? sectionName;

  /// حجوزُ الطاولة المنتظرة، الأقربُ أوّلاً.
  final List<TableBookingData> bookings;

  /// نافذةٌ قصيرة: الأرقامُ والأزرارُ مضغوطةٌ كي تبقى سطورُ الطلب ظاهرة.
  final bool compact;

  static Key actionKey(TableAction action) => Key('table_action_${action.name}');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final table = this.table;
    if (table == null) {
      return RestaurantCard(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.lg),
            child: Text(
              tr('اختر طاولة لعرض تفاصيلها'),
              textAlign: TextAlign.center,
              style: TextStyle(color: context.picposMuted),
            ),
          ),
        ),
      );
    }
    final session = this.session;
    return RestaurantCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context, ref, table),
          Divider(height: 1, color: context.picposHairline),
          Expanded(
            child: session == null
                ? _idle(context, table)
                : _details(context, ref, table, session),
          ),
          Divider(height: 1, color: context.picposHairline),
          if (session != null && session.paymentPending)
            TableHeldPaymentBar(
              onResolve: () => resolveHeldPayment(context, ref,
                  orderId: session.orderId, tableName: table.name),
            ),
          Padding(
            padding: const EdgeInsets.all(Spacing.md),
            child: session == null
                ? _idleActions(context, ref, table)
                : _sessionActions(context, ref, table, session),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, WidgetRef ref, RestaurantTable table) =>
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    table.name,
                    key: const Key('table_panel_name'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: FontScale.title,
                      fontWeight: FontWeight.w800,
                      color: context.picposText,
                      height: 1.3,
                    ),
                  ),
                  Text(
                    [
                      if (sectionName?.isNotEmpty ?? false) sectionName!,
                      tr('سعة {p0} أشخاص', {'p0': table.capacity}),
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: FontScale.caption,
                        color: context.picposMuted),
                  ),
                ],
              ),
            ),
            TableStatusPill(table.status),
            // الصلاحيةُ (إدارةُ الطاولات) تُفحَص عند التنفيذ: عنصرُ قائمةٍ منبثقةٍ
            // ملفوفٌ بحارسٍ يبقى قابلاً للاختيار.
            PopupMenuButton<VoidCallback>(
              key: const Key('table_panel_more'),
              tooltip: tr('إدارة الطاولة'),
              icon: Icon(PhosphorIconsBold.dotsThreeVertical,
                  size: IconScale.action, color: context.picposText),
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                if (_bookable(ref, table))
                  PopupMenuItem(
                    key: const Key('table_panel_book'),
                    value: () => bookTable(context, ref, table),
                    child: Text(tr('حجز الطاولة')),
                  ),
                PopupMenuItem(
                  value: () => actions.editTable(table),
                  child: Text(tr('تعديل الطاولة')),
                ),
                PopupMenuItem(
                  value: () => actions.deleteTable(table),
                  child: Text(tr('حذف الطاولة')),
                ),
              ],
            ),
          ],
        ),
      );

  // ── طاولةٌ بلا جلسة ───────────────────────────────────────────────────────

  Widget _idle(BuildContext context, RestaurantTable table) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Spacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                switch (table.status) {
                  TableStatus.available => tr('جاهزة لاستقبال الضيوف'),
                  TableStatus.reserved =>
                    tr('الطاولة محجوزة. ابدأ الجلسة عند حضور الضيوف.'),
                  TableStatus.outOfService =>
                    tr('الطاولة خارج الخدمة ولا يُفتح عليها طلب.'),
                  _ => tr('لا طلب مفتوح'),
                },
                textAlign: TextAlign.center,
                style: TextStyle(color: context.picposMuted),
              ),
              const SizedBox(height: Spacing.md),
              TableBookingsSection(table: table, bookings: bookings),
            ],
          ),
        ),
      );

  /// يُحجز ما يخدم، حين يعرف الرئيسي الحجز.
  static bool _bookable(WidgetRef ref, RestaurantTable table) =>
      table.status != TableStatus.outOfService &&
      ref.watch(tableBookingsEnabledProvider);

  Widget _idleActions(
      BuildContext context, WidgetRef ref, RestaurantTable table) {
    final toService = table.status == TableStatus.outOfService;
    final now = ref.watch(tableBookingClockProvider)();
    // أثناء الحجز تبدأ الجلسةُ من «حضر الضيوف» على سطره.
    final held = bookings.any((b) => b.heldAt(now));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_allowed(table, TableAction.open) && !held) ...[
          _action(
            ref, table,
            TableAction.open,
            tr('بدء جلسة'),
            (onPressed, key, child) => FilledButton(
              key: key,
              onPressed: onPressed,
              style: RestaurantButtons.filled(context, RestaurantColors.blue),
              child: child,
            ),
          ),
          const SizedBox(height: 6),
        ],
        if (_bookable(ref, table)) ...[
          OutlinedButton(
            key: const Key('table_action_book'),
            onPressed: () => bookTable(context, ref, table),
            style: RestaurantButtons.outlined(context, height: 34),
            child: FitLabel(tr('حجز الطاولة')),
          ),
          const SizedBox(height: 6),
        ],
        _action(ref, table, TableAction.changeStatus,
            toService ? tr('إعادة إلى الخدمة') : tr('إخراج من الخدمة'),
            _outlined(context)),
        const SizedBox(height: 6),
        _beforeAssistant(ref,
            _action(ref, table, TableAction.log, tr('سجل الطاولة'), _outlined(context))),
      ],
    );
  }

  // ── الجلسة ────────────────────────────────────────────────────────────────

  Widget _details(BuildContext context, WidgetRef ref, RestaurantTable table,
          TableSessionSnapshot session) =>
      ListView(
        key: const Key('table_panel_lines'),
        padding: EdgeInsets.symmetric(
            horizontal: Spacing.md, vertical: compact ? 4 : Spacing.md),
        children: [
          Row(
            children: [
              _figure(context, tr('المدة'), elapsedText(session.openedAt)),
              const SizedBox(width: 6),
              _figure(context, tr('الضيوف'), '${session.guestCount}',
                  warn: session.guestCount > table.capacity),
              const SizedBox(width: 6),
              _figure(context, tr('السعة'), '${table.capacity}'),
            ],
          ),
          SizedBox(height: compact ? 3 : 6),
          _reference(context, ref, table, session),
          if (bookings.isNotEmpty) ...[
            const SizedBox(height: 6),
            TableBookingsSection(table: table, bookings: [bookings.first]),
          ],
          SizedBox(height: compact ? 3 : Spacing.sm),
          _columns(context),
          if (session.lines.isEmpty)
            Padding(
              padding: const EdgeInsets.all(Spacing.lg),
              child: Text(tr('لا توجد أصناف في الطلب'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.picposMuted)),
            ),
          for (final line in session.lines) _line(context, line),
        ],
      );

  Widget _figure(BuildContext context, String label, String value,
      {bool warn = false}) {
    final parts = [
      Text(label,
          style:
              TextStyle(fontSize: FontScale.micro, color: context.picposMuted)),
      Text(
        value,
        style: TextStyle(
          fontSize: compact ? FontScale.bodySmall : FontScale.body,
          fontWeight: FontWeight.w800,
          color: warn ? context.restaurantAmberInk : context.picposText,
        ),
      ),
    ];
    return Expanded(
      child: Container(
        padding: EdgeInsets.symmetric(vertical: compact ? 2 : 4),
        decoration: BoxDecoration(
          color: warn ? context.restaurantAmberFill : context.picposField,
          borderRadius: BorderRadius.circular(8),
        ),
        child: compact
            ? FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                    children: [parts[0], const SizedBox(width: 4), parts[1]]),
              )
            : Column(children: parts),
      ),
    );
  }

  /// رقمُ الجلسة ومرجعُ حسابها المطبوع، ومعهما رمزُ الضيف حيث هو مفعّل: الرقمُ
  /// يُقال لأيّ أحد، والرمزُ وحدَه يفتح الحسابَ من الهاتف. وجلسةٌ فُتحت قبل 203
  /// بلا رقمٍ تعرض المرجع.
  Widget _reference(BuildContext context, WidgetRef ref, RestaurantTable table,
      TableSessionSnapshot session) {
    final pin = ref.watch(tableSessionPinProvider(table.id)).asData?.value;
    final no = session.sessionNo;
    final small =
        TextStyle(fontSize: FontScale.micro, color: context.picposMuted);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: compact ? 1 : 5),
      decoration: BoxDecoration(
        color: context.picposField,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.picposHairline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  no == null ? tr('مرجع الطلب') : tr('رقم الجلسة'),
                  style: TextStyle(
                      fontSize: FontScale.bodySmall,
                      fontWeight: FontWeight.w800,
                      color: context.picposText),
                ),
                if (session.customerName != null)
                  Text(
                    tr('العميل: {p0}', {'p0': session.customerName}),
                    key: const Key('table_panel_customer'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small,
                  ),
                if (!compact)
                  Text(
                    no == null
                        ? tr('كما يُطبع على حساب الضيف')
                        : tr('على حساب الضيف {p0}',
                            {'p0': session.billReference}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small,
                  ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SelectableText(
                no ?? session.billReference,
                key: const Key('table_panel_reference'),
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontSize: FontScale.section,
                  fontWeight: FontWeight.w800,
                  color: context.picposText,
                ),
              ),
              if (pin != null)
                Text(
                  tr('رمز الضيف {p0}', {'p0': pin}),
                  key: const Key('table_panel_pin'),
                  style: TextStyle(
                    fontSize: FontScale.caption,
                    fontWeight: FontWeight.w700,
                    color: context.restaurantBlueInk,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
  Widget _columns(BuildContext context) {
    final style =
        TextStyle(fontSize: FontScale.micro, color: context.picposMuted);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          Expanded(child: Text(tr('الصنف'), style: style)),
          SizedBox(
              width: 84, child: Text(tr('الكمية × السعر'), style: style)),
          SizedBox(
            width: 92,
            child: Text(tr('المجموع'), textAlign: TextAlign.end, style: style),
          ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, TableSessionLine line) => Container(
        padding: const EdgeInsets.symmetric(vertical: 5),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.picposHairline)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: FontScale.bodySmall,
                        fontWeight: FontWeight.w700,
                        color: context.picposText),
                  ),
                  if (line.note != null)
                    Text(
                      line.note!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: FontScale.micro,
                          color: context.picposMuted),
                    ),
                  Text(
                    line.partlySent
                        ? tr('{p0} · أُرسل {p1} من {p2}', {
                            'p0': kitchenStateLabel(line.state),
                            'p1': quantityText(line.sentQuantity),
                            'p2': quantityText(line.quantity),
                          })
                        : kitchenStateLabel(line.state),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: FontScale.micro,
                        color: line.partlySent
                            ? context.restaurantAmberInk
                            : kitchenStateInk(context, line.state)),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 84,
              child: Text(
                '${quantityText(line.quantity)} × ${money(line.unitPrice)}',
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: FontScale.caption,
                  fontWeight: FontWeight.w600,
                  color: context.picposText,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            SizedBox(
              width: 92,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: MoneyText(line.total),
              ),
            ),
          ],
        ),
      );

  Widget _sessionActions(BuildContext context, WidgetRef ref,
      RestaurantTable table, TableSessionSnapshot session) {
    final paid = table.status == TableStatus.paid;
    final outlined = _outlined(context);
    Widget buttons(List<Widget> row) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              for (final (i, b) in row.indexed) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(child: b),
              ],
            ],
          ),
        );
    final secondary = [
      _action(ref, table, TableAction.addItems,
          paid ? tr('+ طلب جديد') : tr('+ إضافة أصناف'), outlined),
      _action(ref, table, TableAction.printBill, tr('طباعة الحساب'), outlined),
      _action(ref, table, TableAction.transfer, tr('نقل الطلب'), outlined),
      _action(ref, table, TableAction.merge, tr('دمج الطاولات'), outlined),
      _action(
          ref, table, TableAction.splitBill, tr('تقسيم الفاتورة'), outlined),
      _action(ref, table, TableAction.log, tr('سجل الطاولة'), outlined),
    ];
    final perRow = compact ? 3 : 2;
    final reprint = OutlinedButton(
      key: const Key('table_action_reprint_kitchen'),
      onPressed: session.tickets.isEmpty
          ? null
          : () => showKitchenReprintDialog(
                context,
                tableName: table.name,
                tickets: session.tickets,
                printWholeOrder: () => actions.printWholeKitchenOrder(table),
              ),
      style: RestaurantButtons.outlined(context, height: 34),
      child: FitLabel(tr('إعادة طباعة طلب المطبخ')),
    );
    final cancel = _action(
      ref, table,
      TableAction.cancelOrder,
      tr('إلغاء الطلب'),
      (onPressed, key, child) => OutlinedButton(
        key: key,
        onPressed: onPressed,
        style: RestaurantButtons.danger(context, height: 34),
        child: child,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (compact)
          Row(children: [
            Expanded(
                child: _sum(context, tr('إجمالي الطلب'), session.total)),
            const SizedBox(width: Spacing.md),
            Expanded(
                child: _sum(context, tr('المدفوع سابقاً'), session.paid)),
          ])
        else ...[
          _sum(context, tr('إجمالي الطلب'), session.total),
          _sum(context, tr('المدفوع سابقاً'), session.paid),
        ],
        const SizedBox(height: 4),
        DueBox(due: session.due, caption: tr('يشمل الطلب الحالي')),
        const SizedBox(height: 6),
        _action(
          ref, table,
          paid ? TableAction.closeTable : TableAction.pay,
          paid ? tr('إنهاء الجلسة') : tr('تحصيل الحساب'),
          (onPressed, key, child) => FilledButton(
            key: key,
            onPressed: onPressed,
            style: RestaurantButtons.filled(context, RestaurantColors.green,
                height: compact ? 34 : 40),
            child: child,
          ),
        ),
        for (var i = 0; i < secondary.length; i += perRow)
          buttons(secondary.sublist(i, i + perRow)),
        const SizedBox(height: 6),
        if (compact)
          _beforeAssistant(
            ref,
            Row(children: [
              Expanded(flex: 3, child: reprint),
              const SizedBox(width: 6),
              Expanded(flex: 2, child: cancel),
            ]),
          )
        else ...[
          reprint,
          const SizedBox(height: 6),
          _beforeAssistant(ref, cancel),
        ],
      ],
    );
  }

  Widget _sum(BuildContext context, String label, double value) => Row(
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: FontScale.caption, color: context.picposText)),
          ),
          MoneyText(value),
        ],
      );

  static Widget _beforeAssistant(WidgetRef ref, Widget child) => Padding(
        padding: EdgeInsetsDirectional.only(end: assistantGapOf(ref)),
        child: child,
      );

  static bool _allowed(RestaurantTable table, TableAction action) =>
      actionsForStatus(table.status).contains(action);

  static _ButtonBuilder _outlined(BuildContext context) =>
      (onPressed, key, child) => OutlinedButton(
            key: key,
            onPressed: onPressed,
            style: RestaurantButtons.outlined(context, height: 34),
            child: child,
          );

  /// زرُّ فعلٍ: يُعطَّل ولا يختفي حين لا يصلح للحالة أو تغيب صلاحيّتُه.
  /// والمشروطةُ يطلب `run` موافقتَها، ويعيد فحصَ الباقي.
  Widget _action(WidgetRef ref, RestaurantTable table, TableAction action,
      String label, _ButtonBuilder build) {
    final code = permissionForActionOn(action, table.status);
    final permissions =
        ref.watch(currentUserPermissionsProvider).value ?? const <String>[];
    final enabled = _allowed(table, action) &&
        (code == null ||
            tableActionGate(permissions, code) != TableActionGate.denied);
    return build(enabled ? () => actions.run(table, action) : null,
        actionKey(action), FitLabel(label));
  }
}

typedef _ButtonBuilder = Widget Function(
    VoidCallback? onPressed, Key key, Widget child);

/// «المتبقي للتحصيل».
class DueBox extends StatelessWidget {
  const DueBox({super.key, required this.due, required this.caption});
  final double due;
  final String caption;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: context.restaurantDueFill,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('المتبقي للتحصيل'),
                    style: const TextStyle(
                      fontSize: FontScale.bodySmall,
                      fontWeight: FontWeight.w700,
                      color: RestaurantColors.onFill,
                    ),
                  ),
                  Text(
                    caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: FontScale.micro,
                        color: RestaurantColors.onNavyMuted),
                  ),
                ],
              ),
            ),
            MoneyText(
              due,
              key: const Key('restaurant_due'),
              size: FontScale.emphasisMedium,
              color: RestaurantColors.onFill,
            ),
          ],
        ),
      );
}
