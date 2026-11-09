import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';
import '../l10n/strings.dart';
import '../sales/pos_invoice_calculator.dart';
import '../session/pos_session.dart';
import '../store/pos_holds_store.dart';

typedef _RepricingDecision = ({
  bool accepted,
  bool keepOldPrice,
  String? reason,
});

class SalePage extends StatefulWidget {
  const SalePage({
    super.key,
    this.session,
    this.apiOverride,
    this.localStoreOverride,
    this.isVisible = true,
    this.onOpenShift,
  });
  final PosSession? session;
  final M1PosApiClient? apiOverride;
  final PosHoldsStore? localStoreOverride;
  final bool isVisible;
  final VoidCallback? onOpenShift;
  @override
  State<SalePage> createState() => _SalePageState();
}

class _SalePageState extends State<SalePage> with WidgetsBindingObserver {
  final _search = TextEditingController();
  final _cart = <int, Map<String, Object?>>{};
  M1PosBootstrap? _bootstrap;
  M1PosShift? _confirmedShift;
  Map<String, Object?>? _preview, _receipt;
  String? _globalId, _key, _error, _errorMessage, _holdGlobalId;
  String? _holdStatus;
  String? _editingHoldId, _editingLockToken;
  int? _editingVersion;
  double _editingDiscount = 0;
  Future<PosHoldsStore>? _holdsStore;
  Timer? _connectionTimer;
  bool _busy = false;
  bool _showCatalog = true;
  bool _bootstrapRequested = false;
  bool _online = false;
  bool _localPreview = false;
  bool _usingCachedCatalog = false;
  bool _syncingSales = false;
  int _pendingSales = 0;
  int _rejectedSales = 0;
  DateTime? _catalogCachedAt;
  String? _rejectionMessage, _lastSyncedReceipt;
  Future<PosHoldsStore> get _localHolds =>
      _holdsStore ??= widget.localStoreOverride != null
      ? Future.value(widget.localStoreOverride!)
      : widget.session == null
      ? Future.value(PosHoldsStore.memory())
      : widget.session!.holdsStore;
  Map<String, Object?>? get _cashSafe {
    for (final safe in _bootstrap?.safes ?? const <Map<String, Object?>>[]) {
      if (safe['safeType'] == 'cash' && safe['id'] != null) return safe;
    }
    return null;
  }

  bool get canHold =>
      (widget.apiOverride ?? widget.session?.posApi) != null &&
      _bootstrap != null;

  bool get canSell => canHold && _cashSafe != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startConnectionChecks();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectionTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startConnectionChecks();
      if (widget.isVisible) unawaited(_checkConnection());
    } else {
      _connectionTimer?.cancel();
      _connectionTimer = null;
    }
  }

  void _startConnectionChecks() {
    _connectionTimer?.cancel();
    if (!widget.isVisible) return;
    _connectionTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_checkConnection()),
    );
  }

  bool _isNetworkFailure(Object error) =>
      error is M1PosApiError && error.kind == ApiErrorKind.network;

  void _setOnline(bool online) {
    if (!mounted || _online == online) return;
    setState(() => _online = online);
    if (online) unawaited(_replaySales());
  }

  Future<T> _desktopCall<T>(Future<T> Function() call) async {
    try {
      final value = await call();
      _setOnline(true);
      return value;
    } on M1PosApiError catch (error) {
      if (_isNetworkFailure(error)) {
        _setOnline(false);
      } else {
        // An HTTP rejection still proves that the desktop is reachable.
        _setOnline(true);
      }
      rethrow;
    }
  }

  Future<void> _checkConnection() async {
    if (!mounted || !widget.isVisible || _syncingSales) return;
    final api = widget.apiOverride ?? widget.session?.posApi;
    if (api == null) return;
    try {
      await _desktopCall(() => api.bootstrap(page: 0, pageSize: 1));
      await _replaySales();
    } on M1PosApiError {
      // The current state and any cached catalog remain usable while offline.
    }
  }

  Future<void> _acceptBootstrap(M1PosBootstrap bootstrap) async {
    final owner = bootstrap.user['id'];
    final branch = bootstrap.branch['id'];
    if (owner is! num || branch is! num) return;
    final ownerId = owner.toInt();
    final branchId = branch.toInt();
    final deviceId =
        (widget.apiOverride ?? widget.session?.posApi)?.credentials.deviceId;
    await widget.session?.rememberHoldOwner(ownerId, branchId);
    final store = await _localHolds;
    if (deviceId != null && deviceId.isNotEmpty) {
      await store.saveBootstrap(
        deviceId: deviceId,
        ownerUserId: ownerId,
        branchId: branchId,
        bootstrap: bootstrap,
      );
    }
    if (mounted) {
      setState(() {
        _bootstrap = bootstrap;
        _catalogCachedAt = DateTime.now();
        _usingCachedCatalog = false;
        _error = null;
      });
    }
    await _refreshOutboxCounts();
  }

  Future<void> _refreshOutboxCounts() async {
    final bootstrap = _bootstrap;
    final owner = bootstrap?.user['id'];
    final branch = bootstrap?.branch['id'];
    final deviceId =
        (widget.apiOverride ?? widget.session?.posApi)?.credentials.deviceId;
    if (owner is! num || branch is! num || deviceId == null) return;
    final rows = await (await _localHolds).salesFor(
      deviceId: deviceId,
      ownerUserId: owner.toInt(),
      branchId: branch.toInt(),
    );
    if (!mounted) return;
    setState(() {
      _pendingSales = rows.where((row) => row.status.name == 'pending').length;
      _rejectedSales = rows
          .where((row) => row.status.name == 'rejected')
          .length;
      final closedShiftRejected = rows.any(
        (row) =>
            row.status.name == 'rejected' &&
            row.payload['rejectionCode'] ==
                'shift_closed_manual_reconciliation',
      );
      _rejectionMessage = closedShiftRejected
          ? S.of(context)('saleRejectedClosedShift')
          : rows
                .where((row) => row.status.name == 'rejected')
                .map((row) => row.error)
                .firstOrNull;
    });
  }

  Future<void> _replaySales() async {
    if (!mounted || _syncingSales || !_online) return;
    final bootstrap = _bootstrap;
    final owner = bootstrap?.user['id'];
    final branch = bootstrap?.branch['id'];
    final api = widget.apiOverride ?? widget.session?.posApi;
    final deviceId = api?.credentials.deviceId;
    if (owner is! num || branch is! num || api == null || deviceId == null) {
      return;
    }
    _syncingSales = true;
    try {
      final store = await _localHolds;
      final replay = await store.replaySales(
        api,
        deviceId: deviceId,
        ownerUserId: owner.toInt(),
        branchId: branch.toInt(),
      );
      if (replay.networkFailure) _setOnline(false);
      final sent = (await store.salesFor(
        deviceId: deviceId,
        ownerUserId: owner.toInt(),
        branchId: branch.toInt(),
      )).where((row) => row.status.name == 'accepted').toList();
      if (sent.isNotEmpty && mounted) {
        final receipt = sent.last.payload['receipt'];
        if (receipt is Map) {
          setState(
            () => _lastSyncedReceipt =
                '${receipt['invoiceNumber'] ?? receipt['number'] ?? ''}',
          );
        }
      }
      await _refreshOutboxCounts();
    } finally {
      _syncingSales = false;
    }
  }

  Future<void> _syncNow() async {
    await _checkConnection();
    if (_online) await _replaySales();
  }

  Future<void> _discardRejected() async {
    final bootstrap = _bootstrap;
    final api = widget.apiOverride ?? widget.session?.posApi;
    final owner = bootstrap?.user['id'];
    final branch = bootstrap?.branch['id'];
    final deviceId = api?.credentials.deviceId;
    if (api == null || deviceId == null || owner is! num || branch is! num) {
      return;
    }
    final store = await _localHolds;
    final rejected = (await store.salesFor(
      deviceId: deviceId,
      ownerUserId: owner.toInt(),
      branchId: branch.toInt(),
    )).where((row) => row.status.name == 'rejected');
    for (final row in rejected) {
      await store.discardSale(row.globalId);
    }
    await _refreshOutboxCounts();
  }

  String _formatMoney(Object? value) {
    final decimals = (_bootstrap?.policy['decimals'] as num?)?.toInt() ?? 2;
    final number = value is num
        ? value.toDouble()
        : double.tryParse('$value') ?? 0;
    return number.toStringAsFixed(decimals.clamp(0, 6));
  }

  String _productName(int id) {
    for (final product
        in _bootstrap?.catalog.items ?? const <Map<String, Object?>>[]) {
      if (product['id'] == id) return '${product['name']}';
    }
    return '$id';
  }

  @override
  void didUpdateWidget(covariant SalePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isVisible != widget.isVisible) _startConnectionChecks();
    if (oldWidget.session != widget.session) _load();
  }

  Future<void> _refreshShift({required bool online}) async {
    final bootstrap = _bootstrap;
    final api = widget.apiOverride ?? widget.session?.posApi;
    final owner = bootstrap?.user['id'];
    final branch = bootstrap?.branch['id'];
    final device = api?.credentials.deviceId;
    if (owner is! num || branch is! num || device == null) return;
    final store = await _localHolds;
    if (online && api != null) {
      try {
        final current = await _desktopCall(api.currentShift);
        final shift = current.shift;
        if (shift == null) {
          await store.clearShiftSnapshot(
            deviceId: device,
            ownerUserId: owner.toInt(),
            branchId: branch.toInt(),
          );
        } else {
          await store.saveShiftSnapshot(
            deviceId: device,
            ownerUserId: owner.toInt(),
            branchId: branch.toInt(),
            shift: shift,
          );
        }
        if (mounted) {
          setState(
            () => _confirmedShift = shift?.status == 'open' ? shift : null,
          );
        }
        return;
      } on M1PosApiError catch (error) {
        if (!_isNetworkFailure(error)) rethrow;
        _setOnline(false);
      }
    }
    final cached = await store.loadShiftSnapshot(
      deviceId: device,
      ownerUserId: owner.toInt(),
      branchId: branch.toInt(),
    );
    if (mounted) {
      setState(
        () => _confirmedShift = cached?.shift.status == 'open'
            ? cached!.shift
            : null,
      );
    }
  }

  Future<bool> _ensureOpenShift() async {
    if (_online) {
      await _refreshShift(online: true);
    } else {
      await _refreshShift(online: false);
    }
    return _confirmedShift?.status == 'open';
  }

  Future<void> _load() async {
    final api = widget.apiOverride ?? widget.session?.posApi;
    if (api == null) {
      if (mounted) setState(() => _bootstrap = null);
      return;
    }
    final deviceId = api.credentials.deviceId;
    if (deviceId == null) return;
    try {
      // Whole catalog (every page): one page would hide later products.
      final bootstrap = await _desktopCall(api.bootstrapAll);
      await _acceptBootstrap(bootstrap);
      await _refreshShift(online: true);
      final owner = bootstrap.user['id'];
      final branch = bootstrap.branch['id'];
      if (owner is! num || branch is! num) return;
      final ownerUserId = owner.toInt();
      final branchId = branch.toInt();
      final store = await _localHolds;
      final pending = (await store.allFor(
        ownerUserId,
        branchId,
      )).any((row) => row['synced'] != true);
      if (mounted && pending) setState(() => _holdStatus = 'pending');
      try {
        final synced = await _desktopCall(
          () => store.syncPending(
            api,
            ownerUserId: ownerUserId,
            branchId: branchId,
          ),
        );
        if (mounted && synced > 0) setState(() => _holdStatus = 'synced');
      } on M1PosApiError catch (error) {
        _recordCallFailure(error);
        if (mounted) setState(() => _error = error.code);
      }
      await _refreshOutboxCounts();
      await _replaySales();
    } on M1PosApiError catch (error) {
      _recordCallFailure(error);
      if (_isNetworkFailure(error)) {
        final store = await _localHolds;
        final cached =
            widget.session?.ownerUserId != null &&
                widget.session?.branchId != null
            ? await store.loadBootstrap(
                deviceId: deviceId,
                ownerUserId: widget.session!.ownerUserId!,
                branchId: widget.session!.branchId!,
              )
            : await store.latestBootstrapForDevice(
                deviceId: deviceId,
                branchId: widget.session?.branchId,
              );
        if (cached != null && mounted) {
          setState(() {
            _bootstrap = cached.bootstrap;
            _catalogCachedAt = cached.cachedAt;
            _usingCachedCatalog = true;
            _error = null;
          });
          await _refreshShift(online: false);
          await _refreshOutboxCounts();
          return;
        }
      }
      if (mounted) setState(() => _error = error.code);
    }
  }

  void _recordCallFailure(Object error) {
    if (_isNetworkFailure(error)) {
      _setOnline(false);
    } else if (error is M1PosApiError) {
      _setOnline(true);
    }
  }

  Future<void> _saveHold() async {
    final api = widget.apiOverride ?? widget.session?.posApi;
    if (api == null || _cart.isEmpty || _busy) return;
    if (_editingHoldId != null) {
      await _updateExistingHold(api);
      return;
    }
    final owner = _bootstrap?.user['id'];
    final branch = _bootstrap?.branch['id'];
    if (owner is! num || branch is! num) return;
    final ownerUserId = owner.toInt();
    final branchId = branch.toInt();
    final globalId = _holdGlobalId ??= api.newIdempotencyKey();
    final payload = <String, Object?>{
      'globalId': globalId,
      'discount': 0,
      'items': _cart.values
          .map((item) => Map<String, Object?>.from(item))
          .toList(),
    };
    final local = await _localHolds;
    await local.savePending(
      globalId,
      payload,
      ownerUserId: ownerUserId,
      branchId: branchId,
    );
    if (mounted) setState(() => _holdStatus = 'pending');
    try {
      final accepted = await _desktopCall(() => api.createHold(payload));
      await local.acknowledge(
        globalId,
        accepted,
        ownerUserId: ownerUserId,
        branchId: branchId,
      );
      if (mounted) {
        setState(() {
          _holdStatus = 'synced';
          _holdGlobalId = null;
          _cart.clear();
          _preview = null;
        });
      }
    } on M1PosApiError catch (error) {
      if (mounted) {
        setState(() {
          _holdStatus = 'pending';
          if (!error.error.retryable) _error = error.code;
        });
      }
    }
  }

  Future<_RepricingDecision?> _confirmRepricing(
    List<Map<String, Object?>> differences, {
    required bool canKeepOldPrice,
  }) async {
    if (differences.isEmpty) {
      return (accepted: true, keepOldPrice: false, reason: null);
    }
    return showDialog<_RepricingDecision>(
      context: context,
      builder: (dialogContext) => _RepricingConfirmationDialog(
        differences: differences,
        canKeepOldPrice: canKeepOldPrice,
      ),
    );
  }

  Future<void> _updateExistingHold(M1PosApiClient api) async {
    final holdId = _editingHoldId!;
    final update = <String, Object?>{
      'version': _editingVersion,
      'lockToken': _editingLockToken,
      'discount': _editingDiscount,
      'items': _cart.values
          .map((line) => Map<String, Object?>.from(line))
          .toList(),
    };
    try {
      final preview = await _desktopCall(
        () => api.previewHoldUpdate(holdId, update),
      );
      final differences = (preview['differences'] as List? ?? const [])
          .cast<Map<String, Object?>>();
      final decision = await _confirmRepricing(
        differences,
        canKeepOldPrice: _bootstrap?.policy['canEditPrice'] == true,
      );
      if (decision == null || !decision.accepted) return;
      final acceptedUpdate = {
        ...update,
        if (decision.keepOldPrice) 'keepOldPrice': true,
        if (decision.reason != null) 'priceReason': decision.reason,
      };
      final finalPreview = decision.keepOldPrice
          ? await _desktopCall(
              () => api.previewHoldUpdate(holdId, acceptedUpdate),
            )
          : preview;
      final confirmedDifferences =
          (finalPreview['differences'] as List? ?? const [])
              .cast<Map<String, Object?>>();
      await _desktopCall(
        () => api.updateHold(holdId, {
          ...acceptedUpdate,
          'acceptRepricing': true,
          'expectedDifferences': confirmedDifferences,
        }),
      );
      if (mounted) {
        setState(() {
          _editingHoldId = null;
          _editingLockToken = null;
          _editingVersion = null;
          _editingDiscount = 0;
          _cart.clear();
          _showCatalog = false;
          _holdStatus = 'synced';
        });
      }
    } on M1PosApiError catch (error) {
      if (mounted) setState(() => _error = error.code);
    }
  }

  Future<void> _editServerHold(Map<String, Object?> hold) async {
    final api = widget.apiOverride ?? widget.session?.posApi;
    if (api == null) return;
    if (_cart.isNotEmpty || _preview != null || _key != null || _busy) {
      if (mounted) setState(() => _error = 'clearSaleBeforeEditHold');
      return;
    }
    try {
      final id = '${hold['global_id']}';
      final lock = await _desktopCall(() => api.lockHold(id));
      final payload =
          (jsonDecode(
                    lock['payload_json'] as String? ??
                        hold['payload_json'] as String,
                  )
                  as Map)
              .cast<String, Object?>();
      final lines = (payload['items'] as List)
          .map((line) => (line as Map).cast<String, Object?>())
          .toList();
      if (mounted) {
        setState(() {
          _cart
            ..clear()
            ..addEntries(
              lines.map((line) => MapEntry(line['productId'] as int, line)),
            );
          _editingHoldId = id;
          _editingVersion = (lock['version'] as num).toInt();
          _editingLockToken = lock['lockToken'] as String;
          _editingDiscount = (payload['discount'] as num?)?.toDouble() ?? 0;
          _preview = null;
          _showCatalog = false;
        });
      }
    } on M1PosApiError catch (error) {
      if (mounted) setState(() => _error = error.code);
    }
  }

  Future<void> _cancelServerHold(Map<String, Object?> hold) async {
    final api = widget.apiOverride ?? widget.session?.posApi;
    if (api == null) return;
    var enteredReason = '';
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(S.of(context)('cancelHold')),
        content: TextField(
          autofocus: true,
          onChanged: (value) => enteredReason = value,
          decoration: InputDecoration(labelText: S.of(context)('cancelReason')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(S.of(context)('receiptClose')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, enteredReason.trim()),
            child: Text(S.of(context)('cancelHold')),
          ),
        ],
      ),
    );
    if (reason == null || reason.trim().isEmpty) return;
    try {
      await _desktopCall(
        () => api.cancelHold(
          '${hold['global_id']}',
          version: (hold['version'] as num).toInt(),
          reason: reason.trim(),
        ),
      );
      if (mounted) setState(() => _holdStatus = 'synced');
    } on M1PosApiError catch (error) {
      if (mounted) setState(() => _error = error.code);
    }
  }

  Future<void> _openServerHolds() async {
    final api = widget.apiOverride ?? widget.session?.posApi;
    if (api == null) return;
    try {
      final holds = await _desktopCall(api.listHolds);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(S.of(context)('heldOrders')),
          content: SizedBox(
            width: 520,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final hold in holds)
                  ListTile(
                    title: Text('${hold['global_id']} · ${hold['status']}'),
                    subtitle: Text(
                      '${hold['created_at']} · ${hold['owner_user_id']}',
                    ),
                    trailing: hold['status'] == 'cancelled'
                        ? null
                        : Wrap(
                            spacing: 4,
                            children: [
                              if (hold['status'] == 'active')
                                IconButton(
                                  tooltip: S.of(context)('editHold'),
                                  onPressed: () {
                                    Navigator.pop(dialogContext);
                                    _editServerHold(hold);
                                  },
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                              if (hold['status'] == 'active')
                                IconButton(
                                  tooltip: S.of(context)('cancelHold'),
                                  onPressed: () {
                                    Navigator.pop(dialogContext);
                                    _cancelServerHold(hold);
                                  },
                                  icon: const Icon(Icons.cancel_outlined),
                                ),
                              if (hold['status'] == 'active')
                                IconButton(
                                  tooltip: S.of(context)('resumeHold'),
                                  onPressed: () {
                                    Navigator.pop(dialogContext);
                                    _editServerHold(hold);
                                  },
                                  icon: const Icon(Icons.play_arrow),
                                ),
                              if (hold['status'] == 'expired' &&
                                  _bootstrap?.policy['canManageHolds'] == true)
                                IconButton(
                                  tooltip: S.of(context)('restoreHold'),
                                  onPressed: () {
                                    Navigator.pop(dialogContext);
                                    _restoreServerHold('${hold['global_id']}');
                                  },
                                  icon: const Icon(Icons.restore),
                                ),
                            ],
                          ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(S.of(context)('receiptClose')),
            ),
          ],
        ),
      );
    } on M1PosApiError catch (error) {
      if (mounted) setState(() => _error = error.code);
    }
  }

  Future<void> _restoreServerHold(String sourceGlobalId) async {
    final api = widget.apiOverride ?? widget.session?.posApi;
    if (api == null || _bootstrap?.policy['canManageHolds'] != true) return;
    final newGlobalId = api.newIdempotencyKey();
    try {
      final preview = await _desktopCall(
        () => api.previewHoldRestore(sourceGlobalId, newGlobalId),
      );
      final differences = (preview['differences'] as List? ?? const [])
          .cast<Map<String, Object?>>();
      final decision = await _confirmRepricing(
        differences,
        canKeepOldPrice: _bootstrap?.policy['canEditPrice'] == true,
      );
      if (decision == null || !decision.accepted) return;
      final restore = {
        'globalId': newGlobalId,
        if (decision.keepOldPrice) 'keepOldPrice': true,
        if (decision.reason != null) 'priceReason': decision.reason,
      };
      final finalPreview = decision.keepOldPrice
          ? await _desktopCall(
              () => api.previewHoldRestore(
                sourceGlobalId,
                newGlobalId,
                keepOldPrice: true,
                priceReason: decision.reason,
              ),
            )
          : preview;
      final confirmedDifferences =
          (finalPreview['differences'] as List? ?? const [])
              .cast<Map<String, Object?>>();
      await _desktopCall(
        () => api.restoreHold(sourceGlobalId, {
          ...restore,
          'acceptRepricing': true,
          'expectedDifferences': confirmedDifferences,
        }),
      );
      if (mounted) setState(() => _holdStatus = 'synced');
    } on M1PosApiError catch (error) {
      if (mounted) setState(() => _error = error.code);
    }
  }

  double _number(Object? value) =>
      value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

  Map<String, Object?> _calculateLocalPreview(M1PosBootstrap bootstrap) {
    final lines = _cart.values
        .map(
          (item) => PosSaleLine(
            productId: item['productId'] as int,
            quantity: _number(item['quantity']),
            unitPrice: _number(item['unitPrice']),
            discountPercent: _number(item['discount']),
            taxRate: _number(item['taxRate']),
            taxExempt: item['taxExempt'] == true,
            quantityInBase: _number(item['quantityInBase']),
          ),
        )
        .toList();
    final result = PosInvoiceCalculator.calculate(
      lines: lines,
      pricesIncludeTax: bootstrap.policy['pricesIncludeTax'] == true,
      decimals: (bootstrap.policy['decimals'] as num?)?.toInt() ?? 2,
      invoiceDiscountAmount: _editingDiscount,
    );
    return result.toPreviewFields(
      pricesIncludeTax: bootstrap.policy['pricesIncludeTax'] == true,
    );
  }

  Map<String, Object?> _salePayload(
    M1PosApiClient api,
    M1PosBootstrap bootstrap,
  ) {
    _globalId ??= api.newIdempotencyKey();
    _key ??= api.newIdempotencyKey();
    final amount = _preview!['total'];
    return {
      ..._preview!,
      'globalId': _globalId,
      'shiftGlobalId': _confirmedShift!.globalId,
      'userId': bootstrap.user['id'],
      'branchId': bootstrap.branch['id'],
      'warehouseId': bootstrap.warehouse['id'],
      if (bootstrap.policy.containsKey('pricesIncludeTax'))
        'pricesIncludeTax': bootstrap.policy['pricesIncludeTax'],
      'paid': amount,
      'paymentMethod': 'cash',
      'cashSafeId': _cashSafe!['id'],
      'cashAmount': amount,
      'items': _preview!['items'],
    };
  }

  Future<void> _queueOfflineSale(
    M1PosApiClient api,
    M1PosBootstrap bootstrap,
    Map<String, Object?> sale,
  ) async {
    final globalId = sale['globalId'] as String;
    final deviceId = api.credentials.deviceId;
    if (deviceId == null) return;
    final idempotencyKey = _key!;
    await (await _localHolds).queueSale(
      globalId: globalId,
      idempotencyKey: idempotencyKey,
      deviceId: deviceId,
      ownerUserId: (bootstrap.user['id'] as num).toInt(),
      branchId: (bootstrap.branch['id'] as num).toInt(),
      shiftGlobalId: sale['shiftGlobalId'] as String,
      sale: sale,
    );
    final localNumber = 'LOCAL-${globalId.substring(0, 8)}';
    if (mounted) {
      setState(() {
        _receipt = {
          'invoiceNumber': localNumber,
          'total': sale['total'],
          '_localPending': true,
        };
        _cart.clear();
        _preview = null;
        _localPreview = false;
        _key = null;
        _globalId = null;
      });
    }
    await _refreshOutboxCounts();
  }

  Future<void> _checkout() async {
    final api = widget.apiOverride ?? widget.session?.posApi;
    final bootstrap = _bootstrap;
    if (api == null ||
        bootstrap == null ||
        _cart.isEmpty ||
        _busy ||
        _editingHoldId != null) {
      return;
    }
    if (!await _ensureOpenShift()) {
      if (mounted) {
        setState(() {
          _error = 'no_open_shift';
          _errorMessage = S.of(context)('saleNeedsShift');
        });
      }
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _errorMessage = null;
    });
    Map<String, Object?>? attemptedSale;
    try {
      if (_preview == null) {
        if (!_online) {
          setState(() {
            _preview = _calculateLocalPreview(bootstrap);
            _localPreview = true;
          });
          return;
        }
        final sale = <String, Object?>{
          'globalId': _globalId ??= api.newIdempotencyKey(),
          'userId': bootstrap.user['id'],
          'branchId': bootstrap.branch['id'],
          'warehouseId': bootstrap.warehouse['id'],
          if (bootstrap.policy.containsKey('pricesIncludeTax'))
            'pricesIncludeTax': bootstrap.policy['pricesIncludeTax'],
          'subtotal': 0,
          'discount': 0,
          'tax': 0,
          'total': 0,
          'paid': 0,
          'paymentMethod': 'cash',
          'cashSafeId': _cashSafe!['id'],
          'cashAmount': 0,
          'items': _cart.values.toList(),
        };
        final result = await _desktopCall(() => api.preview(sale));
        setState(() {
          _preview = result.fields;
          _localPreview = false;
        });
        return;
      }

      attemptedSale = _salePayload(api, bootstrap);
      if (!_online) {
        await _queueOfflineSale(api, bootstrap, attemptedSale);
        return;
      }
      final created = await _desktopCall(
        () => api.createSale(attemptedSale!, idempotencyKey: _key!),
      );
      setState(() {
        _receipt = (created.fields['receipt'] as Map).cast<String, Object?>();
        _cart.clear();
        _preview = null;
        _localPreview = false;
        _key = null;
        _globalId = null;
      });
    } catch (error) {
      if (_isNetworkFailure(error) && attemptedSale != null) {
        await _queueOfflineSale(api, bootstrap, attemptedSale);
      } else if (_isNetworkFailure(error) && _preview == null && mounted) {
        setState(() {
          _preview = _calculateLocalPreview(bootstrap);
          _localPreview = true;
        });
      } else if (mounted) {
        setState(() {
          final totalsMismatch =
              error is M1PosApiError && error.code == 'totals_mismatch';
          if (totalsMismatch) {
            _preview = null;
            _localPreview = false;
            _key = null;
            _globalId = null;
          }
          _error = posErrorCode(error);
          _errorMessage = totalsMismatch
              ? S.of(context)('totalsMismatch')
              : error is M1PosApiError
              ? (error.error.message ?? error.error.code)
              : null;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The product an exact barcode scan points at (primary, alternate or unit
  /// barcode), or null when the search text is not a known barcode.
  Map<String, Object?>? _scannedProduct() =>
      _bootstrap?.catalog.findByBarcode(_search.text);

  /// An exact barcode match always wins over the name/code text search.
  List<Map<String, Object?>> _visibleProducts() {
    final scanned = _scannedProduct();
    if (scanned != null) return [scanned];
    final needle = _search.text.toLowerCase();
    return (_bootstrap?.catalog.items ?? const <Map<String, Object?>>[])
        .where(
          (p) => '${p['name']} ${p['code']} ${p['barcode']}'
              .toLowerCase()
              .contains(needle),
        )
        .toList();
  }

  /// Scanner "Enter": add the exactly-matched product and clear the field.
  void _submitScan() {
    final scanned = _scannedProduct();
    if (scanned == null || _key != null || !canHold) return;
    _addToCart(scanned);
    _search.clear();
  }

  void _addToCart(Map<String, Object?> p) {
    final id = p['id'] as int;
    setState(() {
      final old = _cart[id];
      _cart[id] = old == null
          ? {
              'productId': id,
              'quantity': 1.0,
              'unitPrice': p['salePrice'],
              'discount': 0.0,
              'taxRate': p['taxRate'] ?? 0,
              'taxExempt': p['taxExempt'] == true,
              'quantityInBase': 1.0,
            }
          : {...old, 'quantity': (old['quantity'] as num).toDouble() + 1};
      _preview = null;
      _showCatalog = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_bootstrapRequested) {
      _bootstrapRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
    final t = S.of(context);
    final products = _visibleProducts();
    final hasSession = (widget.apiOverride ?? widget.session?.posApi) != null;
    final items = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(PicPosSpacing.lg),
          child: TextField(
            controller: _search,
            enabled: _key == null,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submitScan(),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: t('scanOrSearch'),
            ),
          ),
        ),
        Expanded(
          child: products.isEmpty
              ? EmptyState(
                  icon: Icons.grid_view_outlined,
                  title: t('items'),
                  message: _error == null
                      ? (hasSession ? t('itemsEmpty') : t('itemsMsg'))
                      : _errorMessage ?? S.errorText(context, _error!),
                )
              : ListView(
                  children: [
                    for (final p in products)
                      ListTile(
                        key: ValueKey('product-${p['id']}'),
                        title: Text('${p['name']}'),
                        subtitle: Text('${p['code']} · ${p['salePrice']}'),
                        trailing: IconButton(
                          icon: const Icon(Icons.add_shopping_cart),
                          onPressed: canHold && _key == null
                              ? () => _addToCart(p)
                              : null,
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
    final cart = PicPosBlock(
      title: t('cart'),
      actions:
          MediaQuery.sizeOf(context).width < PicPosBreakpoints.expanded &&
              _cart.isNotEmpty
          ? [
              IconButton(
                tooltip: t('items'),
                onPressed: () => setState(() => _showCatalog = true),
                icon: const Icon(Icons.add_shopping_cart),
              ),
            ]
          : const [],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_cart.isEmpty)
                Text(t('cartEmpty'))
              else
                ..._cart.values.map(
                  (v) => ListTile(
                    dense: true,
                    title: Text(_productName(v['productId'] as int)),
                    subtitle: Text('${v['quantity']} × ${v['unitPrice']}'),
                  ),
                ),
              if (_preview != null && _localPreview)
                Padding(
                  padding: const EdgeInsets.all(PicPosSpacing.xs),
                  child: Text(t('localPreviewLabel')),
                ),
              if (_preview != null)
                ...['subtotal', 'tax', 'total'].map(
                  (k) => ListTile(
                    dense: true,
                    title: Text(
                      t(k),
                      style: k == 'total'
                          ? Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            )
                          : null,
                    ),
                    trailing: Text(
                      _formatMoney(_preview![k]),
                      style: k == 'total'
                          ? Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            )
                          : null,
                    ),
                  ),
                ),
            ],
          ),
          if (_bootstrap != null && _confirmedShift == null) ...[
            Text(t('saleNeedsShift')),
            if (widget.onOpenShift != null)
              TextButton(
                onPressed: widget.onOpenShift,
                child: Text(t('openShiftTab')),
              ),
          ],
          if (_holdStatus == 'pending') Text(t('pendingNotSynced')),
          if (_holdStatus == 'synced') Text(t('holdAccepted')),
          if (_error != null)
            Text(
              _errorMessage?.isNotEmpty == true
                  ? _errorMessage!
                  : S.errorText(context, _error!),
            ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: canHold && _cart.isNotEmpty && !_busy
                      ? _saveHold
                      : null,
                  child: Text(
                    t(_editingHoldId == null ? 'holdCart' : 'saveHoldChanges'),
                  ),
                ),
              ),
              if (_editingHoldId == null) ...[
                const SizedBox(width: PicPosSpacing.sm),
                Expanded(
                  child: FilledButton(
                    onPressed: canSell && _cart.isNotEmpty && !_busy
                        ? _checkout
                        : null,
                    child: Text(
                      _busy
                          ? '…'
                          : _preview == null
                          ? t(
                              hasSession && !_online
                                  ? 'localPreviewAction'
                                  : 'previewAction',
                            )
                          : t('pay'),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PicPosPageHeader(
          title: t('navSale'),
          subtitle: t('saleSub'),
          icon: Icons.shopping_cart_outlined,
          actions: [
            IconButton(
              tooltip: t('heldOrders'),
              onPressed: hasSession ? _openServerHolds : null,
              icon: const Icon(Icons.pause_circle_outline),
            ),
            if (hasSession)
              IconButton(
                tooltip: t('syncOffline'),
                onPressed: _busy ? null : _syncNow,
                icon: const Icon(Icons.sync),
              ),
            StatusPill(
              label: hasSession
                  ? t(_online ? 'onlineStatus' : 'offlineStatus')
                  : t('previewStatus'),
              tone: hasSession
                  ? (_online ? PicPosTone.success : PicPosTone.warning)
                  : PicPosTone.warning,
              icon: hasSession
                  ? (_online
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_off_outlined)
                  : Icons.visibility_outlined,
            ),
            if (_holdStatus == 'synced')
              StatusPill(
                label: t('holdAccepted'),
                tone: PicPosTone.success,
                icon: Icons.cloud_done_outlined,
              ),
            if (_holdStatus == 'pending')
              StatusPill(
                label: t('pendingNotSynced'),
                tone: PicPosTone.warning,
                icon: Icons.cloud_off_outlined,
              ),
          ],
        ),
        if (_usingCachedCatalog && _catalogCachedAt != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PicPosSpacing.md),
            child: Text(
              t('offlineCatalogNote', {
                'time': _catalogCachedAt!.toLocal().toString(),
              }),
            ),
          ),
        if (_pendingSales > 0 || _rejectedSales > 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PicPosSpacing.md),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    t('outboxCounts', {
                      'pending': '$_pendingSales',
                      'rejected': '$_rejectedSales',
                    }),
                  ),
                ),
                if (_rejectedSales > 0)
                  TextButton(
                    onPressed: _discardRejected,
                    child: Text(t('discardRejected')),
                  ),
              ],
            ),
          ),
        if (_lastSyncedReceipt != null && _lastSyncedReceipt!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PicPosSpacing.md),
            child: Text(
              t('syncedReceiptNumber', {'number': _lastSyncedReceipt!}),
            ),
          ),
        if (_rejectionMessage != null && _rejectedSales > 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PicPosSpacing.md),
            child: Text(_rejectionMessage!),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) => c.maxWidth < PicPosBreakpoints.expanded
                ? Column(
                    children: [
                      Expanded(
                        child: _cart.isEmpty || _showCatalog ? items : cart,
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: items),
                      SizedBox(
                        width: 380,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: cart,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        if (_receipt != null)
          AlertDialog(
            title: Text(
              t(
                'receiptTitle',
              ).replaceAll('{number}', '${_receipt!['invoiceNumber'] ?? ''}'),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_receipt!['_localPending'] == true)
                  Padding(
                    padding: const EdgeInsets.only(bottom: PicPosSpacing.sm),
                    child: Text(t('localReceiptPending')),
                  ),
                Text('${t('total')}: ${_formatMoney(_receipt!['total'])}'),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => setState(() => _receipt = null),
                child: Text(t('receiptClose')),
              ),
            ],
          ),
      ],
    );
  }
}

class _RepricingConfirmationDialog extends StatefulWidget {
  const _RepricingConfirmationDialog({
    required this.differences,
    required this.canKeepOldPrice,
  });

  final List<Map<String, Object?>> differences;
  final bool canKeepOldPrice;

  @override
  State<_RepricingConfirmationDialog> createState() =>
      _RepricingConfirmationDialogState();
}

class _RepricingConfirmationDialogState
    extends State<_RepricingConfirmationDialog> {
  final _reasonController = TextEditingController();
  bool _missingReason = false;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  String _formatDifference(Map<String, Object?> change, Tr translate) {
    if (change['kind'] == 'invoiceDiscount') {
      return '${translate('invoiceDiscount')}: ${change['oldDiscount']} → ${change['newDiscount']}';
    }
    final discount = change.containsKey('oldDiscount')
        ? '; ${translate('discount')} ${change['oldDiscount']} → ${change['newDiscount']}'
        : '';
    return '${change['productId']}: ${change['oldPrice']} → ${change['newPrice']}; ${translate('tax')} ${change['oldTaxRate']} → ${change['newTaxRate']}; ${translate('stock')} ${change['oldStock']} → ${change['newStock']}$discount';
  }

  void _keepOldPrice() {
    final reason = _reasonController.text.trim();
    if (reason.isEmpty) {
      setState(() => _missingReason = true);
      return;
    }
    Navigator.pop(context, (
      accepted: true,
      keepOldPrice: true,
      reason: reason,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return AlertDialog(
      title: Text(t('repricingDifferences')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.differences
                .map((change) => _formatDifference(change, t))
                .join('\n'),
          ),
          const SizedBox(height: PicPosSpacing.sm),
          Text(
            t(
              widget.canKeepOldPrice
                  ? 'priceOverrideAvailable'
                  : 'priceOverrideUnavailable',
            ),
          ),
          if (widget.canKeepOldPrice) ...[
            TextField(
              controller: _reasonController,
              autofocus: false,
              onChanged: (_) => setState(() => _missingReason = false),
              decoration: InputDecoration(
                labelText: t('priceOverrideReason'),
                errorText: _missingReason
                    ? t('priceOverrideReasonRequired')
                    : null,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('receiptClose')),
        ),
        OutlinedButton(
          onPressed: () => Navigator.pop(context, (
            accepted: true,
            keepOldPrice: false,
            reason: null,
          )),
          child: Text(t('continueAction')),
        ),
        if (widget.canKeepOldPrice)
          FilledButton(
            onPressed: _keepOldPrice,
            child: Text(t('keepOldPrice')),
          ),
      ],
    );
  }
}
