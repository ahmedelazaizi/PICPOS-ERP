import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import '../session/wh_session.dart' show errorCode;
import '../sync/wh_ops.dart';
import '../sync/wh_outbox.dart';
import '../widgets/wh_page.dart';
import '../widgets/wh_widgets.dart';
import 'line_picker.dart';
import 'supervisor_proof.dart';
import 'transfer_creators.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

/// W3: staged transfers (request -> approve -> dispatch -> receive).
/// Requests, dispatches and receipts go through the outbox (idempotent);
/// approvals and shortage decisions need the office and are sent at once.
/// The accountant keeps the whole feature OFF until the in-transit accounting
/// is signed off; while it is off the office says so and so do we.
class TransfersPage extends StatefulWidget {
  const TransfersPage({super.key, required this.ops});
  final WhOps ops;
  @override
  State<TransfersPage> createState() => _TransfersPageState();
}

class _TransfersPageState extends State<TransfersPage> {
  List<WhDoc>? _docs;
  TransferList? _list;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final l = await widget.ops.online(loadTransfers);
      if (mounted) {
        setState(() {
          _list = l;
          _docs = l.docs;
        });
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorCode(e));
    }
  }

  Future<void> _queue(WhDoc d, String action, [Map<String, Object?> body = const {}]) async {
    final t = S.of(context);
    final id = await widget.ops.outbox.enqueue('transfer_$action', '${WhDocPaths.transfers}/${d.globalId}/$action', {...body, 'expectedVersion': d.version});
    final r = await widget.ops.outbox.drainFor([id]);
    if (!mounted) return;
    showOutcome(context, r, sent: t('sentNow'), saved: t('savedForLater'));
    await _load();
  }

  Future<void> _direct(WhDoc d, String action, [Map<String, Object?> body = const {}, String? approvalProof]) async {
    try {
      await widget.ops.online((c) => c.transferAction(d.globalId, action, body: {...body, 'expectedVersion': d.version}, commandId: newId('cmd'), approvalProof: approvalProof));
      if (mounted) showDone(context, S.of(context)('sentNow'));
    } on Object catch (e) {
      if (mounted) showFailure(context, e);
    }
    await _load();
  }

  Future<void> _receive(WhDoc d) async {
    final t = S.of(context);
    final got = <String, (String, String)>{};
    for (final l in d.lines) {
      final q = await askQuantity(context, title: t('receivedOf', {'q': ltr(l.quantity)}), initial: l.quantity);
      if (q == null || !mounted) return;
      // WH-012: the damaged part is entered here, otherwise it is booked as a
      // shortage (or as good stock when the user folds it into the received).
      final dmg = await askQuantity(context, title: t('damagedOf', {'q': ltr(l.quantity)}), initial: '0');
      if (dmg == null || !mounted) return;
      final total = (double.tryParse(q) ?? 0) + (double.tryParse(dmg) ?? 0);
      if (total > (double.tryParse(l.quantity) ?? 0) + 1e-9) {
        showDone(context, t('qtyExceeds'));
        return;
      }
      got[l.lineGlobalId] = (q, dmg);
    }
    await _queue(d, 'receive', {
      'lines': [for (final e in got.entries) {'lineGlobalId': e.key, 'received': e.value.$1, 'damaged': e.value.$2}],
    });
  }

  List<Widget> _actions(WhDoc d) {
    final t = S.of(context);
    final canTransfer = widget.ops.can(Perm.inventoryTransfer);
    final canApprove = widget.ops.can(Perm.stockAdjustApprove);
    // The requester never approves their own request (the office refuses it).
    final mine = _list?.createdBy(d.globalId, widget.ops.info?.userId) ?? false;
    Widget b(String key, String label, VoidCallback f) => FilledButton.tonal(
        key: Key('${d.globalId}.$key'), style: FilledButton.styleFrom(minimumSize: const Size(0, 48)), onPressed: f, child: Text(label));
    return [
      if (d.state == 'requested' && canApprove) ...[
        if (!mine) b('approve', t('approve'), () => _direct(d, 'approve')),
        b('reject', t('reject'), () => _direct(d, 'reject')),
      ],
      // WH-010: a keeper without the approval right asks a supervisor to approve HERE.
      if (d.state == 'requested' && !canApprove && canTransfer)
        b('askApproval', t('askApproval'), () async {
          final p = await askSupervisorProof(context, widget.ops, kind: 'transfer', ref: d.globalId, action: 'approve');
          if (p != null && mounted) await _direct(d, 'approve', const {}, p.proof);
        }),
      if (d.state == 'approved' && canTransfer) b('dispatch', t('dispatch'), () => _queue(d, 'dispatch')),
      if (d.state == 'in_transit' && canTransfer) b('receive', t('receive'), () => _receive(d)),
      if (d.state == 'received_short' && canApprove) ...[
        b('return', t('returnToSource'), () => _direct(d, 'resolve', {'resolution': 'return_to_source'})),
        b('writeoff', t('writeOff'), () => _direct(d, 'resolve', {'resolution': 'write_off_loss'})),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return WhPageScaffold(
      title: t('transfersTitle'),
      actions: [PicPosHeaderAction(icon: Icons.refresh, label: t('refresh'), onPressed: _load)],
      floatingActionButton: widget.ops.can(Perm.inventoryTransfer)
          ? FloatingActionButton.extended(
              key: const Key('transfer.new'),
              // The office switched staged transfers off: a request would only
              // be refused, so the button is disabled and the page says why.
              onPressed: _error == 'staged_transfers_disabled'
                  ? null
                  : () async {
                      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => NewTransferPage(ops: widget.ops)));
                      await _load();
                    },
              icon: const Icon(Icons.add),
              label: Text(t('newTransfer'), style: Theme.of(context).textTheme.actionLabel),
            )
          : null,
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(PicPosSpacing.lg), child: Text(S.errorText(context, _error!), key: const Key('transfers.error'))))
          : _docs == null
              ? const Center(child: CircularProgressIndicator())
              : _docs!.isEmpty
                  ? EmptyState(icon: PicPosIcons.transfer, title: t('transfersTitle'), message: t('transfersNone'))
                  : ListView(padding: const EdgeInsets.fromLTRB(PicPosSpacing.lg, PicPosSpacing.lg, PicPosSpacing.lg, 96), children: [
                      for (final d in _docs!)
                        PicPosBlock(
                          title: '${d.globalId.length > 12 ? d.globalId.substring(0, 12) : d.globalId}…',
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            StatusPill(label: t('state_${d.state}'), tone: PicPosTone.brand),
                            const SizedBox(height: PicPosSpacing.sm),
                            Text(t('transferLines', {'n': ltr(d.lines.length)})),
                            const SizedBox(height: PicPosSpacing.sm),
                            Wrap(spacing: PicPosSpacing.sm, runSpacing: PicPosSpacing.sm, children: _actions(d)),
                          ]),
                        ),
                    ]),
    );
  }
}

class NewTransferPage extends StatefulWidget {
  const NewTransferPage({super.key, required this.ops});
  final WhOps ops;
  @override
  State<NewTransferPage> createState() => _NewTransferPageState();
}

class _NewTransferPageState extends State<NewTransferPage> {
  final _lines = <PickedLine>[];
  // One document id per page (WH-011): a double tap re-queues the SAME document
  // instead of minting a second one, and a busy flag blocks the second tap.
  final _docId = newId('transfer');
  bool _busy = false;
  int? _from;
  int? _to;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final whs = widget.ops.info?.warehouses ?? const <WhWarehouse>[];
    Widget warehousePicker(String label, String key, int? selected, ValueChanged<int> select) =>
      SearchablePicker<int>(key: Key(key), label: label, searchHint: t('scanOrType'),
        emptyText: t('lookupNone'), options: [for (final w in whs) w.id], value: selected,
        labelOf: (id) => whs.firstWhere((w) => w.id == id).name,
        searchTextOf: (id) { final w = whs.firstWhere((w) => w.id == id); return '${w.name} ${w.code} $id'; },
        normalize: normalizeSearchText, onChanged: _busy ? null : select);
    final send = _busy || _from == null || _to == null || _from == _to || _lines.isEmpty
        ? null
        : () async {
            if (_busy) return; // a second tap before the next frame
            setState(() => _busy = true);
            final id = await widget.ops.outbox.enqueue('transfer_request', WhDocPaths.transfers, {
              'globalId': _docId,
              'fromWarehouseId': _from,
              'toWarehouseId': _to,
              'lines': [for (final l in _lines) l.toJson()],
            });
            final r = await widget.ops.outbox.drainFor([id]);
            if (!context.mounted) return;
            showOutcome(context, r, sent: t('sentNow'), saved: t('savedForLater'));
            if (r.rejectedCode != null) {
              setState(() => _busy = false);
              return;
            }
            Navigator.pop(context);
          };
    return WhPageScaffold(
      title: t('newTransfer'),
      bottom: WhActionBar(buttonKey: const Key('transfer.send'), label: t('sendRequest'), onPressed: send),
      body: ListView(padding: const EdgeInsets.all(PicPosSpacing.lg), children: [
        warehousePicker(t('fromWarehouse'), 'transfer.from', _from, (id) => setState(() => _from = id)),
        const SizedBox(height: PicPosSpacing.sm),
        warehousePicker(t('toWarehouse'), 'transfer.to', _to, (id) => setState(() => _to = id)),
        const SizedBox(height: PicPosSpacing.md),
        LinePicker(ops: widget.ops, lines: _lines, onChanged: () => setState(() {})),
      ]),
    );
  }
}
/// Stock vouchers (in / out / damage) with a mandatory reason. Posted only
/// after a different user approves them in the approvals inbox.
class VoucherPage extends StatefulWidget {
  const VoucherPage({super.key, required this.ops});
  final WhOps ops;
  @override
  State<VoucherPage> createState() => _VoucherPageState();
}

class _VoucherPageState extends State<VoucherPage> {
  final _lines = <PickedLine>[];
  final _reason = TextEditingController();
  final _docId = newId('voucher'); // one document id per page (WH-011)
  bool _busy = false;
  String _type = 'out';
  int? _wh;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final whs = widget.ops.info?.warehouses ?? const <WhWarehouse>[];
    final ready = _wh != null && _reason.text.trim().isNotEmpty && _lines.isNotEmpty;
    final send = !ready || _busy
        ? null
        : () async {
            if (_busy) return; // a second tap before the next frame
            setState(() => _busy = true);
            final id = await widget.ops.outbox.enqueue('voucher_create', WhDocPaths.vouchers, {
              'globalId': _docId,
              'type': _type,
              'warehouseId': _wh,
              'reason': _reason.text.trim(),
              'lines': [for (final l in _lines) l.toJson()],
            });
            final r = await widget.ops.outbox.drainFor([id]);
            if (!context.mounted) return;
            showOutcome(context, r, sent: t('voucherSent'), saved: t('savedForLater'));
            if (r.rejectedCode != null) {
              setState(() => _busy = false);
              return;
            }
            Navigator.pop(context);
          };
    const types = ['in', 'out', 'damage'];
    return WhPageScaffold(
      title: t('voucherTitle'),
      bottom: WhActionBar(buttonKey: const Key('voucher.send'), label: t('sendForApproval'), onPressed: send),
      body: ListView(padding: const EdgeInsets.all(PicPosSpacing.lg), children: [
        PicPosSegmentedTabs(
          key: const Key('voucher.type'),
          labels: [t('voucherIn'), t('voucherOut'), t('voucherDamage')],
          selectedIndex: types.indexOf(_type),
          onSelected: (i) => setState(() => _type = types[i]),
        ),
        const SizedBox(height: PicPosSpacing.sm),
        SearchablePicker<int>(key: const Key('voucher.wh'), label: t('warehouse'),
          searchHint: t('scanOrType'), emptyText: t('lookupNone'),
          options: [for (final w in whs) w.id], value: _wh,
          labelOf: (id) => whs.firstWhere((w) => w.id == id).name,
          searchTextOf: (id) { final w = whs.firstWhere((w) => w.id == id); return '${w.name} ${w.code} $id'; },
          normalize: normalizeSearchText, onChanged: _busy ? null : (id) => setState(() => _wh = id)),
        const SizedBox(height: PicPosSpacing.sm),
        TextField(key: const Key('voucher.reason'), controller: _reason, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: t('reasonRequired'))),
        const SizedBox(height: PicPosSpacing.md),
        LinePicker(ops: widget.ops, lines: _lines, askBatch: _type == 'in', onChanged: () => setState(() {})),
      ]),
    );
  }
}
