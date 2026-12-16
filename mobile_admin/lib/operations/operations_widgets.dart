import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import 'operations_controller.dart';
import 'operations_format.dart';

PicPosTone _tone(RemoteStatus s) => switch (s) {
  RemoteStatus.done => PicPosTone.success,
  RemoteStatus.rejected => PicPosTone.error,
  RemoteStatus.expired => PicPosTone.warning,
  RemoteStatus.queued ||
  RemoteStatus.delivered ||
  RemoteStatus.executing => PicPosTone.brand,
};

/// One row of the log: type, reference, time and the status badge; a
/// `queued` command alone carries the cancel button.
class OperationTile extends StatelessWidget {
  const OperationTile({
    super.key,
    required this.entry,
    required this.onTap,
    this.onCancel,
  });
  final CommandHistoryEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: context.picposMuted,
    );
    final ref = operationRef(entry.params);
    final label = operationStatusText(t, entry.status.name, reason: entry.reason);
    return Card(
      key: Key('operation.${entry.id}'),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(PicPosSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                operationTypeText(t, entry.type),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              if (ref != null) Text('${t('opRef')}: $ref', style: muted),
              Text(timeText(entry.createdAt), style: muted),
              const SizedBox(height: PicPosSpacing.xs),
              Wrap(
                spacing: PicPosSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusPill(
                    key: Key('operation.status.${entry.id}'),
                    label: label,
                    tone: _tone(entry.status),
                  ),
                  if (onCancel != null)
                    TextButton(
                      key: Key('operation.cancel.${entry.id}'),
                      onPressed: onCancel,
                      child: Text(t('opCancel')),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A command still on this phone, shown as «لم يُرسل بعد».
class PendingTile extends StatelessWidget {
  const PendingTile({super.key, required this.command});
  final LocalPendingCommand command;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final ref = operationRef(command.params);
    return Card(
      key: Key('operation.local.${command.id}'),
      child: ListTile(
        title: Text(operationTypeText(t, command.type)),
        subtitle: ref == null ? null : Text('${t('opRef')}: $ref'),
        trailing: StatusPill(label: t('opNotSent'), tone: PicPosTone.warning),
      ),
    );
  }
}

/// The details of one operation: type, reference, branch, times and reason.
Future<void> showOperationDetails(
  BuildContext context, {
  required CommandHistoryEntry entry,
  VoidCallback? onCancel,
}) {
  final t = S.of(context);
  String line(String label, String? value) => '$label: ${value ?? t('opNone')}';
  final lines = [
    line(t('opType'), operationTypeText(t, entry.type)),
    line(t('opStatus'), operationStatusText(t, entry.status.name, reason: entry.reason)),
    line(t('opRef'), operationRef(entry.params)),
    line(t('opBranch'), operationBranch(t, entry.params)),
    line(t('opCreated'), stampText(entry.createdAt)),
    line(
      t('opDelivered'),
      entry.deliveredAt == null ? null : stampText(entry.deliveredAt!),
    ),
    line(t('opReason'), operationReasonText(t, entry.reason)),
  ];
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('operation.details'),
      title: Text(t('opDetails')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final l in lines) Text(l)],
      ),
      actions: [
        if (onCancel != null)
          TextButton(
            key: const Key('operation.details.cancel'),
            onPressed: () {
              Navigator.of(ctx).pop();
              onCancel();
            },
            child: Text(t('opCancel')),
          ),
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(t('opClose'))),
      ],
    ),
  );
}
