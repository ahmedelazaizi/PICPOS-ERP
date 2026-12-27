import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import '../store/pos_holds_store.dart';

/// Builds the client of the paired desktop. Production: a transport pinned to
/// the certificate fingerprint of the pairing payload (lan_pinning.dart).
typedef PosClientFactory =
    DeviceLanClient Function(
      Uri baseUri,
      String fingerprint,
      ApiCredentials credentials,
    );
typedef PosHoldsStoreFactory =
    Future<PosHoldsStore> Function(SecretStore secrets);

/// A pairing refusal decided locally (expired, wrong kind, no TLS, bad code).
class PosPairingError implements Exception {
  const PosPairingError(this.code);
  final String code;
  @override
  String toString() => 'PosPairingError($code)';
}

/// Stable code of an error, for `S.errorText`.
String posErrorCode(Object e) {
  if (e is PosPairingError) return e.code;
  // A connection code that could not be read or verified: stable reason only.
  if (e is ConnectionCodeException) return e.reason;
  if (e is M1PosApiError) return e.code.toLowerCase();
  if (e is FormatException) return e.message.isEmpty ? 'incomplete' : e.message;
  if (e is UrlPolicyException) return 'not_https';
  if (e is ApiError) {
    if (const {
      'pos_access_denied',
      'branch_access_denied',
      'invalid_credentials',
      'locked_out',
      'password_change_required',
      // 403 from the host's edition gate (Lite): not a permission problem.
      'edition_not_enabled',
    }.contains(e.code)) {
      return e.code;
    }
    return switch (e.kind) {
      ApiErrorKind.network => 'network',
      ApiErrorKind.unauthorized => 'unauthorized',
      ApiErrorKind.deviceRevoked => 'device_revoked',
      ApiErrorKind.forbidden =>
        e.code == 'device_scope' ? 'device_scope' : 'permission_denied',
      ApiErrorKind.rateLimited => 'rate_limited',
      ApiErrorKind.unavailable => 'unavailable',
      ApiErrorKind.rejected => 'rejected',
      _ => 'unknown',
    };
  }
  return 'unknown';
}

/// Why the tablet is back on the pairing screen: the office unpaired it.
class PosUnpairNotice {
  const PosUnpairNotice();
}

/// State of this Cashier tablet: the pairing with the desktop (kind `pos`,
/// branch bound by the code, pinned to the certificate fingerprint, a
/// per-device token) and the signed-in cashier. Secrets live in the Android
/// Keystore ([SecretStore]). Nothing about the user's role is cached: the
/// desktop decides at every sign-in (branch + point-of-sale access).
class PosSession extends ChangeNotifier {
  PosSession(
    this.secrets, {
    PosClientFactory? clientFactory,
    PosHoldsStoreFactory? holdsStoreFactory,
    this.onWipe,
    DateTime Function()? now,
  }) : _factory = clientFactory ?? _pinnedClient,
       _holdsStoreFactory = holdsStoreFactory ?? PosHoldsStore.open,
       _now = now ?? DateTime.now;

  final SecretStore secrets;
  final PosClientFactory _factory;
  final PosHoldsStoreFactory _holdsStoreFactory;
  final Future<void> Function()? onWipe;
  final DateTime Function() _now;

  static const kind = 'pos';
  static const _kUrl = 'pos.url';
  static const _kFp = 'pos.fingerprint';
  static const _kDeviceId = 'pos.deviceId';
  static const _kDeviceToken = 'pos.deviceToken';
  static const _kBranch = 'pos.branchId';
  static const _kTerminal = 'pos.terminalCode';
  static const _kSession = 'pos.sessionToken';
  static const _kUser = 'pos.username';
  static const _kUserId = 'pos.ownerUserId';
  static const _allKeys = [
    _kUrl,
    _kFp,
    _kDeviceId,
    _kDeviceToken,
    _kBranch,
    _kTerminal,
    _kSession,
    _kUser,
    _kUserId,
  ];

  DeviceLanClient? client;
  M1PosApiClient? _posApi;
  Future<PosHoldsStore>? _holdsStore;
  Future<PosHoldsStore> get holdsStore =>
      _holdsStore ??= _holdsStoreFactory(secrets);
  M1PosApiClient? get posApi => loggedIn ? _posApi : null;

  /// Restaurant tables of the paired desktop; null while signed out. Online
  /// only: the phone stores nothing of them.
  M1TablesClient? get tablesApi => loggedIn
      ? M1TablesClient(
          transport: client!.transport,
          headers: client!.headers,
          credentials: client!.credentials,
        )
      : null;

  Future<void> rememberHoldOwner(int userId, int pairedBranchId) async {
    if (branchId != pairedBranchId) {
      throw StateError('M1 bootstrap branch does not match the paired branch');
    }
    ownerUserId = userId;
    await secrets.write(_kUserId, '$userId');
  }

  M1PosApiClient _makePosApi(DeviceLanClient source) => M1PosApiClient(
    transport: source.transport,
    headers: source.headers,
    credentials: source.credentials,
  );
  Uri? serverUrl;
  int? branchId;
  int? ownerUserId;
  String? terminalCode;
  String? username;
  bool restored = false;
  PosUnpairNotice? unpairNotice;

  bool get paired => client != null;
  bool get loggedIn =>
      paired && (client!.credentials.sessionToken ?? '').isNotEmpty;

  static DeviceLanClient _pinnedClient(
    Uri baseUri,
    String fingerprint,
    ApiCredentials credentials,
  ) {
    return DeviceLanClient(
      kind: kind,
      transport: HttpApiTransport(
        kind: TransportKind.lan,
        baseUri: baseUri,
        // Release: https only. Debug may talk to the dev LAN.
        policy: kReleaseMode ? UrlPolicy.release : UrlPolicy.development,
        client: createPinnedLanClient(fingerprint),
      ),
      headers: const ApiHeaderBuilder(appVersion: '0.1.0+1'),
      credentials: credentials,
    );
  }

  Future<void> restore() async {
    final url = await secrets.read(_kUrl);
    final fp = await secrets.read(_kFp);
    final id = await secrets.read(_kDeviceId);
    final token = await secrets.read(_kDeviceToken);
    if (url != null && fp != null && id != null && token != null) {
      serverUrl = Uri.parse(url);
      branchId = int.tryParse(await secrets.read(_kBranch) ?? '');
      ownerUserId = int.tryParse(await secrets.read(_kUserId) ?? '');
      terminalCode = await secrets.read(_kTerminal);
      username = await secrets.read(_kUser);
      client = _factory(
        serverUrl!,
        fp,
        ApiCredentials(
          deviceId: id,
          deviceToken: token,
          sessionToken: await secrets.read(_kSession),
        ),
      );
      if (loggedIn) _posApi = _makePosApi(client!);
    }
    restored = true;
    notifyListeners();
  }

  /// Pairs with the desktop from a scanned/typed payload. Refuses an expired
  /// payload, a payload for another kind of device and a host without TLS.
  /// Nothing is saved unless the desktop accepted the one-time code AND bound
  /// the tablet to a branch.
  Future<void> pair(PairingPayload payload) async {
    if (payload.kind != PairingKind.pos) {
      throw const PosPairingError('wrong_kind');
    }
    if (payload.isExpired(_now())) throw const PosPairingError('expired');
    final api = _factory(
      payload.url,
      payload.fingerprint,
      const ApiCredentials(),
    );
    final probe = await api.info();
    if (!probe.tls) throw const PosPairingError('no_tls');
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final DevicePairingResult result;
    try {
      result = await api.pair(
        code: payload.code,
        deviceId: id,
        deviceName: 'PicPos Cashier',
      );
    } on ApiError catch (e) {
      // 401 on /api/pair = unknown / used / expired code or a code for another kind.
      if (e.kind == ApiErrorKind.unauthorized) {
        throw const PosPairingError('invalid_code');
      }
      rethrow;
    }
    await secrets.write(_kUrl, payload.url.toString());
    await secrets.write(_kFp, payload.fingerprint);
    await secrets.write(_kDeviceId, result.deviceId);
    await secrets.write(_kDeviceToken, result.deviceToken);
    await secrets.write(_kBranch, '${result.branchId}');
    if (result.terminalCode != null) {
      await secrets.write(_kTerminal, result.terminalCode!);
    }
    serverUrl = payload.url;
    branchId = result.branchId;
    terminalCode = result.terminalCode;
    client = api;
    _posApi = null;
    unpairNotice = null;
    notifyListeners();
  }

  /// Signs the cashier in. The desktop refuses a user outside this branch or
  /// without point-of-sale access (`branch_access_denied`, `pos_access_denied`)
  /// and the tablet stays signed out (no half-signed-in state).
  Future<void> login(String name, String password) async {
    final api = client!;
    try {
      await api.login(username: name.trim(), password: password);
      ownerUserId = null;
      await secrets.delete(_kUserId);
      username = name.trim();
      sessionExpired = false;
      await secrets.write(_kSession, api.credentials.sessionToken!);
      await secrets.write(_kUser, username!);
      _posApi = _makePosApi(api);
      notifyListeners();
    } on Object catch (e) {
      await _afterFailure(e);
      rethrow;
    }
  }

  /// Asks the desktop whether this tablet is still paired (an authenticated
  /// call: a revoked device gets `401 device_revoked` and is wiped). Offline
  /// and every other answer leave the pairing as it is.
  Future<void> verifyStillPaired() async {
    final api = client;
    if (api == null) return;
    try {
      await api.probe('/api/branches');
    } on Object catch (e) {
      if (DeviceLanClient.isRevoked(e)) await handleRevoked();
    }
  }

  /// The office revoked this device: wipe and leave the notice for the
  /// pairing screen.
  Future<void> handleRevoked() async {
    await wipe();
    unpairNotice = const PosUnpairNotice();
    notifyListeners();
  }

  /// The cashier's user session lapsed (about 12 h): ask for the sign-in
  /// again. The pairing (device token, URL, fingerprint) is never touched.
  bool sessionExpired = false;

  /// Applies what a failed call to the desktop means for the stored pairing:
  /// ONLY `401 device_revoked` unpairs; a user-session `401` returns to the
  /// cashier sign-in; every other answer (403 server restarting / invalid
  /// token, 429, 5xx, socket errors, timeouts) leaves everything as it is.
  Future<void> handleCallFailure(Object e) async {
    final error = e is M1PosApiError ? e.error : e;
    if (error is! ApiError) return;
    if (error.unpairsDevice) {
      await handleRevoked();
    } else if (error.kind == ApiErrorKind.unauthorized && loggedIn) {
      sessionExpired = true;
      await signOut();
    }
  }

  Future<void> _afterFailure(Object e) async {
    if (DeviceLanClient.isRevoked(e)) {
      await handleRevoked();
    } else {
      await signOut();
    }
  }

  Future<void> signOut() async {
    client?.signOut();
    _posApi = null;
    username = null;
    ownerUserId = null;
    await secrets.delete(_kUserId);
    await secrets.delete(_kSession);
    await secrets.delete(_kUser);
    notifyListeners();
  }

  /// The cashier's manual unpair is best-effort when the office is offline.
  Future<void> unpair() async {
    try {
      await client?.selfRevoke().timeout(const Duration(seconds: 5));
    } catch (_) {
      // Local unpair must remain possible whatever the network error is
      // (office unreachable, a stalled connection, a malformed answer).
    }
    await wipe();
  }

  /// Local wipe: credentials, pinned fingerprint and cached data.
  Future<void> wipe() async {
    final holdsStore = await (_holdsStore ??= _holdsStoreFactory(secrets));
    await holdsStore.clear();
    for (final k in _allKeys) {
      await secrets.delete(k);
    }
    await onWipe?.call();
    client = null;
    serverUrl = null;
    branchId = null;
    ownerUserId = null;
    terminalCode = null;
    username = null;
    notifyListeners();
  }
}
