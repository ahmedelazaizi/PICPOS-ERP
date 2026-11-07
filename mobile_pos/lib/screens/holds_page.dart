import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import '../session/pos_session.dart';
import '../store/pos_holds_store.dart';

class HoldsPage extends StatefulWidget {
  const HoldsPage({super.key, this.session, this.apiOverride, this.storeOverride});

  final PosSession? session;
  final M1PosApiClient? apiOverride;
  final PosHoldsStore? storeOverride;

  @override
  State<HoldsPage> createState() => _HoldsPageState();
}

class _HoldsPageState extends State<HoldsPage> {
  late Future<PosHoldsStore> _store;
  List<Map<String, Object?>> _serverHolds = [];
  List<Map<String, Object?>> _localDrafts = [];
  String? _error;
  int? _activeOwnerUserId, _activeBranchId;
  bool _loading = true;

  M1PosApiClient? get _api => widget.apiOverride ?? widget.session?.posApi;

  @override
  void initState() {
    super.initState();
    _store = _openStore();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant HoldsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session ||
        oldWidget.storeOverride != widget.storeOverride) {
      _store = _openStore();
      _refresh();
    }
  }

  Future<PosHoldsStore> _openStore() async =>
      widget.storeOverride ??
      await (widget.session?.holdsStore ??
          Future.value(PosHoldsStore.memory()));

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final api = _api;
    var ownerUserId = widget.session?.ownerUserId;
    var branchId = widget.session?.branchId;
    final serverHolds = <Map<String, Object?>>[];
    if (api != null) {
      try {
        final bootstrap = await api.bootstrap();
        final owner = bootstrap.user['id'];
        final branch = bootstrap.branch['id'];
        if (owner is num && branch is num) {
          ownerUserId = owner.toInt();
          branchId = branch.toInt();
          await widget.session?.rememberHoldOwner(ownerUserId, branchId);
        }
      } on M1PosApiError catch (error) {
        _error = error.code;
      }
      try {
        serverHolds.addAll(await api.listHolds());
      } on M1PosApiError catch (error) {
        _error ??= error.code;
      }
    }
    final localDrafts = ownerUserId == null || branchId == null
        ? <Map<String, Object?>>[]
        : (await (await _store).allFor(ownerUserId, branchId))
              .where((row) => row['synced'] != true)
              .toList();
    if (!mounted) return;
    setState(() {
      _activeOwnerUserId = ownerUserId;
      _activeBranchId = branchId;
      _serverHolds = serverHolds;
      _localDrafts = localDrafts;
      _loading = false;
    });
  }

  Future<void> _syncDrafts() async {
    final api = _api;
    final ownerUserId = _activeOwnerUserId;
    final branchId = _activeBranchId;
    if (api == null || ownerUserId == null || branchId == null) return;
    try {
      await (await _store).syncPending(
        api,
        ownerUserId: ownerUserId,
        branchId: branchId,
      );
      await _refresh();
    } on M1PosApiError catch (error) {
      if (mounted) setState(() => _error = error.code);
    }
  }

  String _payloadSummary(String encoded) {
    final payload = (jsonDecode(encoded) as Map).cast<String, Object?>();
    final items = (payload['items'] as List? ?? const []).cast<Map>();
    return items
        .map(
          (line) =>
              '${line['productId']} × ${line['quantity']} @ ${line['unitPrice']} · ${S.of(context)('discount')}: ${line['discount'] ?? 0}%',
        )
        .join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PicPosPageHeader(
          title: t('navHeld'),
          subtitle: t('heldSub'),
          icon: Icons.pause_circle_outline,
          actions: [
            IconButton(
              tooltip: t('retry'),
              onPressed: _loading ? null : _refresh,
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: t('syncHolds'),
              onPressed: _loading || _localDrafts.isEmpty ? null : _syncDrafts,
              icon: const Icon(Icons.sync),
            ),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(PicPosSpacing.md),
            child: Text(S.errorText(context, _error!)),
          ),
        if (_loading) const LinearProgressIndicator(),
        Expanded(
          child: ListView(
            children: [
              PicPosBlock(
                title: t('heldOrders'),
                child: _serverHolds.isEmpty
                    ? Text(t('noServerHolds'))
                    : Column(
                        children: [
                          for (final hold in _serverHolds)
                            ListTile(
                              title: Text(
                                '${hold['global_id']} · ${hold['status']}',
                              ),
                              subtitle: Text(
                                '${hold['created_at']} · ${hold['owner_user_id']}',
                              ),
                            ),
                        ],
                      ),
              ),
              PicPosBlock(
                title: t('localHoldDrafts'),
                child: _localDrafts.isEmpty
                    ? Text(t('noLocalHoldDrafts'))
                    : Column(
                        children: [
                          for (final draft in _localDrafts)
                            ListTile(
                              title: Text(
                                '${draft['globalId']} · ${t('pendingNotSynced')}',
                              ),
                              subtitle: Text(
                                _payloadSummary(draft['payload'] as String),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
