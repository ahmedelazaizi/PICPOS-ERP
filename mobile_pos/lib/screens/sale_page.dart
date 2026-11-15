import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';
import '../l10n/strings.dart';
import '../printing/pos_printing.dart';
import '../sales/pos_invoice_calculator.dart';
import '../sales/pos_payment.dart';
import 'pos_payment_dialog.dart';
import 'pos_manager_approval.dart';
import '../scan/product_scan_feed.dart';
import '../scan/product_scanner_page.dart';
import '../session/connection_tracker.dart';
import '../session/pos_session.dart';
import '../store/pos_holds_store.dart';
import '../store/sale_cart_draft.dart';
import 'sale_cart_line.dart';
import 'sale_connection_views.dart';
import 'sale_receipt_page.dart';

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
    this.scanFeedFactory = createCameraScanFeed,
    this.printing,
  });
  final PosSession? session;

  /// Receipt printing (desktop printer / Bluetooth); null = PDF sheet only.
  final PosPrinting? printing;
  final M1PosApiClient? apiOverride;
  final PosHoldsStore? localStoreOverride;
  final bool isVisible;
  final VoidCallback? onOpenShift;

  /// Builds the camera behind the barcode scanner page (a fake in tests).
  final ProductScanFeedFactory scanFeedFactory;
  @override
  State<SalePage> createState() => _SalePageState();
}

class _SalePageState extends State<SalePage> with WidgetsBindingObserver {
  final _search = TextEditingController();
  late final _searchFocus = FocusNode(onKeyEvent: _onSearchKey);
  final _scanQueue = SerialScanQueue();
  // Predictive suggestions (in-memory catalog only; never a server call).
  Timer? _suggestTimer;
  ProductSearchIndex<Map<String, Object?>>? _suggestIndex;
  M1PosCatalogPage? _suggestIndexOf;
  List<Map<String, Object?>> _suggestions = const [];
  bool _suggestNoResults = false;
  int _highlight = 0;
  final _cart = <int, Map<String, Object?>>{};
  M1PosBootstrap? _bootstrap;
  M1PosShift? _confirmedShift;
  Map<String, Object?>? _preview;
  PosPayment? _payment;
  String? _invoiceNumber, _invoiceDate;
  String? _globalId, _key, _error, _errorMessage, _holdGlobalId;
  String? _holdStatus;
  String? _editingHoldId, _editingLockToken;
  int? _editingVersion;
  double _editingDiscount = 0;
  Future<PosHoldsStore>? _holdsStore;
  Timer? _connectionTimer;
  Timer? _retryTimer;
  bool _loading = false;
  int _retryAttempt = 0;
  final _tracker = ConnectionTracker();
  Object? _loadFailure;
  final _cartCount = ValueNotifier<int>(0);
  bool _cartExpanded = false;
  bool _draftRestored = false;
  bool _busy = false;
  bool _bootstrapRequested = false;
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
    _retryTimer?.cancel();
    _suggestTimer?.cancel();
    _searchFocus.dispose();
    _search.dispose();
    _cartCount.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startConnectionChecks();
      // The phone just woke up: probe now (and reload the catalog if it is
      // missing or stale) instead of waiting for the next 15 s tick.
      _retryAttempt = 0;
      unawaited(_checkConnection(force: true));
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

  /// Reachable now, as the badge shows it. One failed probe after a success
  /// is a blip, not «غير متصل» (see [ConnectionTracker]).
  bool get _online => _tracker.lastSuccess != null && !_tracker.offline;

  void _noteReachable() {
    final wasOnline = _online;
    _tracker.success();
    if (!mounted) return;
    setState(() {});
    if (!wasOnline) unawaited(_replaySales());
  }

  void _noteUnreachable(Object error) {
    _tracker.failure(error);
    if (mounted) setState(() {});
  }

  Future<T> _desktopCall<T>(Future<T> Function() call) async {
    try {
      final value = await call();
      _noteReachable();
      return value;
    } on M1PosApiError catch (error) {
      if (error.error.desktopUnavailable) {
        _noteUnreachable(error);
      } else {
        // A real HTTP answer (even a rejection) proves the desktop is
        // reachable. Only `device_revoked` unpairs; a lapsed user session
        // goes back to the cashier sign-in. The pairing stays otherwise.
        _noteReachable();
        unawaited(widget.session?.handleCallFailure(error));
      }
      rethrow;
    } on Object catch (error) {
      _noteUnreachable(error);
      rethrow;
    }
  }

  /// Periodic / resume / back-on-screen probe. Reloads the catalog when it is
  /// missing or only the offline copy; otherwise a cheap one-row bootstrap.
  Future<void> _checkConnection({bool force = false}) async {
    if (!mounted || _syncingSales || _loading) return;
    if (!force && !widget.isVisible) return;
    final api = widget.apiOverride ?? widget.session?.posApi;
    if (api == null) return;
    if (_bootstrap == null || _usingCachedCatalog) {
      await _load();
      return;
    }
    try {
      await _desktopCall(() => api.bootstrap(page: 0, pageSize: 1));
      await _replaySales();
    } catch (error, stack) {
      debugPrint('Cashier desktop probe: $error\n$stack');
    }
  }

  void _recordConnectionFailure(Object error, StackTrace stack) {
    debugPrint('Cashier desktop connection: $error\n$stack');
    if (!mounted) return;
    if (_bootstrap == null) setState(() => _loadFailure = error);
  }

  /// The reason line of a failed load, in plain words.
  String _loadFailureText(Tr t, Object error) {
    if (error is M1PosApiError && !error.error.desktopUnavailable) {
      return S.errorText(context, posErrorCode(error));
    }
    return t('conn_${connectionFailureKey(error)}');
  }

  void _scheduleCatalogRetry() {
    _retryTimer?.cancel();
    if (!mounted) return;
    const delays = [2, 4, 8, 15];
    final seconds = delays[_retryAttempt.clamp(0, delays.length - 1)];
    _retryAttempt++;
    _retryTimer = Timer(Duration(seconds: seconds), () => unawaited(_load()));
  }

  Future<void> _acceptBootstrap(M1PosBootstrap bootstrap) async {
    final owner = bootstrap.user['id'];
    final branch = bootstrap.branch['id'];
    if (owner is! num || branch is! num) {
      // An answer without user/branch is not a usable bootstrap: surface it
      // (error state + retry) instead of an endless "connecting".
      throw const FormatException('incomplete');
    }
    final ownerId = owner.toInt();
    final branchId = branch.toInt();
    final deviceId =
        (widget.apiOverride ?? widget.session?.posApi)?.credentials.deviceId;
    try {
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
    } on StateError {
      rethrow; // the desktop answered for another branch: not our catalog
    } catch (error) {
      // A storage failure must not hide a catalog we already downloaded.
      debugPrint('Catalog cache not saved: $error');
    }
    if (mounted) {
      setState(() {
        _bootstrap = bootstrap;
        _catalogCachedAt = DateTime.now();
        _usingCachedCatalog = false;
        _error = null;
        _loadFailure = null;
      });
    }
    await _restoreDraft();
    await _refreshOutboxCounts();
  }

  String? _draftKey() {
    final owner = _bootstrap?.user['id'];
    final branch = _bootstrap?.branch['id'];
    final device = (widget.apiOverride ?? widget.session?.posApi)
        ?.credentials
        .deviceId;
    if (owner is! num || branch is! num || device == null) return null;
    return SaleCartDraft.key(
      deviceId: device,
      ownerUserId: owner.toInt(),
      branchId: branch.toInt(),
    );
  }

  /// Mirrors the cart to the local encrypted store (survives an app kill, a
  /// sign-in prompt, a route change).
  Future<void> _persistDraft() async {
    final key = _draftKey();
    if (key == null || _editingHoldId != null) return;
    try {
      await SaleCartDraft(await _localHolds).save(key, _cart.values.toList());
    } catch (error) {
      debugPrint('Cart draft not saved: $error');
    }
  }

  Future<void> _restoreDraft() async {
    if (_draftRestored) return;
    final key = _draftKey();
    if (key == null) return;
    _draftRestored = true;
    try {
      final lines = await SaleCartDraft(await _localHolds).load(key);
      if (lines.isEmpty || !mounted || _cart.isNotEmpty) return;
      setState(() {
        for (final line in lines) {
          _cart[line['productId'] as int] = line;
        }
        _cartCount.value = _cart.length;
      });
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(S.of(context)('cartRestored'))),
      );
    } catch (error) {
      debugPrint('Cart draft not restored: $error');
    }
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
      if (replay.networkFailure) {
        _noteUnreachable(const ApiError(kind: ApiErrorKind.network, code: 'network'));
      }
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

  /// Sync button and pull-to-refresh: a full catalog reload, then the sales
  /// waiting on the phone.
  Future<void> _syncNow() async {
    _retryAttempt = 0;
    await _load();
    _tracker.confirmOffline();
    if (mounted) setState(() {});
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
    if (oldWidget.isVisible != widget.isVisible) {
      _startConnectionChecks();
      if (widget.isVisible) unawaited(_checkConnection());
    }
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
        // Desktop restarting / rate limited / unreachable: use the cached
        // shift instead of failing the sale screen.
        if (!error.error.desktopUnavailable) rethrow;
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
    if (!mounted || _loading) return;
    final api = widget.apiOverride ?? widget.session?.posApi;
    if (api == null) {
      if (mounted) setState(() => _bootstrap = null);
      return;
    }
    final deviceId = api.credentials.deviceId;
    if (deviceId == null) return;
    _retryTimer?.cancel();
    setState(() => _loading = true);
    var loaded = false;
    try {
      // First connectivity check: turns the badge green as soon as the
      // desktop answers, before the (multi-page) catalog has arrived.
      await _desktopCall(() => api.bootstrap(page: 0, pageSize: 1));
      // Whole catalog (every page): one page would hide later products.
      final bootstrap = await _desktopCall(api.bootstrapAll);
      await _acceptBootstrap(bootstrap);
      loaded = true;
      _retryAttempt = 0;
      await _afterCatalogLoaded(api, bootstrap);
    } catch (error, stack) {
      // ANY error (not only ApiException): never a silent empty screen.
      _recordConnectionFailure(error, stack);
      if (!loaded) await _useCachedCatalog(deviceId, error);
    } finally {
      if (mounted) setState(() => _loading = false);
      if (!loaded) _scheduleCatalogRetry();
    }
  }

  /// Shift snapshot, hold drafts and queued sales once the catalog is in.
  /// A failure here must not throw the fresh catalog away.
  Future<void> _afterCatalogLoaded(
    M1PosApiClient api,
    M1PosBootstrap bootstrap,
  ) async {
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
      if (mounted) setState(() => _error = posErrorCode(error));
    }
    await _refreshOutboxCounts();
    await _replaySales();
  }

  /// The saved catalog keeps the cashier selling while the desktop is away.
  Future<void> _useCachedCatalog(String deviceId, Object error) async {
    if (_bootstrap != null) return;
    if (error is M1PosApiError && !error.error.desktopUnavailable) return;
    final store = await _localHolds;
    final cached =
        widget.session?.ownerUserId != null && widget.session?.branchId != null
        ? await store.loadBootstrap(
            deviceId: deviceId,
            ownerUserId: widget.session!.ownerUserId!,
            branchId: widget.session!.branchId!,
          )
        : await store.latestBootstrapForDevice(
            deviceId: deviceId,
            branchId: widget.session?.branchId,
          );
    if (cached == null || !mounted) return;
    setState(() {
      _bootstrap = cached.bootstrap;
      _catalogCachedAt = cached.cachedAt;
      _usingCachedCatalog = true;
      _error = null;
    });
    await _restoreDraft();
    await _refreshShift(online: false);
    await _refreshOutboxCounts();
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
          _cartExpanded = false;
          _invalidateSale();
          _cartCount.value = 0;
        });
        unawaited(_persistDraft());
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
          _cartCount.value = 0;
          _cartExpanded = false;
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
          _cartCount.value = _cart.length;
          _cartExpanded = true;
        });
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = posErrorCode(error));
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

  Future<Map<String, Object?>> _salePayload(
    M1PosApiClient api,
    M1PosBootstrap bootstrap,
  ) async {
    _globalId ??= api.newIdempotencyKey();
    _key ??= api.newIdempotencyKey();
    final payment = _payment!.payload(_number(_preview!['total']), online: _online);
    final terminalId = (bootstrap.policy['terminalId'] as num?)?.toInt();
    if (terminalId == null) throw const FormatException('paymentTerminalRequired');
    _invoiceNumber ??= await (await _localHolds).allocateInvoiceNumber(
      branchCode: '${bootstrap.branch['code'] ?? ''}', terminalId: terminalId);
    return {
      ..._preview!,
      'globalId': _globalId,
      'shiftGlobalId': _confirmedShift!.globalId,
      'userId': bootstrap.user['id'],
      'branchId': bootstrap.branch['id'],
      'warehouseId': bootstrap.warehouse['id'],
      if (bootstrap.policy.containsKey('pricesIncludeTax'))
        'pricesIncludeTax': bootstrap.policy['pricesIncludeTax'],
      'invoiceNumber': _invoiceNumber,
      'terminalId': terminalId,
      'invoiceDate': _invoiceDate ??= DateTime.now().toUtc().toIso8601String(),
      ...payment,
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
    final localNumber = sale['invoiceNumber'] as String;
    final receipt = {
      'invoiceNumber': localNumber,
      'date': DateTime.now().toIso8601String(),
      'subtotal': sale['subtotal'],
      'discount': sale['discount'],
      'tax': sale['tax'],
      'total': sale['total'],
      'paid': sale['paid'],
      'paymentMethod': sale['paymentMethod'],
      'paymentParts': sale['paymentParts'],
      'items': sale['items'],
    };
    if (mounted) {
      setState(_afterSale);
      unawaited(_persistDraft());
      _showReceipt(receipt, pending: true);
    }
    await _closePaidHold(api);
    await _refreshOutboxCounts();
  }

  /// The sale is done (accepted or queued): empty cart, fresh state.
  void _afterSale() {
    _cart.clear();
    _cartCount.value = 0;
    _cartExpanded = false;
    _invalidateSale();
  }

  /// A paid held order must not stay active on the desktop: close it with the
  /// reason `paid`. The sale itself is already safe, so a failure only warns.
  Future<void> _closePaidHold(M1PosApiClient api) async {
    final holdId = _editingHoldId;
    final version = _editingVersion;
    if (holdId == null || version == null) return;
    if (mounted) {
      setState(() {
        _editingHoldId = null;
        _editingLockToken = null;
        _editingVersion = null;
        _editingDiscount = 0;
      });
    }
    try {
      await _desktopCall(
        () => api.cancelHold(holdId, version: version, reason: 'paid'),
      );
    } catch (error) {
      debugPrint('Paid hold not closed: $error');
      if (mounted) setState(() => _error = 'hold_close_failed');
    }
  }

  String _formatQuantity(Object? value) {
    final number = _number(value);
    return number == number.roundToDouble()
        ? number.toInt().toString()
        : number.toString();
  }

  ReceiptViewData _receiptData(
    Map<String, Object?> receipt, {
    required bool pending,
  }) {
    final items = (receipt['items'] as List? ?? const [])
        .whereType<Map>()
        .map((raw) => raw.cast<String, Object?>());
    final total = _number(receipt['total']);
    final paid = receipt['paid'] == null ? total : _number(receipt['paid']);
    final method = '${receipt['paymentMethod'] ?? 'cash'}';
    final date = DateTime.tryParse('${receipt['date'] ?? ''}')?.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    final user = _bootstrap?.user ?? const <String, Object?>{};
    final cashier =
        user['fullName'] ?? user['name'] ?? user['username'] ?? user['id'];
    final branch = _bootstrap?.branch ?? const <String, Object?>{};
    return ReceiptViewData(
      invoiceNumber: '${receipt['invoiceNumber'] ?? ''}',
      date: date == null
          ? null
          : '${date.year}-${two(date.month)}-${two(date.day)} '
                '${two(date.hour)}:${two(date.minute)}',
      cashier: cashier == null ? null : '$cashier',
      branch: '${branch['name'] ?? branch['id'] ?? ''}'.isEmpty
          ? null
          : '${branch['name'] ?? branch['id']}',
      lines: [
        for (final item in items)
          ReceiptLine(
            name: _productName((item['productId'] as num).toInt()),
            quantity: _formatQuantity(item['quantity']),
            unitPrice: _formatMoney(item['unitPrice']),
            total: _formatMoney(item['total']),
          ),
      ],
      subtotal: _formatMoney(receipt['subtotal']),
      discount: _formatMoney(receipt['discount'] ?? 0),
      tax: _formatMoney(receipt['tax'] ?? 0),
      total: _formatMoney(total),
      paid: _formatMoney(paid),
      change: _formatMoney((paid - total).clamp(0, double.infinity)),
      paymentMethod: _receiptPayments(receipt, method),
      pendingOnPhone: pending,
    );
  }

  String _receiptPayments(Map<String, Object?> receipt, String method) {
    final t = S.of(context);
    final parts = (receipt['paymentParts'] as List? ?? const []).whereType<Map>();
    if (parts.isEmpty) return S.table.entries.containsKey('pay_$method') ? t('pay_$method') : method;
    return parts.map((part) {
      final reference = '${part['reference'] ?? ''}';
      return '${t('pay_${part['method']}')}: ${_formatMoney(part['amount'])}'
        '${reference.isEmpty ? '' : ' #$reference'}';
    }).join(' | ');
  }

  void _showReceipt(Map<String, Object?> receipt, {required bool pending}) {
    final data = _receiptData(receipt, pending: pending);
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => SaleReceiptPage(data: data, printing: widget.printing),
        ),
      ),
    );
  }

  Future<void> _checkout() async {
    final api = widget.apiOverride ?? widget.session?.posApi;
    final bootstrap = _bootstrap;
    if (api == null || bootstrap == null || _cart.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _errorMessage = null;
    });
    Map<String, Object?>? attemptedSale;
    try {
      // Inside the try: a failing shift check is shown, never swallowed.
      if (!await _ensureOpenShift()) {
        if (mounted) {
          setState(() {
            _error = 'no_open_shift';
            _errorMessage = S.of(context)('saleNeedsShift');
          });
        }
        return;
      }
      if (_preview == null) {
        if (!_online) {
          setState(() {
            _preview = _calculateLocalPreview(bootstrap);
            _localPreview = true;
            _cartExpanded = true;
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
          'discount': _editingDiscount,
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
          _cartExpanded = true;
        });
        return;
      }

      if (!mounted) return;
      _payment ??= await showPosPayment(context, bootstrap: bootstrap,
        total: _number(_preview!['total']), online: _online);
      if (_payment == null) return;
      attemptedSale = await _salePayload(api, bootstrap);
      if (!mounted) return;
      if (!_online) {
        await _queueOfflineSale(api, bootstrap, attemptedSale);
        return;
      }
      final created = await _desktopCall(
        () => withPosApproval(context, api, (proof) => api.createSale(
          attemptedSale!, idempotencyKey: _key!, approvalProof: proof)),
      );
      final serverReceipt = created.fields['receipt'];
      final receipt = serverReceipt is Map
          ? serverReceipt.cast<String, Object?>()
          : <String, Object?>{
              'invoiceNumber': created.invoiceNumber,
              'date': DateTime.now().toIso8601String(),
              ...attemptedSale,
            };
      setState(_afterSale);
      unawaited(_persistDraft());
      _showReceipt(receipt, pending: false);
      await _closePaidHold(api);
    } catch (error) {
      if (_isNetworkFailure(error) && attemptedSale != null &&
          attemptedSale['paymentMethod'] == 'cash') {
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
          // A definite 4xx answer means nothing was written: the next payment
          // starts over (new preview, new keys). Network errors and 5xx keep
          // the key so an identical retry is idempotent.
          final definiteRejection =
              error is M1PosApiError &&
              error.error.status != null &&
              error.error.status! >= 400 &&
              error.error.status! < 500;
          if (totalsMismatch || definiteRejection) _invalidateSale();
          _error = posErrorCode(error);
          _errorMessage = error is FormatException
              ? S.of(context)(error.message)
              : _isNetworkFailure(error) && attemptedSale?['paymentMethod'] != 'cash'
              ? S.of(context)('paymentOnlineRequired')
              : totalsMismatch
              ? S.of(context)('totalsMismatch')
              : error is M1PosApiError && !S.hasError(error.code)
              ? '${S.of(context)('err_rejected')} ${error.error.message ?? error.error.code}'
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
    final catalog = _bootstrap?.catalog;
    if (catalog == null) return const [];
    if (normalizeSearchText(_search.text).isEmpty) return catalog.items;
    return _catalogSearch(catalog).search(_search.text, limit: catalog.items.length);
  }

  /// Scanner "Enter": add the exactly-matched product and clear the field.
  void _submitScan() {
    if (!canHold) return;
    // An exact barcode (scanner burst + Enter) goes straight to the cart and
    // never waits for the suggestion debounce.
    var product = _scannedProduct();
    if (product == null) {
      // Enter on a typed name: take the highlighted suggestion.
      if (_suggestTimer?.isActive ?? _suggestions.isEmpty) _runSuggest();
      if (_suggestions.isNotEmpty) {
        product = _suggestions[_highlight.clamp(0, _suggestions.length - 1)];
      }
    }
    if (product == null) return;
    _addSearched(product);
    _searchFocus.requestFocus();
  }

  /// The one add path for scanned AND picked-from-suggestions products.
  void _addSearched(Map<String, Object?> product) {
    _search.clear();
    _clearSuggestions();
    unawaited(
      _scanQueue.submit(() {
        if (mounted) _addToCart(product);
      }),
    );
  }

  void _clearSuggestions() {
    _suggestTimer?.cancel();
    _suggestions = const [];
    _suggestNoResults = false;
    _highlight = 0;
  }

  /// Debounce keystrokes (~120 ms); an exact barcode needs no suggestions.
  void _onSearchChanged(String _) {
    _suggestTimer?.cancel();
    if (_search.text.trim().isEmpty || _scannedProduct() != null) {
      setState(_clearSuggestions);
      return;
    }
    setState(() {}); // keeps the catalog list filter in sync immediately
    _suggestTimer = Timer(const Duration(milliseconds: 120), () {
      if (mounted) setState(_runSuggest);
    });
  }

  void _runSuggest() {
    _suggestTimer?.cancel();
    final catalog = _bootstrap?.catalog;
    final text = _search.text;
    if (catalog == null || normalizeSearchText(text).runes.length < 2) {
      _suggestions = const [];
      _suggestNoResults = false;
      _highlight = 0;
      return;
    }
    _suggestions = _catalogSearch(catalog).search(text);
    _suggestNoResults = _suggestions.isEmpty;
    _highlight = 0;
  }

  ProductSearchIndex<Map<String, Object?>> _catalogSearch(M1PosCatalogPage catalog) {
    if (!identical(_suggestIndexOf, catalog) || _suggestIndex == null) {
      _suggestIndexOf = catalog;
      _suggestIndex = ProductSearchIndex<Map<String, Object?>>(
        catalog.items, name: (p) => '${p['name'] ?? ''}',
        code: (p) => '${p['code'] ?? ''}', barcodes: _productBarcodes, minQueryLength: 1);
    }
    return _suggestIndex!;
  }

  static Iterable<String> _productBarcodes(Map<String, Object?> p) sync* {
    if (p['barcode'] != null) yield '${p['barcode']}';
    for (final b in p['barcodes'] as List? ?? const []) {
      if (b != null) yield '$b';
    }
    for (final u in p['productUnits'] as List? ?? const []) {
      if (u is Map && u['barcode'] != null) yield '${u['barcode']}';
    }
  }

  KeyEventResult _onSearchKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _suggestions.isEmpty) {
      return KeyEventResult.ignored;
    }
    final down = event.logicalKey == LogicalKeyboardKey.arrowDown;
    final up = event.logicalKey == LogicalKeyboardKey.arrowUp;
    if (!down && !up) return KeyEventResult.ignored;
    setState(() {
      _highlight = (_highlight + (down ? 1 : -1)).clamp(
        0,
        _suggestions.length - 1,
      );
    });
    return KeyEventResult.handled;
  }

  /// Dropdown under the search field: name, price, stock hint and barcode.
  Widget _suggestionsPanel(Tr t) {
    final scheme = Theme.of(context).colorScheme;
    final rows = _suggestNoResults
        ? <Widget>[
            Padding(
              key: const Key('search.noResults'),
              padding: const EdgeInsets.all(PicPosSpacing.md),
              child: Text(t('searchNoResults')),
            ),
          ]
        : <Widget>[
            for (var i = 0; i < _suggestions.length; i++)
              _suggestionRow(t, _suggestions[i], i, scheme),
          ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: PicPosSpacing.lg),
      child: Material(
        key: const Key('search.suggestions'),
        elevation: 6,
        borderRadius: BorderRadius.circular(8),
        color: scheme.surface,
        child: SingleChildScrollView(child: Column(children: rows)),
      ),
    );
  }

  Widget _suggestionRow(
    Tr t,
    Map<String, Object?> p,
    int index,
    ColorScheme scheme,
  ) {
    final stock = p['stock'] ?? p['availableQty'];
    final barcode = '${p['barcode'] ?? p['code'] ?? ''}';
    return InkWell(
      key: ValueKey('suggestion-${p['id']}'),
      onTap: canHold && !_busy ? () => _addSearched(p) : null,
      child: Container(
        color: index == _highlight ? scheme.primaryContainer : null,
        padding: const EdgeInsets.symmetric(
          horizontal: PicPosSpacing.md,
          vertical: PicPosSpacing.sm,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${p['name']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    [
                      if (barcode.isNotEmpty) barcode,
                      if (stock is num) t('searchSuggestionStock', {'qty': '$stock'}),
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Text('${p['salePrice'] ?? ''}'),
          ],
        ),
      ),
    );
  }

  /// The camera scanner's hit: the SAME barcode index and cart path as the
  /// keyboard-wedge scan above.
  ScanOutcome _resolveScan(String raw) {
    final product = _bootstrap?.catalog.findByBarcode(raw);
    if (product == null || !_addToCart(product)) return ScanOutcome.notFound(raw);
    return ScanOutcome.added('${product['name']}');
  }

  Future<void> _openCameraScanner() async {
    if (!canHold) return;
    final feed = widget.scanFeedFactory();
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => ProductScannerPage(
            feed: feed,
            resolve: _resolveScan,
            cartCount: _cartCount,
          ),
        ),
      );
    } finally {
      feed.dispose();
    }
  }

  /// Forget a half-finished payment (preview, keys) after the cart changed.
  void _invalidateSale() {
    _preview = null;
    _localPreview = false;
    _key = null;
    _globalId = null;
    _payment = null;
    _invoiceNumber = null;
    _invoiceDate = null;
  }

  /// Every cart edit gets a fresh idempotency key (a changed cart is a new
  /// sale), updates the summary and mirrors the draft to the local store.
  void _cartChanged() {
    _invalidateSale();
    _error = null;
    _errorMessage = null;
    _cartCount.value = _cart.length;
    if (_cart.isEmpty) _cartExpanded = false;
    unawaited(_persistDraft());
  }

  void _changeQuantity(int id, double quantity) {
    if (_busy || !_cart.containsKey(id)) return;
    setState(() {
      if (quantity <= 0 || !quantity.isFinite) {
        _cart.remove(id);
      } else {
        final line = _cart[id]!;
        final oldQuantity = _number(line['quantity']);
        final perUnit = oldQuantity > 0
            ? _number(line['quantityInBase']) / oldQuantity
            : 1.0;
        _cart[id] = {
          ...line,
          'quantity': quantity,
          'quantityInBase': perUnit * quantity,
        };
      }
      _cartChanged();
    });
  }

  Future<void> _clearCart() async {
    final t = S.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('clearCart')),
        content: Text(t('clearCartConfirm')),
        actions: [
          TextButton(
            key: const Key('cart.clearCancel'),
            onPressed: () => Navigator.pop(context),
            child: Text(t('cancel')),
          ),
          FilledButton(
            key: const Key('cart.clearConfirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('clearCart')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy) return;
    setState(() {
      _cart.clear();
      _cartChanged();
    });
  }

  /// Adds one unit. Returns false when the cart cannot change right now.
  bool _addToCart(Map<String, Object?> p) {
    if (_busy) return false;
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
          : {
              ...old,
              'quantity': _number(old['quantity']) + 1,
              'quantityInBase': _number(old['quantityInBase']) + 1,
            };
      _cartChanged();
    });
    return true;
  }
  Widget _catalogBody(Tr t, List<Map<String, Object?>> products, bool hasSession) {
    if (!hasSession) {
      return EmptyState(
        icon: Icons.grid_view_outlined,
        title: t('items'),
        message: t('itemsMsg'),
      );
    }
    if (_bootstrap == null) {
      final failure = _loadFailure;
      return failure == null
          ? const SaleLoadingView()
          : SaleErrorView(
              reason: _loadFailureText(t, failure),
              retrying: _loading,
              onRetry: _syncNow,
            );
    }
    if (products.isEmpty) {
      return EmptyState(
        icon: Icons.grid_view_outlined,
        title: t('items'),
        message: t('itemsEmpty'),
      );
    }
    return RefreshIndicator(
      onRefresh: _syncNow,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          for (final p in products)
            ListTile(
              key: ValueKey('product-${p['id']}'),
              title: Text('${p['name']}'),
              subtitle: Text('${p['code']} · ${p['salePrice']}'),
              trailing: IconButton(
                icon: const Icon(Icons.add_shopping_cart),
                onPressed: canHold && !_busy ? () => _addToCart(p) : null,
              ),
            ),
        ],
      ),
    );
  }

  Widget _catalogColumn(Tr t, List<Map<String, Object?>> products, bool hasSession) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(PicPosSpacing.lg),
          child: TextField(
            controller: _search,
            focusNode: _searchFocus,
            onChanged: _onSearchChanged,
            onSubmitted: (_) => _submitScan(),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: t('scanOrSearch'),
              suffixIcon: IconButton(
                key: const Key('sale.scanCamera'),
                tooltip: t('scanCameraTooltip'),
                onPressed: canHold ? _openCameraScanner : null,
                icon: const Icon(Icons.photo_camera_outlined),
              ),
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => Stack(
              children: [
                Positioned.fill(child: _catalogBody(t, products, hasSession)),
                if (_suggestions.isNotEmpty || _suggestNoResults)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: box.maxHeight),
                      child: _suggestionsPanel(t),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Cart lines plus the preview totals.
  Widget _cartLines(Tr t) {
    final emphasis = Theme.of(context).textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.bold,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_cart.isEmpty)
          Text(t('cartEmpty'))
        else
          for (final v in _cart.values)
            SaleCartLine(
              key: ValueKey('cart-${v['productId']}'),
              name: _productName(v['productId'] as int),
              line: v,
              enabled: !_busy,
              onQuantity: (quantity) =>
                  _changeQuantity(v['productId'] as int, quantity),
            ),
        if (_preview != null && _localPreview)
          Padding(
            padding: const EdgeInsets.all(PicPosSpacing.xs),
            child: Text(t('localPreviewLabel')),
          ),
        if (_preview != null)
          for (final k in ['subtotal', 'tax', 'total'])
            ListTile(
              dense: true,
              title: Text(t(k), style: k == 'total' ? emphasis : null),
              trailing: Text(
                _formatMoney(_preview![k]),
                style: k == 'total' ? emphasis : null,
              ),
            ),
      ],
    );
  }

  /// Messages and the hold / preview / pay buttons.
  Widget _cartFooter(Tr t, bool hasSession) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_bootstrap != null && _confirmedShift == null) ...[
          Text(t('saleNeedsShift')),
          if (widget.onOpenShift != null)
            TextButton(
              onPressed: widget.onOpenShift,
              child: Text(t('openShiftTab')),
            ),
        ],
        if (canHold && _cashSafe == null)
          Text(t('cashSafeUnavailable'), key: const Key('sale.noCashSafe')),
        if (_holdStatus == 'pending') Text(t('pendingNotSynced')),
        if (_holdStatus == 'synced') Text(t('holdAccepted')),
        if (_error != null) _errorText(t),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: canHold && _cart.isNotEmpty && !_busy ? _saveHold : null,
                child: Text(
                  t(_editingHoldId == null ? 'holdCart' : 'saveHoldChanges'),
                ),
              ),
            ),
            const SizedBox(width: PicPosSpacing.sm),
            Expanded(
              child: FilledButton(
                onPressed: canSell && _cart.isNotEmpty && !_busy ? _checkout : null,
                child: Text(
                  _busy
                      ? '…'
                      : _preview == null && _editingHoldId == null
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
        ),
      ],
    );
  }

  Widget _errorText(Tr t) => Padding(
    padding: const EdgeInsets.symmetric(vertical: PicPosSpacing.xs),
    child: Text(
      _errorMessage?.isNotEmpty == true
          ? _errorMessage!
          : S.errorText(context, _error!),
      key: const Key('sale.error.text'),
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );

  /// «٣ أصناف — الإجمالي …»: opens/closes the cart on the phone.
  Widget _summaryBar(Tr t) {
    final total = _preview != null
        ? _preview!['total']
        : _calculateLocalPreview(_bootstrap!)['total'];
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: InkWell(
        key: const Key('cart.summary'),
        onTap: () => setState(() => _cartExpanded = !_cartExpanded),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: PicPosSpacing.md,
            vertical: PicPosSpacing.xs,
          ),
          child: Row(
            children: [
              const Icon(Icons.shopping_cart_outlined),
              const SizedBox(width: PicPosSpacing.sm),
              Expanded(
                child: Text(
                  t('cartSummary', {
                    'count': '${_cart.length}',
                    'total': _formatMoney(total),
                  }),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                key: const Key('cart.clear'),
                tooltip: t('clearCart'),
                onPressed: _busy ? null : _clearCart,
                icon: const Icon(Icons.delete_sweep_outlined),
              ),
              Icon(
                _cartExpanded ? Icons.expand_more : Icons.expand_less,
                semanticLabel: t(_cartExpanded ? 'hideCart' : 'showCart'),
              ),
            ],
          ),
        ),
      ),
    );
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
    final items = _catalogColumn(t, products, hasSession);
    final connecting =
        _tracker.lastSuccess == null && _tracker.consecutiveFailures == 0;
    final cart = PicPosBlock(
      title: t('cart'),
      actions: [
        if (_cart.isNotEmpty)
          IconButton(
            key: const Key('cart.clear'),
            tooltip: t('clearCart'),
            onPressed: _busy ? null : _clearCart,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [_cartLines(t), _cartFooter(t, hasSession)],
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
              label: !hasSession
                  ? t('previewStatus')
                  : connecting
                  ? t('connectingStatus')
                  : t(_online ? 'onlineStatus' : 'offlineStatus'),
              tone: !hasSession
                  ? PicPosTone.warning
                  : connecting
                  ? PicPosTone.neutral
                  : (_online ? PicPosTone.success : PicPosTone.warning),
              icon: !hasSession
                  ? Icons.visibility_outlined
                  : connecting
                  ? Icons.sync
                  : (_online
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_off_outlined),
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
        if (hasSession)
          ConnectionStatusLine(
            lastSuccess: _tracker.lastSuccess,
            failureReasonKey: _tracker.consecutiveFailures > 0
                ? connectionFailureKey(_tracker.lastFailure!)
                : null,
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
            builder: (context, c) {
              if (c.maxWidth >= PicPosBreakpoints.expanded) {
                return Row(
                  children: [
                    Expanded(child: items),
                    SizedBox(
                      width: 380,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: SingleChildScrollView(child: cart),
                      ),
                    ),
                  ],
                );
              }
              // Phone: the catalog and the search field never go away; the
              // cart is a summary bar that expands in place.
              return Column(
                children: [
                  Expanded(child: items),
                  if (_cart.isNotEmpty && _bootstrap != null) ...[
                    _summaryBar(t),
                    if (_cartExpanded)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: c.maxHeight * 0.45),
                        child: SingleChildScrollView(child: _cartLines(t)),
                      ),
                    Padding(
                      padding: const EdgeInsets.all(PicPosSpacing.sm),
                      child: _cartFooter(t, hasSession),
                    ),
                  ] else if (_error != null && _bootstrap != null)
                    Padding(
                      padding: const EdgeInsets.all(PicPosSpacing.sm),
                      child: _errorText(t),
                    ),
                ],
              );
            },
          ),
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
