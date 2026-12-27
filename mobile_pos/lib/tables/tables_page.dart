/// The waiter's tables tab: sections and tables of the main, and the order of
/// one table. Online only, refreshed while shown, never collecting.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_permissions/picpos_permissions.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import '../session/pos_session.dart';
import 'table_item_picker.dart';
import 'table_messages.dart';
import 'table_order_view.dart';
import 'table_ticket_dialog.dart';
import 'tables_controller.dart';
import 'tables_gate.dart';

class TablesPage extends StatefulWidget {
  const TablesPage({
    super.key,
    required this.session,
    required this.grants,
    required this.isVisible,
  });
  final PosSession session;
  final Object? grants;
  final bool isVisible;

  @override
  State<TablesPage> createState() => _TablesPageState();
}

class _TablesPageState extends State<TablesPage> with WidgetsBindingObserver {
  late final TablesController _controller = TablesController(widget.session);
  bool _resumed = true;

  /// The order on screen; null shows the floor.
  String? _orderGid;

  /// An order this screen opened is discarded again if left empty.
  String? _openedHere;

  /// The answer to the last action, kept until the next one. In the page, not
  /// a snack bar: that would cover the order's buttons.
  String? _notice;

  List<Map<String, Object?>> _catalog = const [];
  int _decimals = 2;
  bool _loadingCatalog = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_onFloor);
    _activate();
  }

  @override
  void didUpdateWidget(covariant TablesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isVisible != widget.isVisible) _activate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _activate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  void _activate() {
    final active = widget.isVisible && _resumed;
    _controller.setActive(active);
    if (active && _catalog.isEmpty) unawaited(_loadCatalog());
  }

  void _onFloor() {
    if (!mounted) return;
    final gid = _orderGid;
    // Closed, merged or cancelled by another device.
    if (gid != null &&
        _controller.updatedAt != null &&
        !_controller.orders.containsKey(gid)) {
      final unsent = _controller.draft(gid).added.isNotEmpty;
      _controller.draft(gid).added.clear();
      _orderGid = null;
      _notice = S.of(context)(
        unsent ? 'tablesClosedUnsent' : 'tablesClosedElsewhere',
      );
    }
    setState(() {});
  }

  void _say(String? message) {
    if (mounted) setState(() => _notice = message);
  }

  /// The same catalog the sale sells from, held in memory only.
  Future<void> _loadCatalog() async {
    final api = widget.session.posApi;
    if (api == null || _loadingCatalog) return;
    _loadingCatalog = true;
    try {
      final bootstrap = await api.bootstrapAll();
      _catalog = bootstrap.catalog.items;
      _decimals = (bootstrap.policy['decimals'] as num?)?.toInt() ?? 2;
    } on Object catch (e) {
      unawaited(widget.session.handleCallFailure(e));
    } finally {
      _loadingCatalog = false;
      if (mounted) setState(() {});
    }
  }

  String _money(Object? value) =>
      ((value as num?) ?? 0).toStringAsFixed(_decimals.clamp(0, 6));

  /// Runs a write and shows why it failed.
  Future<bool> _act(Future<void> Function() write) async {
    _say(null);
    try {
      await write();
      return true;
    } on Object catch (e) {
      if (!mounted) return false;
      _say(tableErrorText(context, e));
      unawaited(_controller.refresh());
      return false;
    }
  }

  Future<void> _tapTable(M1Table table) async {
    final order = _controller.orderOnTable(table.gid);
    _say(null);
    if (order != null) {
      setState(() => _orderGid = order.gid);
      return;
    }
    if (const {'available', 'reserved', 'paid'}.contains(table.status)) {
      await _open(table, onPaidTable: table.status == 'paid');
    }
  }

  Future<void> _open(M1Table table, {required bool onPaidTable}) async {
    if (_controller.offline ||
        !posHasGrant(widget.grants, Perm.tablesPosAccess)) {
      return;
    }
    final guests = await showDialog<int>(
      context: context,
      builder: (_) =>
          _OpenTableDialog(name: table.name, onPaidTable: onPaidTable),
    );
    if (guests == null || !mounted) return;
    await _act(() async {
      final gid = await _controller.open(
        table.gid,
        guestCount: guests,
        onPaidTable: onPaidTable,
      );
      if (!mounted || gid == null) return;
      setState(() => _orderGid = _openedHere = gid);
      // Only now: an order replaced on a paid table leaves with this read.
      unawaited(_controller.refresh());
    });
  }

  Future<void> _leave() async {
    final gid = _orderGid;
    if (gid == null) return;
    final draft = _controller.draft(gid);
    if (draft.added.isNotEmpty && draft.unanswered == null) {
      if (!await _confirmLeave() || !mounted) return;
      _controller.dropPending(gid);
    }
    final abandonedEmpty =
        gid == _openedHere &&
        draft.unanswered == null &&
        !_controller.offline &&
        (_controller.orders[gid]?.items.isEmpty ?? false);
    setState(() => _orderGid = null);
    if (abandonedEmpty) await _act(() => _controller.discard(gid));
  }

  Future<bool> _confirmLeave() async {
    final t = S.of(context);
    return await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(t('tablesLeaveTitle')),
            content: Text(t('tablesLeaveBody')),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialog).pop(false),
                child: Text(t('cancel')),
              ),
              FilledButton(
                key: const Key('tables.leave.confirm'),
                onPressed: () => Navigator.of(dialog).pop(true),
                child: Text(t('tablesLeave')),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _addItems(String orderGid) async {
    if (_catalog.isEmpty) await _loadCatalog();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => TableItemPicker(
        controller: _controller,
        orderGid: orderGid,
        catalog: () => _catalog,
        formatMoney: _money,
        onRefresh: _loadCatalog,
      ),
    );
  }

  Future<void> _send(M1TableOrder order) async {
    M1TableCartResult? result;
    if (!await _act(() async => result = await _controller.sendCart(order)) ||
        !mounted) {
      return;
    }
    final t = S.of(context);
    if (result!.allPrinted) {
      _say(t(result!.tickets.isEmpty ? 'tablesSaved' : 'tablesSent'));
    } else {
      await _showUnprinted(order.gid);
    }
  }

  /// A lost reply of a send is explained by the order's own retry card.
  Future<void> _sendOrRetry(M1TableOrder order) async {
    await _send(order);
    if (_controller.draft(order.gid).unanswered != null) _say(null);
  }

  Future<void> _showUnprinted(String orderGid) async {
    final printed = await TableTicketDialog.show(
      context,
      controller: _controller,
      orderGid: orderGid,
      canReprint: posHasGrant(widget.grants, Perm.kitchenManage),
    );
    if (printed && mounted) _say(S.of(context)('tablesPrinted'));
  }

  Widget? _noticeBar() {
    final notice = _notice;
    if (notice == null) return null;
    return Material(
      key: const Key('tables.notice'),
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: ListTile(
        title: Text(notice),
        trailing: IconButton(
          key: const Key('tables.notice.close'),
          onPressed: () => _say(null),
          icon: const Icon(Icons.close),
        ),
      ),
    );
  }

  Widget? _banner() {
    final code = _controller.errorCode;
    if (code == null) return null;
    final t = S.of(context);
    final at = _controller.updatedAt;
    final time = at == null
        ? null
        : '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    return Container(
      key: const Key('tables.banner'),
      color: context.picposWarningSurface,
      padding: const EdgeInsets.all(PicPosSpacing.md),
      child: Text(
        [
          tableCodeText(context, code, offline: t('tablesOffline')),
          if (time != null) t('tablesLastUpdate', {'time': time}),
        ].join('\n'),
        style: TextStyle(color: context.picposOnWarningSurface),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gid = _orderGid;
    final order = gid == null ? null : _controller.orders[gid];
    return PopScope(
      canPop: !widget.isVisible || order == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: order == null ? _floor(context) : _orderView(order),
    );
  }

  Widget _orderView(M1TableOrder order) {
    final table = _controller.tables
        .where((t) => t.gid == order.tableGid)
        .firstOrNull;
    return TableOrderView(
      controller: _controller,
      order: order,
      table: table,
      grants: widget.grants,
      formatMoney: _money,
      banner: _banner(),
      notice: _noticeBar(),
      onBack: _leave,
      onAddItems: () => _addItems(order.gid),
      onSend: () => _sendOrRetry(order),
      onBill: () => _act(() => _controller.requestBill(order.gid)),
      onNewOrder: () {
        if (table != null) unawaited(_open(table, onPaidTable: true));
      },
      onFree: () async {
        setState(() => _orderGid = null);
        await _act(() => _controller.discard(order.gid));
      },
      onUnprinted: () => _showUnprinted(order.gid),
    );
  }

  Widget _floor(BuildContext context) {
    final t = S.of(context);
    final tables = [
      for (final table in _controller.tables)
        if (table.isActive) table,
    ];
    final sectionGids = {for (final s in _controller.sections) s.gid};
    final orphans = [
      for (final table in tables)
        if (!sectionGids.contains(table.sectionGid)) table,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PicPosPageHeader(
          title: t('navTables'),
          subtitle: t('tablesSub'),
          icon: Icons.table_restaurant_outlined,
          actions: [
            IconButton(
              tooltip: t('retry'),
              onPressed: _controller.refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        ?_banner(),
        ?_noticeBar(),
        // Only while shown: an endless animation in a hidden tab costs battery.
        if (widget.isVisible && _controller.updatedAt == null && !_controller.offline)
          const LinearProgressIndicator(),
        Expanded(
          child: _controller.updatedAt != null && tables.isEmpty
              ? EmptyState(
                  icon: Icons.table_restaurant_outlined,
                  title: t('tablesEmpty'),
                )
              : ListView(
                  children: [
                    for (final section in _controller.sections)
                      if (tables.any(
                        (table) => table.sectionGid == section.gid,
                      ))
                        _section(section.name, [
                          for (final table in tables)
                            if (table.sectionGid == section.gid) table,
                        ]),
                    if (orphans.isNotEmpty) _section(t('navTables'), orphans),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _section(String title, List<M1Table> tables) => PicPosBlock(
    title: title,
    child: Wrap(
      spacing: PicPosSpacing.sm,
      runSpacing: PicPosSpacing.sm,
      children: [for (final table in tables) _tile(table)],
    ),
  );

  Widget _tile(M1Table table) {
    final t = S.of(context);
    final order = _controller.orderOnTable(table.gid);
    final (label, tone) = switch (table.status) {
      'available' => (t('tablesAvailable'), PicPosTone.success),
      'occupied' => (t('tablesOccupied'), PicPosTone.brand),
      'paid' => (t('tablesPaid'), PicPosTone.warning),
      'reserved' => (t('tablesReserved'), PicPosTone.error),
      _ => (t('tablesOutOfService'), PicPosTone.neutral),
    };
    return SizedBox(
      width: 116,
      child: Material(
        color: tone.color(context).withValues(alpha: 0.06),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PicPosRadii.tile),
          side: BorderSide(color: tone.color(context).withValues(alpha: 0.45)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('tables.table.${table.gid}'),
          onTap: table.status == 'out_of_service'
              ? null
              : () => _tapTable(table),
          child: Padding(
            padding: const EdgeInsets.all(PicPosSpacing.sm),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  table.name,
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: PicPosSpacing.sm),
                // A long state ("Out of service", larger text) shrinks to the
                // tile instead of overflowing it.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: StatusPill(label: label, tone: tone),
                ),
                if (order != null) ...[
                  const SizedBox(height: PicPosSpacing.sm),
                  AmountText(_money(order.total)),
                  if (order.status == 'bill_requested')
                    Text(
                      t('tablesBillRequested'),
                      style: Theme.of(context).textTheme.labelSmall,
                      textAlign: TextAlign.center,
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OpenTableDialog extends StatefulWidget {
  const _OpenTableDialog({required this.name, required this.onPaidTable});
  final String name;
  final bool onPaidTable;

  @override
  State<_OpenTableDialog> createState() => _OpenTableDialogState();
}

class _OpenTableDialogState extends State<_OpenTableDialog> {
  int _guests = 2;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return AlertDialog(
      title: Text(
        t(widget.onPaidTable ? 'tablesNewOrderTitle' : 'tablesOpenTitle', {
          'name': widget.name,
        }),
      ),
      content: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(child: Text(t('tablesGuests'))),
          IconButton(
            key: const Key('tables.guests.less'),
            onPressed: _guests > 1 ? () => setState(() => _guests--) : null,
            icon: const Icon(Icons.remove_circle_outline),
          ),
          Text('$_guests', style: Theme.of(context).textTheme.titleLarge),
          IconButton(
            key: const Key('tables.guests.more'),
            onPressed: () => setState(() => _guests++),
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t('cancel')),
        ),
        FilledButton(
          key: const Key('tables.open.confirm'),
          onPressed: () => Navigator.of(context).pop(_guests),
          child: Text(t('tablesOpen')),
        ),
      ],
    );
  }
}
