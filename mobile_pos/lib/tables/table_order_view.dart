import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_permissions/picpos_permissions.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import 'tables_controller.dart';
import 'tables_gate.dart';

/// One table's order: what it holds, what was picked and not sent yet, and the
/// waiter's actions. There is no payment here.
class TableOrderView extends StatelessWidget {
  const TableOrderView({
    super.key,
    required this.controller,
    required this.order,
    required this.table,
    required this.grants,
    required this.formatMoney,
    required this.banner,
    required this.notice,
    required this.onBack,
    required this.onAddItems,
    required this.onSend,
    required this.onBill,
    required this.onNewOrder,
    required this.onFree,
    required this.onUnprinted,
  });

  final TablesController controller;
  final M1TableOrder order;
  final M1Table? table;
  final Object? grants;
  final String Function(Object?) formatMoney;
  final Widget? banner, notice;
  final VoidCallback onBack,
      onAddItems,
      onSend,
      onBill,
      onNewOrder,
      onFree,
      onUnprinted;

  static String quantity(num value) =>
      value == value.roundToDouble() ? '${value.round()}' : '$value';

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final draft = controller.draft(order.gid);
    final canAdd = posHasGrant(grants, Perm.tablesAddItems);
    final canOpen = posHasGrant(grants, Perm.tablesPosAccess);
    final paid = table?.status == 'paid';
    final ready = !controller.offline && !controller.busy;
    final editable = ready && draft.unanswered == null && !paid;
    final unsent = order.quantities.entries.any(
      (e) => e.value - (order.kitchenSent[e.key] ?? 0) > 1e-9,
    );
    final empty = order.items.isEmpty && draft.added.isEmpty;
    final billRequested = order.status == 'bill_requested';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PicPosPageHeader(
          title: t('tablesTableTitle', {'name': table?.name ?? ''}),
          subtitle: t('tablesGuestsCount', {'count': order.guestCount}),
          icon: Icons.table_restaurant_outlined,
          actions: [
            IconButton(
              key: const Key('tables.back'),
              tooltip: t('tablesBack'),
              onPressed: onBack,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        ?banner,
        ?notice,
        if (controller.busy) const LinearProgressIndicator(),
        Expanded(
          child: ListView(
            children: [
              if (draft.unanswered != null)
                PicPosBlock(
                  title: t('tablesSend'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(t('tablesUnconfirmed')),
                      const SizedBox(height: PicPosSpacing.sm),
                      FilledButton(
                        key: const Key('tables.retrySend'),
                        onPressed: ready ? onSend : null,
                        child: Text(t('tablesRetrySend')),
                      ),
                      TextButton(
                        key: const Key('tables.abandon'),
                        onPressed: controller.busy
                            ? null
                            : () => controller.abandonSend(order.gid),
                        child: Text(t('tablesAbandon')),
                      ),
                    ],
                  ),
                ),
              if (draft.unprinted.isNotEmpty)
                ListTile(
                  key: const Key('tables.unprinted'),
                  leading: Icon(
                    Icons.print_disabled_outlined,
                    color: PicPosTone.error.color(context),
                  ),
                  title: Text(
                    t('tablesUnprinted', {'count': draft.unprinted.length}),
                  ),
                  onTap: onUnprinted,
                ),
              if (paid)
                Padding(
                  padding: const EdgeInsets.all(PicPosSpacing.md),
                  child: Text(t('tablesPaidNote')),
                ),
              PicPosBlock(
                title: t('tablesOrderItems'),
                actions: [
                  if (billRequested)
                    StatusPill(
                      label: t('tablesBillRequested'),
                      tone: PicPosTone.warning,
                    ),
                ],
                child: order.items.isEmpty
                    ? Text(t('tablesNoItems'))
                    : Column(children: _itemRows(context)),
              ),
              if (draft.added.isNotEmpty)
                PicPosBlock(
                  title: t('tablesNewItems'),
                  child: Column(
                    children: [
                      for (final line in draft.added.values)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(line.name),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                key: ValueKey('tables.less.${line.productId}'),
                                onPressed: editable
                                    ? () => controller.removeItem(
                                        order.gid,
                                        line.productId,
                                      )
                                    : null,
                                icon: const Icon(Icons.remove_circle_outline),
                              ),
                              Text(
                                '${line.quantity}',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              IconButton(
                                key: ValueKey('tables.more.${line.productId}'),
                                onPressed: editable
                                    ? () => controller.addItem(order.gid, {
                                        'id': line.productId,
                                        'globalId': line.productGid,
                                        'name': line.name,
                                      })
                                    : null,
                                icon: const Icon(Icons.add_circle_outline),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Material(
          color: context.picposCard,
          child: Padding(
            padding: const EdgeInsets.all(PicPosSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(t('total')),
                    AmountText(formatMoney(order.total)),
                  ],
                ),
                const SizedBox(height: PicPosSpacing.sm),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: PicPosSpacing.sm,
                  runSpacing: PicPosSpacing.sm,
                  children: [
                    if (empty && canOpen && draft.unanswered == null)
                      TextButton(
                        key: const Key('tables.free'),
                        onPressed: ready ? onFree : null,
                        child: Text(t('tablesFree')),
                      ),
                    if (paid && canOpen)
                      FilledButton(
                        key: const Key('tables.newOrder'),
                        onPressed: ready ? onNewOrder : null,
                        child: Text(t('tablesNewOrder')),
                      ),
                    if (posHasGrant(grants, Perm.tablesPrintBill) &&
                        order.items.isNotEmpty)
                      OutlinedButton(
                        key: const Key('tables.billRequest'),
                        onPressed:
                            editable && draft.added.isEmpty && !billRequested
                            ? onBill
                            : null,
                        child: Text(t('tablesRequestBill')),
                      ),
                    if (canAdd) ...[
                      OutlinedButton.icon(
                        key: const Key('tables.addItems'),
                        onPressed: editable ? onAddItems : null,
                        icon: const Icon(Icons.add),
                        label: Text(t('tablesAddItems')),
                      ),
                      FilledButton.icon(
                        key: const Key('tables.send'),
                        onPressed:
                            editable && (draft.added.isNotEmpty || unsent)
                            ? onSend
                            : null,
                        icon: const Icon(Icons.soup_kitchen_outlined),
                        label: Text(t('tablesSend')),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// One row per item; what reached the kitchen is counted per product.
  List<Widget> _itemRows(BuildContext context) {
    final t = S.of(context);
    final sent = {...order.kitchenSent};
    return [
      for (final item in order.items)
        () {
          final reached = (sent[item.productId] ?? 0)
              .clamp(0, item.quantity)
              .toDouble();
          sent[item.productId] = (sent[item.productId] ?? 0) - reached;
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${quantity(item.quantity)} × ${item.productName}'),
            subtitle: Text(
              [
                reached > 0
                    ? t('tablesInKitchen', {'count': quantity(reached)})
                    : t('tablesNotInKitchen'),
                ?item.notes,
              ].join(' · '),
            ),
            trailing: AmountText(formatMoney(item.total)),
          );
        }(),
    ];
  }
}
