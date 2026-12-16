import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';

import 'notifications/notification_center.dart';
import 'security/command_pin_window.dart';
import 'security/pin_attempt_guard.dart';
import 'security/pin_policy.dart';

export 'security/pin_attempt_guard.dart' show PinCheckResult, PinOutcome;

/// Credentials and the pinned key are stored in the Android Keystore.
final adminSessionProvider = Provider<AdminSession>(
  (ref) => AdminSession(KeystoreSecretStore()),
);

/// What one silent sign-in attempt came to; see [AdminSession.silentRelogin].
enum SilentSignInResult { none, signedIn, deferred, ended, revoked }

class AdminSession extends ChangeNotifier {
  AdminSession(
    this.secrets, {
    CloudManageClient Function(Uri, ApiCredentials)? clientFactory,
    DateTime Function()? now,
  }) : _clientFactory = clientFactory,
       _now = now ?? DateTime.now {
    commandPinWindow = CommandPinWindow(_now);
    recentLogin = CommandPinWindow(_now, duration: kRecentLoginWindow);
    _attempts = PinAttemptGuard(secrets, _now);
  }
  final SecretStore secrets;
  final DateTime Function() _now;
  late final PinAttemptGuard _attempts;

  /// Notifications derived on this phone (never pushed); wiped with the device.
  late final NotificationCenter notifications = NotificationCenter(
    secrets,
    now: _now,
  );

  /// Open for 5 minutes after a correct PIN; commands need it open.
  late final CommandPinWindow commandPinWindow;

  /// Open for [kRecentLoginWindow] after the mobile password was just proven
  /// to the cloud (sign-in, or a password-confirmed PIN change). In memory
  /// only: a restart, sign-out, session loss or wipe closes it (D29).
  late final CommandPinWindow recentLogin;
  final CloudManageClient Function(Uri, ApiCredentials)? _clientFactory;
  CloudManageClient? client;
  PayloadVerifier? verifier;
  VerifiedSnapshots? snapshots;
  String? username;
  String? displayName;
  List<String> permissions = const [];
  Uri? serverUrl;
  static const localPinKey = 'admin.localPinVerifier';

  /// Seed of this device's Ed25519 key (S3): generated at pairing, kept only
  /// in the Keystore, wiped with the device. It signs commands (S5); only its
  /// public key ever leaves the phone.
  static const deviceSeedKey = 'admin.deviceSigningSeed';

  /// The office's activation code (the canonical 16 symbols), kept only in
  /// the Keystore: it is this phone's mobile password, handed over by the QR
  /// (or typed into «رمز التفعيل»), never a password the user made up. It is
  /// read only by the silent sign-in and removed by every wipe.
  static const activationSecretKey = 'admin.activationSecret';

  bool _hasActivation = false;
  bool _activationEnded = false;
  bool _silentTried = false;
  Future<SilentSignInResult>? _silentRun;

  bool? _localPinConfigured;

  /// Fingerprint of this device's public key, as the desktop shows it for a
  /// manual pairing; null for a device paired before device keys existed.
  String? deviceFingerprint;

  bool get paired => client != null;
  bool get loggedIn => client?.credentials.sessionToken != null;
  bool get localPinConfigured => _localPinConfigured == true;

  /// A saved activation code exists: the phone signs in by itself and the
  /// name/password form stays hidden.
  bool get hasActivationCredential => _hasActivation;

  /// The office ended this phone's activation (the saved code was refused for
  /// good and has been deleted): the screen asks for a new activation from
  /// the office instead of the password form. In memory only.
  bool get activationEnded => _activationEnded;

  /// A silent sign-in is running now.
  bool get silentSignInBusy => _silentRun != null;

  CloudManageClient _client(
    Uri url, [
    ApiCredentials credentials = const ApiCredentials(),
  ]) {
    final labTlsActive = LabTls.isActive(releaseBuild: kReleaseMode);
    final releasePolicy = kReleaseMode
        ? UrlPolicy.release
        : UrlPolicy.development;
    final transportPolicy = labTlsActive ? UrlPolicy.labRelease : releasePolicy;
    if (labTlsActive) debugPrint('LAB TLS PIN ACTIVE');
    return _clientFactory?.call(url, credentials) ??
        CloudManageClient(
          transport: HttpApiTransport(
            kind: TransportKind.cloud,
            baseUri: url,
            policy: transportPolicy,
            client: labTlsActive
                ? LabTls.createPinnedHttpClient(LabTls.pinSha256)
                : null,
          ),
          headers: const ApiHeaderBuilder(appVersion: '0.1.0+1'),
          credentials: credentials,
        );
  }

  Future<void> restore() async {
    if (await _finishPendingWipe()) return;
    final url = await secrets.read('admin.url');
    final token = await secrets.read('admin.deviceToken');
    final deviceId = await secrets.read('admin.deviceId');
    final key = await secrets.read('admin.signingKey');
    if (url == null || token == null || deviceId == null || key == null) return;
    verifier = PayloadVerifier.fromBase64(key);
    client = _client(
      Uri.parse(url),
      ApiCredentials(
        deviceId: deviceId,
        deviceToken: token,
        sessionToken: await secrets.read('admin.sessionToken'),
      ),
    );
    username = await secrets.read('admin.username');
    displayName = await secrets.read('admin.displayName');
    userGlobalId = await secrets.read(userGlobalIdKey);
    final savedPermissions = await secrets.read('admin.permissions');
    permissions = savedPermissions == null
        ? const []
        : List<String>.unmodifiable(
            (jsonDecode(savedPermissions) as List).cast<String>(),
          );
    _localPinConfigured = await _hasStoredLocalPin();
    serverUrl = Uri.parse(url);
    deviceFingerprint = await _storedDeviceFingerprint();
    _hasActivation = await secrets.read(activationSecretKey) != null;
    _activationEnded = false;
    _silentTried = false; // a new app open gets its one silent attempt
    unawaited(notifications.load().catchError((Object _) {}));
    notifyListeners();
  }

  /// The device's signer, restored from the Keystore seed; null without one.
  Future<PayloadSigner?> deviceSigner() async {
    final seed = await secrets.read(deviceSeedKey);
    if (seed == null) return null;
    try {
      return await PayloadSigner.fromSeed(base64.decode(seed));
    } on FormatException {
      return null;
    }
  }

  Future<String?> _storedDeviceFingerprint() async {
    final signer = await deviceSigner();
    return signer == null ? null : signingKeyFingerprint(await signer.publicKeyBase64());
  }

  /// The desktop-signed `admin.devices` list (already signature-verified by
  /// [refresh]); null when absent or malformed.
  AdminDevicesSnapshot? get adminDevices {
    final item = snapshots?.find(SnapshotKinds.adminDevices);
    if (item == null) return null;
    try {
      return AdminDevicesSnapshot.fromPayload(item.payload);
    } on FormatException {
      return null;
    }
  }

  /// The office computer's edition (Lite hides HR / accounting approvals).
  /// Absent, unreadable or from an older host = [EditionInfo.full]: nothing is
  /// hidden (the host refuses on its own either way).
  EditionInfo get edition => adminDevices?.edition ?? EditionInfo.full;

  /// «موثَّق»: the office computer's own signed list names this device id AND
  /// this key's fingerprint. The cloud cannot grant it.
  bool get deviceVerified {
    final fingerprint = deviceFingerprint;
    final id = client?.credentials.deviceId;
    if (fingerprint == null || id == null) return false;
    return adminDevices?.isVerified(id, fingerprint) ?? false;
  }

  /// Verified device on a desktop that accepts signed command envelopes.
  bool get commandsV2 => deviceVerified && (adminDevices?.commandsV2 ?? false);

  /// Approval buttons may be shown (admin_security_plan §7.4): the office
  /// computer's signed list vouches for this device and `commands.v2`, and a
  /// local PIN exists. The 6-digit policy is enforced when the PIN is asked
  /// for (a weaker PIN is changed there, so it cannot be a precondition of
  /// seeing the buttons). Per-entry `canAct` (permission, pending) is the
  /// page's own check.
  bool get commandsReady => loggedIn && commandsV2 && localPinConfigured;

  /// The cloud user's global id, the `uid` of every signed command.
  String? userGlobalId;
  static const userGlobalIdKey = 'admin.userGlobalId';

  Duration _clockOffset = Duration.zero;
  bool _clockSkewed = false;

  /// The cloud may not move a command's `iat` further than this from the
  /// phone's own clock (review I1): a lying `serverTime` could otherwise make
  /// a signed command valid for a week starting weeks from now.
  static const maxClockOffset = Duration(minutes: 10);

  /// True when the last login's `serverTime` differed from this phone's clock
  /// by more than [maxClockOffset]; commands are refused until it is fixed.
  bool get clockSkewed => _clockSkewed;

  /// This phone's clock corrected by the cloud's `serverTime` learned at
  /// login, within ±[maxClockOffset] (§5.2).
  DateTime get correctedNow => _now().add(_clockOffset);

  /// Learns the offset to the cloud clock. Only the login answer may call
  /// this; snapshot and command answers never move it. An offset beyond
  /// ±[maxClockOffset] is not accepted: the offset stays zero and signing is
  /// refused with `clock_skew` («اضبط ساعة الهاتف»).
  void syncClock(DateTime? serverTime) {
    if (serverTime == null) {
      _clockOffset = Duration.zero;
      _clockSkewed = false;
      return;
    }
    final offset = serverTime.difference(_now());
    if (offset.abs() > maxClockOffset) {
      _clockOffset = Duration.zero;
      _clockSkewed = true;
    } else {
      _clockOffset = offset;
      _clockSkewed = false;
    }
  }

  /// Builds and signs a command with this device's key. The PIN window must
  /// be open (`pinAt` is its opening time on the corrected clock). The
  /// returned bytes are what every retry re-sends. Throws [StateError] with
  /// `pin_required` or `device_key_missing`.
  Future<SignedCommand> signCommand({
    required String id,
    required String type,
    required Map<String, Object?> params,
    Object? expectedVersion,
  }) async {
    final pinOpenedAt = commandPinWindow.pinAt;
    if (pinOpenedAt == null) throw StateError('pin_required');
    if (_clockSkewed) throw StateError('clock_skew');
    // Defence in depth: no command is ever signed on a PIN weaker than the
    // 6-digit policy, whatever opened the window (review C1).
    if (!await localPinMeetsCommandPolicy()) {
      throw StateError('weak_command_pin');
    }
    final signer = await deviceSigner();
    final desktopKey = await secrets.read('admin.signingKey');
    final deviceId = client?.credentials.deviceId;
    final uid = userGlobalId;
    if (signer == null || desktopKey == null || deviceId == null || uid == null) {
      throw StateError('device_key_missing');
    }
    final iat = correctedNow.millisecondsSinceEpoch;
    final envelope = CommandEnvelope.build(
      aud: await commandAudience(desktopKey),
      deviceId: deviceId,
      userId: uid,
      id: id,
      type: type,
      params: params,
      expectedVersion: expectedVersion,
      iat: iat,
      pinAt: min(pinOpenedAt.add(_clockOffset).millisecondsSinceEpoch, iat),
    );
    return signCommandEnvelope(envelope, signer);
  }

  /// Signed commands that have not reached a final state, kept in the
  /// Keystore so a restart still shows them with their cancel button
  /// (review M2). Keyed by the approvals page's `kind:id`; only this user's
  /// entries that are not long past `exp` come back.
  static const pendingCommandsKey = 'admin.pendingCommands';

  Future<Map<String, SignedCommand>> _readPending() async {
    final raw = await secrets.read(pendingCommandsKey);
    if (raw == null) return {};
    final out = <String, SignedCommand>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      for (final entry in decoded.entries) {
        try {
          out['${entry.key}'] = SignedCommand.fromJson(entry.value);
        } on FormatException {
          continue; // one bad entry never hides the others
        }
      }
    } on FormatException {
      return {};
    }
    return out;
  }

  Future<void> _writePending(Map<String, SignedCommand> all) async {
    if (all.isEmpty) {
      await secrets.delete(pendingCommandsKey);
    } else {
      await secrets.write(
        pendingCommandsKey,
        jsonEncode({for (final e in all.entries) e.key: e.value.toJson()}),
      );
    }
  }

  Future<Map<String, SignedCommand>> loadPendingCommands() async {
    final cutoff = _now().subtract(const Duration(days: 1));
    final all = await _readPending();
    all.removeWhere((_, c) {
      final exp = c.envelope['exp'];
      return c.envelope['uid'] != userGlobalId ||
          (exp is int && DateTime.fromMillisecondsSinceEpoch(exp).isBefore(cutoff));
    });
    return all;
  }

  // Read-modify-write of one JSON block: run the writers one after another.
  Future<void>? _pendingChain;

  Future<void> _serialPending(Future<void> Function() step) {
    final next = (_pendingChain ?? Future<void>.value()).then((_) => step());
    _pendingChain = next.catchError((Object _) {});
    return next;
  }

  // Approvals the office computer already executed for this user (key
  // `kind:id` -> the item's status/version when approved). The signed
  // snapshot is only as fresh as the office computer's last sync, so a card
  // that was just approved must not come back with live buttons when the
  // phone re-reads an older snapshot; it comes back only once the item
  // itself changed. In memory only: any sign-out or wipe forgets it.
  final Map<String, String> _resolvedApprovals = {};

  void markApprovalResolved(String key, String stamp) =>
      _resolvedApprovals[key] = stamp;

  bool isApprovalResolved(String key, String stamp) =>
      _resolvedApprovals[key] == stamp;

  Future<void> savePendingCommand(String key, SignedCommand command) =>
      _serialPending(() async {
        final all = await _readPending();
        all[key] = command;
        await _writePending(all);
      });

  Future<void> forgetPendingCommand(String key) => _serialPending(() async {
    final all = await _readPending();
    if (all.remove(key) != null) await _writePending(all);
  });

  Future<bool> _hasStoredLocalPin() async {
    final verifier = await secrets.read(localPinKey);
    return verifier != null && verifier.startsWith('pbkdf2\$');
  }

  Future<bool> hasLocalPin() async {
    if (await _finishPendingWipe()) return false;
    _localPinConfigured = await _hasStoredLocalPin();
    return _localPinConfigured!;
  }

  /// Creates the app-lock PIN under the single rule (D27): 6 digits, not
  /// repeated, not sequential. A weak PIN is refused with
  /// `FormatException('weak_command_pin')` (or `invalid_app_pin` when it is
  /// not digits at all) and nothing is stored, so the PIN that unlocks the
  /// app is also the one that approves commands.
  Future<void> setLocalPin(String pin) => _storePin(pin, forCommands: true);

  /// Stores a PIN **without** the rule, only to reproduce a phone that was
  /// set up by an older version (4–6 digits, possibly trivial) in tests.
  @visibleForTesting
  Future<void> setLegacyLocalPin(String pin) =>
      _storePin(pin, forCommands: false);

  Future<void> _storePin(String pin, {required bool forCommands}) async {
    final normalized = _normalizePin(pin);
    if (normalized == null) {
      throw const FormatException('invalid_app_pin');
    }
    if (forCommands && !meetsCommandPinPolicy(normalized)) {
      throw const FormatException('weak_command_pin');
    }
    await secrets.write(localPinKey, await hashMobilePassword(normalized));
    await _storeCommandPolicy(normalized);
    _localPinConfigured = true;
    notifyListeners();
  }

  /// Replaces a weak lock PIN kept from an older version by a command-grade
  /// one (review N1). Knowing the old lock PIN is not enough — a thief who
  /// guessed `1234` must not gain command authority — so the user's mobile
  /// password must have been proven to the cloud **recently**:
  ///  * [cloudPassword] given: it is verified against the cloud now (the same
  ///    `/manage/login` as the sign-in) and opens [recentLogin];
  ///  * [cloudPassword] null: allowed only while [recentLogin] is open and the
  ///    cloud session is still held (D29); otherwise `StateError(
  ///    'password_required')` and nothing changes.
  /// Throws [ApiError] when the password is wrong or the cloud is unreachable
  /// (nothing changes), [FormatException] for a weak [newPin].
  Future<void> upgradeCommandPin({
    String? cloudPassword,
    required String newPin,
  }) async {
    final normalized = _normalizePin(newPin);
    if (normalized == null) throw const FormatException('invalid_app_pin');
    if (!meetsCommandPinPolicy(normalized)) {
      throw const FormatException('weak_command_pin');
    }
    final api = client;
    final name = username;
    final uid = userGlobalId;
    if (api == null || name == null || uid == null) {
      throw StateError('device_key_missing');
    }
    if (cloudPassword == null) {
      if (!loggedIn) throw StateError('sessionExpired');
      if (!recentLogin.isOpen) throw StateError('password_required');
      await _storePin(normalized, forCommands: true);
      return;
    }
    final signedIn = await api.login(username: name, password: cloudPassword);
    if (signedIn.user.globalId != uid) {
      throw const FormatException('invalid_credentials');
    }
    await secrets.write('admin.sessionToken', api.credentials.sessionToken!);
    recentLogin.open();
    await _storePin(normalized, forCommands: true);
  }

  Future<bool> verifyLocalPin(String pin) async {
    final normalized = _normalizePin(pin);
    final stored = await secrets.read(localPinKey);
    if (normalized == null || stored == null) return false;
    return verifyMobilePassword(normalized, stored);
  }

  /// Verifies [pin] through the single wrong-attempt counter shared by the
  /// app lock and the command dialog: temporary locks from the 5th failure
  /// (a locked store refuses even the right PIN, uncounted) and, on the
  /// 10th, [unpairAndWipe].
  ///
  /// Calls run strictly one after another (review N7): the counter is a
  /// read-modify-write, so two taps in the same frame must count twice.
  Future<PinCheckResult> checkPin(String pin) {
    final run = (_pinChain ?? Future<void>.value()).then((_) => _checkPin(pin));
    _pinChain = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<void>? _pinChain;

  Future<PinCheckResult> _checkPin(String pin) async {
    if (await _finishPendingWipe()) {
      return const PinCheckResult(
        PinOutcome.wiped,
        failures: kPinWipeAtFailure,
      );
    }
    final locked = await _attempts.lockRemaining();
    if (locked != null) {
      return PinCheckResult(
        PinOutcome.locked,
        failures: await _attempts.failures(),
        lockRemaining: locked,
      );
    }
    // Count the try as failed *first* (review C1): a kill during the
    // verification below must not refund the guess.
    final counted = await _attempts.begin();
    final normalized = _normalizePin(pin);
    if (await verifyLocalPin(pin)) {
      await _attempts.succeed();
      await _storeCommandPolicy(normalized!);
      return const PinCheckResult(PinOutcome.ok);
    }
    // Local wipe first, never waiting for the cloud (review C1).
    if (counted.outcome == PinOutcome.wiped) await _wipeAndRevoke();
    return counted;
  }

  /// A wipe that was started (tenth counted try) but not finished — the app
  /// was killed — completes here, before any UI, without waiting for the
  /// cloud. Returns true when it wiped.
  Future<bool> _finishPendingWipe() async {
    if (!await _attempts.wipeRequired()) return false;
    await _wipeAndRevoke();
    return true;
  }

  Future<int> pinFailureCount() => _attempts.failures();

  static const commandPinOkKey = 'admin.localPinCommandOk';

  /// Whether the stored PIN is strong enough to authorise commands. A hash
  /// cannot be inspected, so the answer is recorded whenever the PIN is set
  /// or successfully entered.
  Future<bool> localPinMeetsCommandPolicy() async =>
      await secrets.read(commandPinOkKey) == '1';

  Future<void> _storeCommandPolicy(String pin) async {
    if (meetsCommandPinPolicy(pin)) {
      await secrets.write(commandPinOkKey, '1');
    } else {
      await secrets.delete(commandPinOkKey);
    }
  }

  String? _normalizePin(String pin) {
    final normalized = normalizeCredential(pin);
    return RegExp(r'^\d{4,6}$').hasMatch(normalized) ? normalized : null;
  }

  /// Manual pairing (no QR) receives the signing key from the cloud, which the
  /// whole signature scheme is meant not to trust (M-5). [confirmKey] gets the
  /// key's fingerprint and must return true only after the user compared it
  /// with the one shown on the office computer; without it (or on false) the
  /// pairing is undone and nothing is saved. A QR offer carries the key from
  /// the desktop itself, so it needs no confirmation.
  Future<void> pair(
    PairingOffer offer, {
    Future<bool> Function(String fingerprint)? confirmKey,
  }) async {
    // The activation code (QR `act` or the typed «رمز التفعيل») is checked
    // before anything is sent; the message never carries it.
    String? activation;
    try {
      final raw = offer.act;
      activation = raw == null ? null : canonicalActivationCode(raw);
    } on ActivationCodeException {
      throw const FormatException('invalid_activation_code');
    }
    final api = _client(offer.cloudUrl);
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    // S3: a fresh Ed25519 device key per pairing. A QR v2 `bind` (known only
    // to the desktop and this phone) turns its public key into a bindProof the
    // desktop can verify; a manual pairing sends the key alone and waits for
    // the user to confirm its fingerprint on the desktop.
    final seed = PayloadSigner.newSeed();
    final devicePublicKey = await (await PayloadSigner.fromSeed(
      seed,
    )).publicKeyBase64();
    final bind = offer.bind;
    final paired = await api.pair(
      code: offer.code,
      deviceId: id,
      deviceName: 'PicPos Admin',
      appVersion: '0.1.0+1',
      devicePublicKey: devicePublicKey,
      bindProof: bind == null
          ? null
          : computeBindProof(
              bind: bind,
              deviceId: id,
              devicePublicKey: devicePublicKey,
              cloudCode: offer.code,
            ),
    );
    if (offer.desktopSigningKey != null &&
        offer.desktopSigningKey != paired.desktopSigningKey) {
      try {
        await api.unpair();
      } on Object {
        // Best effort: the office computer can still revoke the device.
      }
      throw const FormatException('desktop_signing_key_mismatch');
    }
    final key = offer.desktopSigningKey ?? paired.desktopSigningKey;
    final candidate = PayloadVerifier.fromBase64(
      key,
    ); // also validates the encoding
    if (offer.desktopSigningKey == null) {
      final fingerprint = await signingKeyFingerprint(key);
      final accepted = confirmKey != null && await confirmKey(fingerprint);
      if (!accepted) {
        try {
          await api
              .unpair(); // do not leave a device paired to a key nobody vouched for
        } on Object {
          // best effort: the office computer can still revoke the device
        }
        throw const FormatException('signing_key_not_confirmed');
      }
    }
    verifier = candidate;
    // The credential goes into the Keystore FIRST, before any other step, so
    // an app killed between pairing and sign-in still holds it. Nothing is
    // kept without the user name to sign in with; an offer without a code
    // also drops any code left by an earlier, unfinished pairing.
    final keepActivation = activation != null && paired.user != null;
    if (keepActivation) {
      await secrets.write(activationSecretKey, activation);
    } else {
      await secrets.delete(activationSecretKey);
    }
    _hasActivation = keepActivation;
    _activationEnded = false;
    _silentTried = false;
    await secrets.write('admin.url', offer.cloudUrl.toString());
    await secrets.write('admin.deviceToken', paired.deviceToken);
    await secrets.write('admin.deviceId', paired.deviceId);
    await secrets.write('admin.signingKey', key);
    await secrets.write(deviceSeedKey, base64.encode(seed));
    deviceFingerprint = await signingKeyFingerprint(devicePublicKey);
    if (paired.user != null) {
      await secrets.write('admin.username', paired.user!.username);
      await secrets.write('admin.displayName', paired.user!.displayName);
    }
    username = paired.user?.username;
    displayName = paired.user?.displayName;
    serverUrl = offer.cloudUrl;
    client = api;
    notifyListeners();
    // A code from the office signs the phone in by itself: no form.
    if (keepActivation) await silentRelogin();
  }

  /// Keeps the answer of a successful sign-in (the user name may have been
  /// changed in the office, so the saved one follows the answer).
  Future<void> _applySignIn(CloudManageClient api, MobileUser user, DateTime? serverTime) async {
    syncClock(serverTime);
    userGlobalId = user.globalId;
    await secrets.write(userGlobalIdKey, user.globalId);
    await secrets.write('admin.username', user.username);
    await secrets.write('admin.displayName', user.displayName);
    await secrets.write('admin.sessionToken', api.credentials.sessionToken!);
    await secrets.write('admin.permissions', jsonEncode(user.permissions));
    username = user.username;
    displayName = user.displayName;
    permissions = List.unmodifiable(user.permissions);
  }

  /// Codes of an answer that will never change by waiting: the office no
  /// longer accepts the saved activation.
  static const _finalSilentCodes = {'invalid_credentials', 'mobile_access_denied'};

  /// Signs in with the saved activation code — ONE attempt per session
  /// expiry/app open. Called by the screen only after the app lock was opened
  /// (or when no lock exists yet), never in the background. Never throws.
  ///  * success: [SilentSignInResult.signedIn]; the saved name follows the
  ///    answer. It does NOT open [recentLogin]: a stored credential must not
  ///    be able to upgrade a weak lock PIN (review N1);
  ///  * `invalid_credentials` / `mobile_access_denied`: the credential is
  ///    deleted and not retried ([SilentSignInResult.ended]) — the cloud's
  ///    lock counter is consumed at most once per hash change;
  ///  * anything else (network, timeout, 429, 5xx): nothing is deleted and
  ///    nothing is retried until the next open ([SilentSignInResult.deferred]);
  ///  * a second call while one is running shares it; a call after an attempt
  ///    does nothing unless the user asked ([userInitiated]).
  Future<SilentSignInResult> silentRelogin({bool userInitiated = false}) {
    final running = _silentRun;
    if (running != null) return running;
    if (!_hasActivation || client == null || loggedIn) {
      return Future.value(SilentSignInResult.none);
    }
    if (_silentTried && !userInitiated) {
      return Future.value(SilentSignInResult.deferred);
    }
    _silentTried = true;
    final run = _silentSignIn().whenComplete(() {
      _silentRun = null;
      notifyListeners();
    });
    _silentRun = run;
    notifyListeners();
    return run;
  }

  Future<SilentSignInResult> _silentSignIn() async {
    final api = client;
    final name = username;
    if (api == null || name == null) return SilentSignInResult.none;
    final code = await secrets.read(activationSecretKey);
    if (code == null) {
      _hasActivation = false;
      return SilentSignInResult.none;
    }
    try {
      final signedIn = await api.login(username: name, password: code);
      await _applySignIn(api, signedIn.user, signedIn.serverTime);
    } on ApiError catch (error) {
      if (error.kind == ApiErrorKind.deviceRevoked) {
        await wipe();
        return SilentSignInResult.revoked;
      }
      if (_finalSilentCodes.contains(error.code)) {
        await secrets.delete(activationSecretKey);
        _hasActivation = false;
        _activationEnded = true;
        return SilentSignInResult.ended;
      }
      return SilentSignInResult.deferred;
    } on Object {
      return SilentSignInResult.deferred;
    }
    notifyListeners();
    try {
      await refresh();
    } on Object {
      // The sign-in itself worked; the next refresh retries the snapshots.
    }
    _silentTried = true; // a refresh failure (clearSession) must not loop
    if (client == null) return SilentSignInResult.revoked;
    return SilentSignInResult.signedIn;
  }

  Future<void> login(String user, String password) async {
    final api = client!;
    try {
      final signedIn = await api.login(username: user, password: password);
      await _applySignIn(api, signedIn.user, signedIn.serverTime);
      recentLogin.open();
      notifyListeners();
      await refresh();
    } on ApiError catch (error) {
      if (error.kind == ApiErrorKind.deviceRevoked) {
        await wipe();
      } else if (error.kind == ApiErrorKind.unauthorized) {
        await clearSession();
      }
      rethrow;
    }
  }

  /// Clears authenticated state while retaining the device pairing.
  Future<void> clearSession() async {
    _silentTried = false; // a new expiry: one new silent attempt
    commandPinWindow.close();
    recentLogin.close();
    final api = client;
    if (api != null) api.credentials = api.credentials.signedOut();
    snapshots = null;
    permissions = const [];
    _resolvedApprovals.clear();
    await secrets.delete('admin.sessionToken');
    await secrets.delete('admin.permissions');
    notifyListeners();
  }

  Future<void> refresh() async {
    if (!loggedIn) return;
    try {
      snapshots = await client!.verifiedSnapshots(verifier!);
      try {
        await notifications.observe(snapshots!);
      } on Object {
        // the notification center never makes a refresh fail
      }
      notifyListeners();
    } on ApiError catch (error) {
      if (error.kind == ApiErrorKind.deviceRevoked) {
        await wipe();
      } else if (error.kind == ApiErrorKind.unauthorized) {
        await clearSession();
      }
      rethrow;
    }
  }

  Future<void> logout() async {
    _silentTried = true; // signing out must not sign straight back in
    commandPinWindow.close();
    recentLogin.close();
    final api = client;
    try {
      if (api != null && loggedIn) await api.logout();
    } on Exception {
      // Sign-out must also work without a connection.
    } finally {
      if (api != null) api.credentials = api.credentials.signedOut();
      snapshots = null;
      permissions = const [];
      _resolvedApprovals.clear();
      await secrets.delete('admin.sessionToken');
      await secrets.delete('admin.permissions');
      notifyListeners();
    }
  }

  /// Returns false when the server could not revoke the device (e.g. offline).
  Future<bool> unpairAndWipe() => _wipeAndRevoke(awaitCloud: true);

  /// Wipes this phone **first**, then asks the cloud to revoke the device with
  /// the credentials kept in memory only (review C1): a hanging or dropped
  /// connection can no longer keep the secrets on the phone. When the cloud
  /// cannot be reached the office computer can still revoke the device.
  Future<bool> _wipeAndRevoke({bool awaitCloud = false}) async {
    var api = client;
    if (api == null) {
      final url = await secrets.read('admin.url');
      final token = await secrets.read('admin.deviceToken');
      final deviceId = await secrets.read('admin.deviceId');
      if (url != null && token != null && deviceId != null) {
        try {
          api = _client(
            Uri.parse(url),
            ApiCredentials(deviceId: deviceId, deviceToken: token),
          );
        } on Object {
          api = null;
        }
      }
    }
    await wipe();
    if (api == null) return false;
    final revoking = api;
    Future<bool> revoke() async {
      try {
        await revoking.unpair();
        return true;
      } on Object {
        return false;
      }
    }

    if (awaitCloud) return revoke();
    unawaited(revoke());
    return false;
  }

  Future<void> wipe() async {
    commandPinWindow.close();
    recentLogin.close();
    for (final key in [
      pendingCommandsKey,
      commandPinOkKey,
      'admin.url',
      'admin.deviceToken',
      'admin.deviceId',
      'admin.signingKey',
      deviceSeedKey,
      'admin.username',
      'admin.displayName',
      userGlobalIdKey,
      'admin.sessionToken',
      'admin.permissions',
      localPinKey,
      activationSecretKey,
    ]) {
      await secrets.delete(key);
    }
    await notifications.wipe();
    // The counter and the pending-wipe flag go last: a kill in the middle of
    // a wipe leaves them behind, so the next start finishes the job.
    await _attempts.reset();
    client = null;
    verifier = null;
    snapshots = null;
    _resolvedApprovals.clear();
    deviceFingerprint = null;
    _hasActivation = false;
    _activationEnded = false;
    _silentTried = false;
    username = null;
    displayName = null;
    userGlobalId = null;
    serverUrl = null;
    _localPinConfigured = false;
    notifyListeners();
  }
}
