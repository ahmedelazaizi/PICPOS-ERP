// «دفعة معلّقة»: تنبيهٌ في لوحة الطاولة وفوق سلّتها، ونافذةٌ يحسمها منها مسؤول.
//
// الخدمةُ `HeldTablePayments` تعمل بالنداء نفسِه على الرئيسي والفرعي والمستقلّ،
// وهي التي تفحص الصلاحيةَ وتكتب السجلّ؛ وهنا العرضُ وحدَه.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../../core/design_system/type_scale.dart';
import '../../../../core/permissions/permission_codes.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../data/providers/providers.dart';
import '../../../../services/tables_net/table_hold_info.dart'
    show tableHoldTime;
import '../../../../services/tables_net/table_wire.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../../../screens/tables/table_action_gate.dart';
import '../../../tables_picpos/widgets/restaurant_style.dart';

/// تنبيهُ الدفعة المعلّقة؛ وزرُّ حسمها لمن له `tables_cancel` وحدَه.
class TableHeldPaymentBar extends ConsumerWidget {
  const TableHeldPaymentBar({super.key, required this.onResolve});

  final VoidCallback onResolve;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final permissions =
        ref.watch(currentUserPermissionsProvider).value ?? const <String>[];
    final allowed =
        tableActionGate(permissions, PermissionCodes.tablesCancel) !=
            TableActionGate.denied;
    return Container(
      key: const Key('table_held_payment'),
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: context.restaurantAmberFill,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              allowed
                  ? tr('دفعة معلّقة على هذا الطلب. لا يُعدَّل ولا يُحصَّل حتى تُحسم.')
                  : tr(
                      'دفعة معلّقة على هذا الطلب. يحسمها من له صلاحية إلغاء الطلبات.'),
              style: TextStyle(
                  fontSize: FontScale.caption,
                  fontWeight: FontWeight.w700,
                  color: context.restaurantAmberInk),
            ),
          ),
          if (allowed) ...[
            const SizedBox(width: 6),
            OutlinedButton(
              key: const Key('table_held_resolve'),
              onPressed: onResolve,
              style: RestaurantButtons.outlined(context, height: 30),
              child: Text(tr('حسم الدفعة')),
            ),
          ],
        ],
      ),
    );
  }
}

enum HeldPaymentOutcome {
  /// حُرّرت: عاد مبلغُها إلى المتبقّي.
  released,

  /// رُبطت بفاتورتها التي كانت قد صدرت.
  linked,

  /// حُسمت من جهازٍ آخر قبل أن يُضغط شيء.
  gone,
}

/// يفتح نافذةَ الحسم بعد فحص الصلاحية، ويقول النتيجة. `null` = لم يُحسم شيء.
///
/// يُنادى من لوحة الطاولات ومن شاشة الطلب: حجزٌ بكامل الحساب يقلب الطاولةَ
/// «مدفوعة»، وعندها لا تُفتح شاشةُ طلبها أصلاً.
Future<HeldPaymentOutcome?> resolveHeldPayment(
  BuildContext context,
  WidgetRef ref, {
  required int orderId,
  required String tableName,
}) async {
  if (!await ensureTableAction(ref, context, PermissionCodes.tablesCancel,
          tr('حسم دفعة معلّقة')) ||
      !context.mounted) {
    return null;
  }
  final outcome = await showDialog<HeldPaymentOutcome>(
    context: context,
    builder: (_) => HeldPaymentDialog(orderId: orderId, tableName: tableName),
  );
  if (outcome == null || !context.mounted) return outcome;
  AppToast.show(
      context,
      switch (outcome) {
        HeldPaymentOutcome.released =>
          tr('حُرّرت الدفعة المعلّقة وعاد مبلغها إلى المتبقي.'),
        HeldPaymentOutcome.linked => tr('رُبطت الدفعة بفاتورتها.'),
        HeldPaymentOutcome.gone =>
          tr('حُسمت هذه الدفعة من قبل. تحقق من المدفوع قبل التحصيل.'),
      },
      type: outcome == HeldPaymentOutcome.gone
          ? ToastType.info
          : ToastType.success);
  return outcome;
}

/// من حجز الدفعةَ وكم ومتى، ثم **فعلٌ واحد**: تحريرٌ بسبب، أو ربطٌ بالفاتورة إن
/// كانت قد صدرت (تحريرُها عندئذٍ يعني تحصيلَ الطاولة مرّتين).
class HeldPaymentDialog extends ConsumerStatefulWidget {
  const HeldPaymentDialog({
    super.key,
    required this.orderId,
    required this.tableName,
  });

  final int orderId;
  final String tableName;

  @override
  ConsumerState<HeldPaymentDialog> createState() => _HeldPaymentDialogState();
}

class _HeldPaymentDialogState extends ConsumerState<HeldPaymentDialog> {
  final _reason = TextEditingController();
  List<TablePaymentState>? _held;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  /// رسالةُ الرئيسي كما هي؛ وما ليس رفضاً منه عطلٌ يُقال نصُّه.
  static String _messageOf(Object e) => e is TableApiException
      ? e.message
      : tr('تعذّر حسم الدفعة: {e}', {'e': e});

  Future<void> _load() async {
    try {
      final held = await ref.read(heldTablePaymentsProvider).on(widget.orderId);
      if (!mounted) return;
      if (held.isEmpty) return Navigator.pop(context, HeldPaymentOutcome.gone);
      setState(() => _held = held);
    } catch (e) {
      if (mounted) setState(() => _error = _messageOf(e));
    }
  }

  Future<void> _run(
      HeldPaymentOutcome outcome, Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.pop(context, outcome);
    } catch (e) {
      if (!mounted) return;
      if (e is TableApiException &&
          (e.code == TableErrorCode.paymentNotReserved ||
              e.code == TableErrorCode.paymentAlreadySettled)) {
        return Navigator.pop(context, HeldPaymentOutcome.gone);
      }
      setState(() {
        _busy = false;
        _error = _messageOf(e);
      });
    }
  }

  ({int id, String name}) get _me {
    final user = ref.read(authProvider).user;
    return (id: user?.id ?? 0, name: user?.displayName ?? tr('مجهول'));
  }

  Future<void> _release() => _run(
      HeldPaymentOutcome.released,
      () => ref.read(heldTablePaymentsProvider).release(
          orderId: widget.orderId,
          reason: _reason.text.trim(),
          userId: _me.id,
          userName: _me.name));

  Future<void> _link(String invoiceGid) => _run(
      HeldPaymentOutcome.linked,
      () => ref.read(heldTablePaymentsProvider).link(
          orderId: widget.orderId,
          invoiceGlobalId: invoiceGid,
          userId: _me.id,
          userName: _me.name));

  @override
  Widget build(BuildContext context) {
    final held = _held;
    final invoiceGid = held?.first.unlinkedInvoiceGid;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(tr('دفعة معلّقة على {p0}', {'p0': widget.tableName})),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (held == null && _error == null)
                const Center(child: CircularProgressIndicator()),
              if (held != null) ..._details(context, held),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!,
                    key: const Key('held_error'),
                    style: TextStyle(color: context.restaurantRedInk)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: Text(tr('إغلاق')),
          ),
          if (held != null && invoiceGid == null)
            ElevatedButton(
              key: const Key('held_release'),
              onPressed:
                  _busy || _reason.text.trim().isEmpty ? null : _release,
              child: Text(tr('تحرير الدفعة')),
            ),
          if (held != null && invoiceGid != null)
            ElevatedButton(
              key: const Key('held_link'),
              onPressed: _busy ? null : () => _link(invoiceGid),
              child: Text(tr('ربط بالفاتورة {p0}',
                  {'p0': held.first.unlinkedInvoiceNumber ?? ''})),
            ),
        ],
      ),
    );
  }

  List<Widget> _details(BuildContext context, List<TablePaymentState> held) {
    final first = held.first;
    final amount = held.fold<double>(0, (sum, p) => sum + p.amount);
    final at = first.heldAt;
    return [
      Text(
        tr('المبلغ {p0} · حجزها {p1} · {p2}', {
          'p0': money(amount),
          'p1': first.heldBy ?? tr('مجهول'),
          'p2': at == null ? '—' : tableHoldTime(at),
        }),
        key: const Key('held_details'),
        style: TextStyle(
            fontSize: FontScale.body,
            fontWeight: FontWeight.w800,
            color: context.picposText),
      ),
      if (held.length > 1)
        Text(tr('{p0} حصص تُحسم معاً', {'p0': held.length}),
            style: TextStyle(color: context.picposMuted)),
      const SizedBox(height: 8),
      if (first.unlinkedInvoiceGid != null)
        Text(tr(
            'صدرت فاتورة هذه الدفعة ولم تُربط بالطاولة. اربطها، ولا تحصّل المبلغ مرة ثانية.'))
      else ...[
        Text(tr(
            'تأكد أولاً أن الجهاز الذي حجزها لا يحصّلها الآن. تحريرها يعيد مبلغها إلى المتبقي.')),
        const SizedBox(height: 8),
        TextField(
          key: const Key('held_reason'),
          controller: _reason,
          enabled: !_busy,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: tr('سبب التحرير (إلزامي)')),
        ),
      ],
    ];
  }
}
