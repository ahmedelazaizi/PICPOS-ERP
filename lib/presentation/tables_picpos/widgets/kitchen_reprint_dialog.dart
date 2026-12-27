// إعادةُ طباعة تذكرةٍ موجودة: لا تُنشئ أمرَ تحضيرٍ ولا حركةَ مخزون.
//
// الطباعةُ أمرُ `reprint` القائم (على الفرعي ينفّذه الرئيسي)، ويُسجَّل باسم من
// طلبها. و«الطلب كاملاً» هي طباعةُ الطلب كلِّه كما كانت في نافذة الطلب.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/utils/time_display.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/providers.dart';
import '../../../data/providers/table_session_view_providers.dart';
import '../../../services/table_session_service.dart'
    show TableTransitionException;
import '../../picpos_shell/picpos_surface.dart';
import '../../widgets/permission_guard.dart';
import 'restaurant_style.dart';

Future<void> showKitchenReprintDialog(
  BuildContext context, {
  required String tableName,
  required List<KitchenTicketInfo> tickets,
  required Future<void> Function() printWholeOrder,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => KitchenReprintDialog(
        tableName: tableName,
        tickets: tickets,
        printWholeOrder: printWholeOrder,
      ),
    );

String _ticketStatus(KitchenTicketInfo t) => t.isCancel
    ? tr('تذكرة إلغاء')
    : switch (t.status) {
        'preparing' => tr('قيد التحضير'),
        'ready' => tr('جاهز'),
        'served' => tr('سُلِّم'),
        'cancelled' => tr('ملغاة'),
        _ => tr('بانتظار التحضير'),
      };

class KitchenReprintDialog extends ConsumerStatefulWidget {
  const KitchenReprintDialog({
    super.key,
    required this.tableName,
    required this.tickets,
    required this.printWholeOrder,
  });

  final String tableName;
  final List<KitchenTicketInfo> tickets;
  final Future<void> Function() printWholeOrder;

  @override
  ConsumerState<KitchenReprintDialog> createState() =>
      _KitchenReprintDialogState();
}

class _KitchenReprintDialogState extends ConsumerState<KitchenReprintDialog> {
  String? _printing;
  String? _error;

  Future<void> _reprint(KitchenTicketInfo ticket) async {
    if (_printing != null) return;
    if (!await ensurePermission(ref, context, PermissionCodes.posWorkOrder,
            actionName: tr('إعادة طباعة طلب المطبخ')) ||
        !mounted) {
      return;
    }
    setState(() {
      _printing = ticket.gid;
      _error = null;
    });
    final user = ref.read(authProvider).user;
    String? error;
    try {
      final result = await ref.read(tableKitchenDispatchProvider).reprint(
            ticket.gid!,
            userId: user?.id ?? 0,
            userName: user?.displayName ?? tr('مجهول'),
          );
      if (!result.printed) {
        error = result.printError ?? tr('لم تُطبع تذاكر المطبخ');
      }
    } on TableTransitionException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _printing = null;
      _error = error;
    });
    if (error == null) {
      AppToast.show(context, tr('تمت إعادة الطباعة'),
          type: ToastType.success);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(tr('إعادة طباعة طلب المطبخ — {p0}',
              {'p0': widget.tableName})),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('نسخة من تذكرة أُرسلت من قبل. لا تضيف طلب تحضير ولا حركة مخزون.'),
                  style: TextStyle(
                      fontSize: FontScale.caption, color: context.picposMuted),
                ),
                const SizedBox(height: 8),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(_error!,
                        style: TextStyle(color: context.restaurantRedInk)),
                  ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [for (final t in widget.tickets) _ticket(t)],
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('إغلاق')),
            ),
            OutlinedButton(
              key: const Key('reprint_whole_order'),
              onPressed: _printing == null ? widget.printWholeOrder : null,
              child: Text(tr('إعادة طباعة الطلب كاملاً')),
            ),
          ],
        ),
      );

  Widget _ticket(KitchenTicketInfo ticket) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(
          '${ticket.number} · ${formatClock(ticket.createdAt)} · '
          '${_ticketStatus(ticket)}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            for (final i in ticket.items)
              '${i.name} × ${quantityText(i.quantity)}',
          ].join('، '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: IconButton(
          key: Key('reprint_ticket_${ticket.number}'),
          tooltip: tr('إعادة طباعة'),
          onPressed: ticket.gid == null || _printing != null
              ? null
              : () => _reprint(ticket),
          icon: _printing != null && _printing == ticket.gid
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(PhosphorIconsBold.printer, size: IconScale.action),
        ),
      );
}
