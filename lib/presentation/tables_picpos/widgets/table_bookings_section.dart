// حجوزُ الطاولة المختارة في لوحة تفاصيلها: الحضورُ والإلغاءُ وعدمُ الحضور. لا يظهر
// شيءٌ حين لا يعرف الرئيسي أوامرَ الحجز.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/spacing.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/providers.dart';
import '../../../data/providers/table_desk_providers.dart';
import '../../../domain/models/table_status.dart';
import '../../../services/table_session_service.dart'
    show TableTransitionException;
import '../../picpos_shell/picpos_surface.dart';
import '../../screens/tables/table_action_gate.dart';
import '../../screens/tables/table_reason_dialog.dart';
import 'restaurant_style.dart';
import 'table_booking_dialog.dart';

/// «حجز الطاولة» بصلاحية فتح الجلسة.
Future<void> bookTable(
    BuildContext context, WidgetRef ref, RestaurantTable table) async {
  if (!await ensureTableAction(ref, context, PermissionCodes.tablesPosAccess,
          tr('حجز الطاولة')) ||
      !context.mounted) {
    return;
  }
  if (await showTableBookingDialog(context, table) && context.mounted) {
    AppToast.show(context, tr('سُجّل حجز {p0}', {'p0': table.name}),
        type: ToastType.success);
  }
}

class TableBookingsSection extends ConsumerStatefulWidget {
  const TableBookingsSection(
      {super.key, required this.table, required this.bookings});

  final RestaurantTable table;
  final List<TableBookingData> bookings;

  @override
  ConsumerState<TableBookingsSection> createState() =>
      _TableBookingsSectionState();
}

class _TableBookingsSectionState extends ConsumerState<TableBookingsSection> {
  /// أمرٌ جارٍ: ضغطةٌ ثانيةٌ لا ترسل أمراً ثانياً.
  bool _busy = false;

  Future<void> _run(
    String action,
    Future<void> Function(int? userId, String userName) command,
    String done,
  ) async {
    if (_busy) return;
    if (!await ensureTableAction(
            ref, context, PermissionCodes.tablesPosAccess, action) ||
        !mounted) {
      return;
    }
    setState(() => _busy = true);
    final user = ref.read(authProvider).user;
    String message = done;
    var type = ToastType.success;
    try {
      await command(user?.id, user?.displayName ?? tr('مجهول'));
    } on TableTransitionException catch (e) {
      (message, type) = (e.message, ToastType.error);
    } catch (e) {
      (message, type) =
          (tr('تعذّر تنفيذ العملية: {e}', {'e': e}), ToastType.error);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    AppToast.show(context, message, type: type);
  }

  void _seat(TableBookingData b) => _run(
        tr('حضور الضيوف'),
        (id, name) => ref.read(tableBookingServiceProvider).seat(
              bookingId: b.id,
              userId: id,
              userName: name,
              taxRate: ref.read(posDefaultTaxRateProvider).value ?? 0.16,
            ),
        tr('بدأت جلسة {p0}', {'p0': b.guestName}),
      );

  void _noShow(TableBookingData b) => _run(
        tr('لم يحضر الضيف'),
        (id, name) => ref
            .read(tableBookingServiceProvider)
            .markNoShow(bookingId: b.id, userId: id, userName: name),
        tr('سُجّل عدم حضور {p0}', {'p0': b.guestName}),
      );

  Future<void> _cancel(TableBookingData b) async {
    final reason = await askTableReason(
      context,
      title: tr('إلغاء الحجز'),
      message: tr('يُلغى حجز {p0} على {p1}.',
          {'p0': b.guestName, 'p1': widget.table.name}),
      confirm: tr('إلغاء الحجز'),
    );
    if (reason == null || !mounted) return;
    await _run(
      tr('إلغاء الحجز'),
      (id, name) => ref.read(tableBookingServiceProvider).cancelBooking(
          bookingId: b.id, reason: reason, userId: id, userName: name),
      tr('أُلغي حجز {p0}', {'p0': b.guestName}),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.bookings.isEmpty) return const SizedBox.shrink();
    final now = ref.watch(tableBookingClockProvider)();
    return Column(
      key: const Key('table_bookings'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('الحجوزات القادمة'),
          style: TextStyle(
            fontSize: FontScale.caption,
            fontWeight: FontWeight.w700,
            color: context.picposMuted,
          ),
        ),
        for (final b in widget.bookings) _row(context, b, now),
      ],
    );
  }

  Widget _row(BuildContext context, TableBookingData b, DateTime now) {
    final free = widget.table.status == TableStatus.available ||
        widget.table.status == TableStatus.reserved;
    final started = !now.isBefore(b.startsAt);
    return Container(
      key: Key('table_booking_${b.id}'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 2, 4),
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
                  tr('{p0} · {p1} ضيوف',
                      {'p0': b.guestName, 'p1': b.guestCount}),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.bodySmall,
                    fontWeight: FontWeight.w800,
                    color: context.picposText,
                  ),
                ),
                Text(
                  [
                    tr('من {p0} إلى {p1}', {
                      'p0': bookingTimeText(b.startsAt, now),
                      'p1': bookingTimeText(b.window.end, now),
                    }),
                    if (b.phone != null) b.phone!,
                    if (b.notes != null) b.notes!,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: FontScale.micro, color: context.picposMuted),
                ),
              ],
            ),
          ),
          if (free) ...[
            const SizedBox(width: Spacing.xs),
            FilledButton(
              key: Key('booking_seat_${b.id}'),
              onPressed: _busy ? null : () => _seat(b),
              style: RestaurantButtons.filled(context, RestaurantColors.blue,
                  height: 32),
              child: Text(tr('حضر الضيوف')),
            ),
          ],
          PopupMenuButton<VoidCallback>(
            key: Key('booking_more_${b.id}'),
            tooltip: tr('خيارات الحجز'),
            icon: Icon(PhosphorIconsBold.dotsThreeVertical,
                size: IconScale.small, color: context.picposText),
            onSelected: (run) => run(),
            itemBuilder: (_) => [
              if (started)
                PopupMenuItem(
                  value: () => _noShow(b),
                  child: Text(tr('لم يحضر الضيف')),
                ),
              PopupMenuItem(
                value: () => _cancel(b),
                child: Text(tr('إلغاء الحجز')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
