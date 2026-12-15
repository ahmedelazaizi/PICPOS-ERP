import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import '../store/wh_item_catalog.dart';

/// Builds the client of the paired desktop. Production: a transport pinned to
/// the certificate fingerprint from the pairing payload (lan_pinning.dart).
typedef WhClientFactory = WarehouseLanClient Function(Uri baseUri, String fingerprint, ApiCredentials credentials);

/// Domain refusals of the warehouse documents (server `error` codes) that have
/// their own message in `S.table` (`err_<code>`); a structural test keeps the
/// two lists equal.
const kDomainCodes = <String>{
  'idempotency_conflict', 'stale', 'invalid_transition', 'stock_changed', 'batch_expired', 'over_receipt',
  'po_not_receivable', 'po_not_found', 'product_not_in_order', 'batch_required', 'invalid_condition',
  'invalid_quantity', 'bins_disabled', 'location_not_found', 'warehouse_forbidden', 'doc_not_found',
  'doc_mismatch', 'not_owner', 'empty_document', 'self_approval', 'staged_transfers_disabled', 'same_warehouse',
  'warehouse_not_found', 'product_not_found', 'reason_required', 'count_not_open', 'incomplete_count',
  'recount_required', 'already_finalized', 'count_not_submitted', 'task_not_found', 'nothing_to_post',
  'accounts_not_mapped', 'no_barcode', 'item_not_found', 'period_closed', 'duplicate_document', 'busy',
  'dead_letter', 'dependency_rejected', 'approval_mismatch', 'approval_stale', 'approval_expired', 'approval_already_used',
  'approval_not_document_bound', 'approver_not_authorised', 'invalid_credentials',
  // WH-014 overlapping counts, and the host's request-level refusals.
  'overlapping_count_task', 'stale_overlap_count', 'idempotency_key_required', 'bad_request', 'internal',
  'not_ready', 'locked_out', 'password_change_required', 'query_too_short', 'host_unreachable',
  'mirror_console_denied', 'warehouse_scope', 'branch_access_denied',
  // LITE-3e: 403 from the host's edition gate (Lite); not a permission problem.
  'edition_not_enabled',
  // Storage locations (v200).
  'location_mismatch', 'insufficient_stock', 'location_stock_insufficient',
  // T3: purchase invoice from the phone.
  'supplier_not_found', 'safe_not_found', 'safe_required', 'invalid_payment_type', 'invalid_discount',
  'totals_mismatch', 'cost_edit_forbidden', 'po_supplier_mismatch', 'po_over_invoiced', 'po_already_converted', 'po_cancelled', 'po_has_receipts',
};

/// Stable code of an error, for `S.errorText`.
String errorCode(Object e) {
  if (e is PairingFormatError) return e.code;
  // A connection code that could not be read or verified: stable reason only.
  if (e is ConnectionCodeException) return e.reason;
  if (e is FormatException) return e.message.isEmpty ? 'incomplete' : e.message;
  if (e is UrlPolicyException) return 'not_https';
  if (e is ApiError) {
    if (kDomainCodes.contains(e.code)) return e.code;
    return switch (e.kind) {
      ApiErrorKind.network => 'network',
      ApiErrorKind.unauthorized => 'unauthorized',
      ApiErrorKind.deviceRevoked => 'device_revoked',
      ApiErrorKind.forbidden => e.code == 'device_scope' ? 'device_scope' : 'permission_denied',
      ApiErrorKind.rateLimited => 'rate_limited',
      ApiErrorKind.unavailable => 'unavailable',
      ApiErrorKind.rejected => 'rejected',
      _ => 'unknown',
    };
  }
  return 'unknown';
}

/// Why the phone is back on the pairing screen: the office unpaired it.
/// URG-1: unsent operations are KEPT on the phone, never discarded; the
/// pairing screen shows how many are kept ([retainedOperations]).
class UnpairNotice {
  const UnpairNotice({required this.retainedOperations});
  final int retainedOperations;
}

/// A pairing refusal decided locally (expired, wrong kind, no TLS).
class PairingFormatError implements Exception {
  const PairingFormatError(this.code);
  final String code;
  @override
  String toString() => 'PairingFormatError($code)';
}

/// State of this phone: pairing, the signed-in user and the scope the
/// desktop granted. Secrets live in the Android Keystore ([SecretStore]).
/// Nothing is cached about the user's permissions: [info] always comes from
/// the desktop, so a changed role or a deactivated account takes effect on the
/// next refresh.
class WhSession extends ChangeNotifier {
  WhSession(this.secrets, {WhClientFactory? clientFactory, this.onWipe, DateTime Function()? now, WhItemCatalog? catalog})
      : catalog = catalog ?? WhItemCatalog(MemoryLocalStore()),
        _factory = clientFactory ?? _pinnedClient,
        _now = now ?? DateTime.now;

  final SecretStore secrets;
  final WhItemCatalog catalog;
  final WhClientFactory _factory;
  final Future<void> Function()? onWipe;
  final DateTime Function() _now;

  static const _kUrl = 'wh.url';
  static const _kFp = 'wh.fingerprint';
  static const _kDeviceId = 'wh.deviceId';
  static const _kDeviceToken = 'wh.deviceToken';
  static const _kBranch = 'wh.branchId';
  static const _kSession = 'wh.sessionToken';
  static const _kPin = 'wh.localPinVerifier';

  /// Survives every wipe: JSON list, one item per explicit decision to discard
  /// unsent operations (when, how many). Never cleared by [wipe].
  static const _kDiscardLog = 'wh.discardLog';
  WarehouseLanClient? client;
  Uri? serverUrl;
  int? branchId;
  WhSessionInfo? info;
  bool restored = false;
  bool? _hasPin;

  bool get paired => client != null;
  bool get loggedIn => paired && (client!.credentials.sessionToken ?? '').isNotEmpty;

  static WarehouseLanClient _pinnedClient(Uri baseUri, String fingerprint, ApiCredentials credentials) {
    return WarehouseLanClient(
      transport: HttpApiTransport(
        kind: TransportKind.lan,
        baseUri: baseUri,
        // Release: https only. Debug may talk to the dev LAN, but a pinned
        // https host is still the normal case (the payload always has a pin).
        policy: kReleaseMode ? UrlPolicy.release : UrlPolicy.development,
        client: createPinnedLanClient(fingerprint),
      ),
      headers: const ApiHeaderBuilder(appVersion: '0.1.0+1'),
      credentials: credentials,
    );
  }

  Future<void> restore() async {
    await catalog.restore();
    final url = await secrets.read(_kUrl);
    final fp = await secrets.read(_kFp);
    final id = await secrets.read(_kDeviceId);
    final token = await secrets.read(_kDeviceToken);
    if (url != null && fp != null && id != null && token != null) {
      serverUrl = Uri.parse(url);
      branchId = int.tryParse(await secrets.read(_kBranch) ?? '');
      client = _factory(
        serverUrl!,
        fp,
        ApiCredentials(deviceId: id, deviceToken: token, sessionToken: await secrets.read(_kSession)),
      );
    }
    _hasPin = await _storedPin();
    // An unpaired phone that still holds unsent operations keeps telling the
    // user so after every restart (URG-1).
    retainedUnsent = paired ? 0 : await unsentNow();
    restored = true;
    notifyListeners();
  }

  /// Pairs with the desktop from a scanned/typed payload. Refuses an expired
  /// payload, a payload for another kind of device and a host without TLS.
  /// Nothing is saved unless the desktop accepted the one-time code.
  Future<void> pair(PairingPayload payload) async {
    if (payload.kind != PairingKind.warehouse) throw const PairingFormatError('wrong_kind');
    if (payload.isExpired(_now())) throw const PairingFormatError('expired');
    final api = _factory(payload.url, payload.fingerprint, const ApiCredentials());
    final probe = await api.info();
    if (!probe.tls) throw const PairingFormatError('no_tls');
    final random = Random.secure();
    final id = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final result = await api.pair(code: payload.code, deviceId: id, deviceName: 'PicPos Warehouse');
    await secrets.write(_kUrl, payload.url.toString());
    await secrets.write(_kFp, payload.fingerprint);
    await secrets.write(_kDeviceId, result.deviceId);
    await secrets.write(_kDeviceToken, result.deviceToken);
    await secrets.write(_kBranch, '${result.branchId}');
    serverUrl = payload.url;
    branchId = result.branchId;
    client = api;
    unpairNotice = null;
    retainedUnsent = 0;
    notifyListeners();
  }

  /// Signs in and loads the scope. A user without Warehouse access is signed
  /// straight out again (no half-signed-in state).
  Future<void> login(String username, String password) async {
    final api = client!;
    try {
      await api.login(username: username.trim(), password: password);
      info = await api.session();
      await secrets.write(_kSession, api.credentials.sessionToken!);
      notifyListeners();
    } on Object catch (e) {
      await _afterFailure(e, signOutOnError: true);
      rethrow;
    }
  }

  /// Re-reads the scope from the desktop. Offline keeps the previous [info].
  Future<void> refresh() async {
    if (!loggedIn) return;
    try {
      info = await client!.session();
      notifyListeners();
    } on Object catch (e) {
      await _afterFailure(e, signOutOnError: false);
      rethrow;
    }
  }

  /// Set when the office unpaired this phone (revoked): the pairing screen
  /// says so and how many unsent operations stay on the phone (W5.4b, URG-1).
  /// A local unpair the user asked for himself leaves it null.
  UnpairNotice? unpairNotice;

  /// Counts the operations the office has not accepted (see
  /// WhLocalStore.unsentCount); wired at start-up and by the outbox.
  Future<int> Function()? unsentCount;

  /// Unsent operations kept on an unpaired phone: the pairing screen shows a
  /// permanent alert while this is above zero.
  int retainedUnsent = 0;

  Future<int> unsentNow() async => await unsentCount?.call() ?? 0;

  /// The office revoked this device: the credentials are wiped but unsent
  /// operations are KEPT (a revocation never deletes them); the notice and the
  /// permanent alert tell the user how many.
  Future<void> handleRevoked() async {
    final kept = await unsentNow();
    unpairNotice = UnpairNotice(retainedOperations: kept);
    await wipe();
  }

  Future<void> _afterFailure(Object e, {required bool signOutOnError}) async {
    if (WarehouseLanClient.isRevoked(e)) {
      await handleRevoked();
    } else if (signOutOnError ||
        (e is ApiError && (e.kind == ApiErrorKind.unauthorized || e.kind == ApiErrorKind.forbidden))) {
      await signOut();
    }
  }

  Future<void> signOut() async {
    client?.signOut();
    info = null;
    await secrets.delete(_kSession);
    notifyListeners();
  }

  /// Manual "unpair and wipe": refused while operations are unsent. Returns how
  /// many block it (0 = unpaired and wiped); nothing is deleted when > 0.
  Future<int> tryUnpair() async {
    final unsent = await unsentNow();
    if (unsent > 0) return unsent;
    await wipe();
    return 0;
  }

  /// Local wipe: credentials, PIN, cached data. Unsent operations are never
  /// dropped: while any exist the local store (and its outbox) stays intact.
  Future<void> wipe() => _wipe(clearStore: false);

  /// The ONLY path that destroys unsent operations: an explicit user decision,
  /// logged first (time + count) in the secret store, which wipes never touch.
  Future<void> discardUnsentByDecision() async {
    final n = await unsentNow();
    final log = jsonDecode(await secrets.read(_kDiscardLog) ?? '[]') as List;
    log.add({'at': _now().toIso8601String(), 'unsent': n, 'decision': 'explicit'});
    await secrets.write(_kDiscardLog, jsonEncode(log));
    await _wipe(clearStore: true);
  }

  Future<void> _wipe({required bool clearStore}) async {
    final unsent = clearStore ? 0 : await unsentNow();
    for (final k in [_kUrl, _kFp, _kDeviceId, _kDeviceToken, _kBranch, _kSession, _kPin]) {
      await secrets.delete(k);
    }
    await catalog.clear();
    if (unsent == 0) await onWipe?.call();
    retainedUnsent = unsent;
    if (clearStore) unpairNotice = null;
    client = null;
    serverUrl = null;
    branchId = null;
    info = null;
    _hasPin = false;
    notifyListeners();
  }

  // ---- local PIN (same scheme as mobile_admin's app lock) ----

  Future<bool> _storedPin() async => (await secrets.read(_kPin) ?? '').startsWith('pbkdf2\$');
  bool get localPinConfigured => _hasPin == true;

  Future<bool> hasLocalPin() async => _hasPin = await _storedPin();

  String? _normalizePin(String pin) {
    final n = normalizeCredential(pin);
    return RegExp(r'^\d{4,6}$').hasMatch(n) ? n : null;
  }

  Future<void> setLocalPin(String pin) async {
    final n = _normalizePin(pin);
    if (n == null) throw const FormatException('invalid_app_pin');
    await secrets.write(_kPin, await hashMobilePassword(n));
    _hasPin = true;
    notifyListeners();
  }

  Future<bool> verifyLocalPin(String pin) async {
    final n = _normalizePin(pin);
    final stored = await secrets.read(_kPin);
    if (n == null || stored == null) return false;
    return verifyMobilePassword(n, stored);
  }
}
