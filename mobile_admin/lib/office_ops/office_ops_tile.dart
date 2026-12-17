import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import '../operations/operations_format.dart';

IconData _icon(String type) => switch (type) {
  OpsRecentTypes.sale => Icons.receipt_long_outlined,
  OpsRecentTypes.saleReturn => Icons.assignment_return_outlined,
  OpsRecentTypes.shiftOpen => Icons.lock_open_outlined,
  OpsRecentTypes.shiftClose => Icons.lock_outline,
  OpsRecentTypes.shiftForceClose => Icons.gpp_maybe_outlined,
  OpsRecentTypes.invoiceVoid => Icons.cancel_outlined,
  OpsRecentTypes.expense => Icons.payments_outlined,
  _ => Icons.help_outline,
};

PicPosTone _tone(String? status) => switch (status) {
  'completed' || 'posted' => PicPosTone.success,
  'cancelled' => PicPosTone.error,
  'open' => PicPosTone.brand,
  _ => PicPosTone.warning,
};

/// One office operation: icon, Arabic title, reference, user, local time,
/// amount (the office's own text), status badge and, for a forced close only,
/// the reason. Nothing beyond what the row carries.
class OfficeOpTile extends StatelessWidget {
  const OfficeOpTile({super.key, required this.row});
  final OpsRecentRow row;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: context.picposMuted,
    );
    final titleKey = 'ofTy_${row.type}';
    final title = row.isKnownType ? t(titleKey) : t('ofTyUnknown');
    final status = row.status;
    final statusKey = 'ofSt_$status';
    final statusText = status == null
        ? null
        : (t(statusKey) != statusKey ? t(statusKey) : status);
    final note = row.type == OpsRecentTypes.shiftForceClose ? row.note : null;
    return Card(
      key: Key('office.row.${row.key}'),
      child: Padding(
        padding: const EdgeInsets.all(PicPosSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(_icon(row.type), color: context.picposMuted),
            const SizedBox(width: PicPosSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.bodyLarge),
                  if (row.ref != null)
                    Text(t('ofRef', {'r': row.ref!}), style: muted),
                  if (row.user != null)
                    Text(t('ofUser', {'u': row.user!}), style: muted),
                  Text(timeText(row.at), style: muted),
                  if (row.amount != null) ...[
                    AmountText(row.amount!),
                    if (row.type == OpsRecentTypes.sale)
                      Text(t('ofAfterTax'), style: muted),
                  ],
                  if (note != null) Text(t('ofNote', {'n': note}), style: muted),
                  if (statusText != null) ...[
                    const SizedBox(height: PicPosSpacing.xs),
                    StatusPill(
                      key: Key('office.status.${row.key}'),
                      label: statusText,
                      tone: _tone(status),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
