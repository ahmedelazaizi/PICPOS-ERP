import 'package:flutter/material.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import 'transfer_goods_table.dart';

/// One button a transfer document offers in its current state.
class TransferAction {
  const TransferAction(this.action, this.label, this.icon, {this.danger = false});
  final String action; // approve|reject|dispatch|receive|cancel|close|resolve
  final String label;
  final IconData icon;
  final bool danger;
}

/// The actions [doc] (a desk JSON map) offers to the current user.
///
/// * [canTransfer] = `inventory_transfer` (nothing at all without it);
/// * [canApprove] = `stock_adjust_approve` (approve / reject / resolve /
///   cancel someone else's request);
/// * the maker never sees approve / reject on his own request unless he is the
///   system administrator ([isAdmin]) - the service enforces the same rule.
List<TransferAction> transferActionsFor(
  Map<String, Object?> doc, {
  required bool canTransfer,
  required bool canApprove,
  required bool isAdmin,
  required int userId,
}) {
  if (!canTransfer) return const [];
  final state = '${doc['state']}';
  if (doc['legacy'] == true) return const []; // تحويل فوري منفَّذ: للعرض فقط
  final mine = doc['createdBy'] == userId;
  final canDecide = canApprove && (!mine || isAdmin);
  return switch (state) {
    'requested' => [
        if (canDecide) TransferAction('approve_dispatch', tr('اعتماد وإرسال فوراً'), Icons.bolt),
        if (canDecide) TransferAction('approve', tr('اعتماد'), Icons.check_circle_outline),
        if (canDecide) TransferAction('reject', tr('رفض'), Icons.block, danger: true),
        if (mine || canApprove) TransferAction('cancel', tr('إلغاء'), Icons.cancel_outlined, danger: true),
      ],
    'approved' => [
        TransferAction('dispatch', tr('إرسال (قيد الطريق)'), Icons.local_shipping_outlined),
        if (mine || canApprove) TransferAction('cancel', tr('إلغاء'), Icons.cancel_outlined, danger: true),
      ],
    'in_transit' => [TransferAction('receive', tr('استلام'), Icons.inventory_2_outlined)],
    'received' => [TransferAction('close', tr('إغلاق'), Icons.lock_outline)],
    'received_short' => [if (canApprove) TransferAction('resolve', tr('تسوية النقص'), Icons.balance)],
    _ => const [],
  };
}

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

/// Goods rows of a document (the in-transit / received columns of the image).
List<TransferGoodsRow> transferRowsOf(Map<String, Object?> doc) {
  final state = '${doc['state']}';
  return [
    for (final raw in (doc['lines'] as List? ?? const []))
      () {
        final l = (raw as Map).cast<String, Object?>();
        final qty = _num(l['quantity']);
        final lots = (l['lots'] as List? ?? const []).where((x) => '$x' != 'null' && '$x'.isNotEmpty).join('، ');
        return TransferGoodsRow(
          productId: (l['productId'] as num).toInt(),
          name: '${l['productName']}',
          quantity: qty,
          lot: lots,
          inTransit: state == 'in_transit' ? qty : (state == 'received_short' ? _num(l['short']) : 0),
          received: _num(l['received']),
        );
      }(),
  ];
}
