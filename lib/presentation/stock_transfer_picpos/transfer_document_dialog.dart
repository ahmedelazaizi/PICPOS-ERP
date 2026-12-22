import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/widgets/app_toast.dart';

import '../../core/design_system/type_scale.dart';
import '../../data/providers/desk_transfer_provider.dart';
import '../../services/inventory/desk_transfer_gateway.dart';
import '../screens/inventory/providers/stock_transfer_controller.dart';
import 'transfer_actions.dart';
import 'transfer_goods_table.dart';
import 'transfer_state_banner.dart';
import 'transfer_status_bar.dart';

/// Runs [action] on [doc] (asking for what it needs: receipt quantities, the
/// shortage resolution). Returns true when the document changed.
Future<bool> runTransferAction(
  BuildContext context,
  WidgetRef ref,
  Map<String, Object?> doc,
  String action,
) async {
  final gid = '${doc['globalId']}';
  final body = <String, Object?>{'expectedVersion': doc['version']};
  if (action == 'receive') {
    final r = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _ReceiveDialog(doc: doc),
    );
    if (r == null) return false;
    body.addAll(r);
  } else if (action == 'resolve') {
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(tr('تسوية النقص')),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'return_to_source'),
            child: Text(tr('إعادة الكمية الناقصة إلى المصدر')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'write_off_loss'),
            child: Text(tr('تحميلها كخسارة مخزون')),
          ),
        ],
      ),
    );
    if (res == null) return false;
    body['resolution'] = res;
  } else if (action == 'cancel' || action == 'reject') {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(action == 'cancel' ? tr('إلغاء طلب التحويل؟') : tr('رفض طلب التحويل؟')),
        content: Text(tr('لن تتحرّك أي كميات من المصدر.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('رجوع'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('تأكيد'))),
        ],
      ),
    );
    if (ok != true) return false;
  }
  final err = await ref.read(stockTransferControllerProvider.notifier).actOn(gid, action, body);
  if (!context.mounted) return err == null;
  if (err != null) {
    AppToast.show(context, err, type: ToastType.error);
    return false;
  }
  ref.invalidate(pendingTransferApprovalsProvider);
  AppToast.show(context, tr('تم تنفيذ الإجراء'), type: ToastType.success);
  return true;
}

class _ReceiveDialog extends ConsumerStatefulWidget {
  const _ReceiveDialog({required this.doc});
  final Map<String, Object?> doc;
  @override
  ConsumerState<_ReceiveDialog> createState() => _ReceiveDialogState();
}

class _ReceiveDialogState extends ConsumerState<_ReceiveDialog> {
  late final List<Map<String, Object?>> _lines;
  late final Map<String, double> _ok;
  final Map<String, double> _damaged = {};
  int? _toLocation;

  @override
  void initState() {
    super.initState();
    _lines = [for (final l in (widget.doc['lines'] as List)) (l as Map).cast<String, Object?>()];
    _ok = {for (final l in _lines) '${l['lineGlobalId']}': double.tryParse('${l['quantity']}') ?? 0};
    _toLocation = (widget.doc['toLocationId'] as num?)?.toInt();
  }

  @override
  Widget build(BuildContext context) {
    final toWh = (widget.doc['toWarehouseId'] as num?)?.toInt();
    final locs = toWh == null ? null : ref.watch(transferLocationsProvider(toWh)).asData?.value;
    return AlertDialog(
      title: Text(tr('استلام التحويل')),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DropdownButtonFormField<int?>(
              isExpanded: true,
              initialValue: _toLocation,
              decoration: InputDecoration(labelText: tr('موقع الاستلام'), border: const OutlineInputBorder()),
              items: [
                DropdownMenuItem<int?>(value: null, child: Text(tr('بدون موقع'))),
                for (final o in locs ?? const <TransferLocationOption>[]) DropdownMenuItem<int?>(value: o.id, child: Text(o.label)),
              ],
              onChanged: (v) => setState(() => _toLocation = v),
            ),
            const SizedBox(height: 12),
            for (final l in _lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(child: Text('${l['productName']} (${l['quantity']})', overflow: TextOverflow.ellipsis)),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 90,
                    child: TextFormField(
                      initialValue: '${l['quantity']}',
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: tr('المستلم'), isDense: true),
                      onChanged: (v) => _ok['${l['lineGlobalId']}'] = double.tryParse(v) ?? 0,
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 90,
                    child: TextFormField(
                      initialValue: '0',
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: tr('تالف'), isDense: true),
                      onChanged: (v) => _damaged['${l['lineGlobalId']}'] = double.tryParse(v) ?? 0,
                    ),
                  ),
                ]),
              ),
            Text(tr('ما لم يُستلم يبقى قيد الطريق حتى تُسوّى الكمية الناقصة.'),
                style: const TextStyle(fontSize: FontScale.caption, color: Colors.grey)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('رجوع'))),
        FilledButton(
          onPressed: () => Navigator.pop(context, <String, Object?>{
            if (_toLocation != null) 'toLocationId': _toLocation,
            'lines': [
              for (final l in _lines)
                {
                  'lineGlobalId': l['lineGlobalId'],
                  'received': '${_ok['${l['lineGlobalId']}']}',
                  'damaged': '${_damaged['${l['lineGlobalId']}'] ?? 0}',
                },
            ],
          }),
          child: Text(tr('تأكيد الاستلام')),
        ),
      ],
    );
  }
}

/// Details of one transfer document: status bar, endpoints, goods and the
/// actions the user may take. Pops `true` when something changed.
class TransferDocumentDialog extends ConsumerWidget {
  const TransferDocumentDialog({
    super.key,
    required this.doc,
    required this.warehouseNames,
    required this.canTransfer,
    required this.canApprove,
    required this.isAdmin,
    required this.userId,
  });
  final Map<String, Object?> doc;
  final Map<int, String> warehouseNames;
  final bool canTransfer, canApprove, isAdmin;
  final int userId;

  String _place(WidgetRef ref, Object? whRaw, Object? loc) {
    final wh = whRaw as num?;
    final w = warehouseNames[wh?.toInt()] ?? '#$wh';
    if (loc == null) return w;
    final opts = ref.watch(transferLocationsProvider(wh!.toInt())).asData?.value ?? const <TransferLocationOption>[];
    final name = opts.where((o) => o.id == (loc as num).toInt()).map((o) => o.label).firstOrNull ?? '#$loc';
    return '$w / $name';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = transferActionsFor(doc,
        canTransfer: canTransfer, canApprove: canApprove, isAdmin: isAdmin, userId: userId);
    return AlertDialog(
      title: Text('${tr('تحويل بين المستودعات')} — ${transferStateLabel('${doc['state']}')}'),
      content: SizedBox(
        width: 760,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TransferStatusBar(state: '${doc['state']}'),
            const SizedBox(height: 8),
            TransferStateBanner(state: '${doc['state']}'),
            const SizedBox(height: 12),
            Text('${tr('موقع الإرسال')}: ${_place(ref, doc['warehouseId'], doc['fromLocationId'])}'),
            Text('${tr('موقع الاستلام')}: ${_place(ref, doc['toWarehouseId'], doc['toLocationId'])}'),
            if (doc['note'] != null) Text('${tr('ملاحظات التحويل')}: ${doc['note']}'),
            const SizedBox(height: 12),
            TransferGoodsTable(rows: transferRowsOf(doc)),
          ]),
        ),
      ),
      actions: [
        for (final a in actions)
          FilledButton.icon(
            icon: Icon(a.icon, size: IconScale.action),
            label: Text(a.label),
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await runTransferAction(context, ref, doc, a.action)) nav.pop(true);
            },
          ),
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('إغلاق النافذة'))),
      ],
    );
  }
}
