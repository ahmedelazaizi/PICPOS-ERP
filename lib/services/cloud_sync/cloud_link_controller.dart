import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_api_client/picpos_api_client.dart' show signingKeyFingerprint;

import '../../core/utils/technical_input.dart';
import '../../data/providers/providers.dart';
import '../accounting_service.dart';
import '../admin_commands/admin_command_alerts.dart' show AdminCommandAlerts;
import '../admin_commands/admin_command_envelope_verifier.dart' show AdminRemoteCommandsSwitch;
import '../admin_commands/admin_device_keys.dart';
import '../admin_commands/admin_pair_bind_store.dart';
import '../admin_snapshots/admin_signing_key.dart';
import '../admin_snapshots/admin_user_mirror.dart';
import '../secure_storage_service.dart';
import 'cloud_link_api.dart';
import 'cloud_link_validation.dart';
import 'cloud_rep_credit.dart';
import 'cloud_sync_service.dart';

/// Thrown by [CloudLinkController.save] when a field is wrong; nothing was
/// stored.
class CloudLinkValidationException implements Exception {
  const CloudLinkValidationException(this.errors);
  final CloudLinkFormErrors errors;

  @override
  String toString() => 'CloudLinkValidationException';
}

/// A conflict as shown in Settings › Integrations › cloud link.
class CloudConflictView {
  const CloudConflictView({
    required this.globalId,
    required this.kind,
    this.cloudNumber,
    this.reason,
    required this.attempts,
    required this.retryRequested,
    this.updatedAt,
  });
  final String globalId;
  final String kind;
  final String? cloudNumber;
  final String? reason;
  final int attempts;
  final bool retryRequested;
  final DateTime? updatedAt;
}

/// Everything the cloud link screen shows.
class CloudLinkView {
  const CloudLinkView({
    required this.enabled,
    required this.url,
    required this.linkId,
    required this.hasSecret,
    required this.intervalMinutes,
    this.postingUserId,
    this.lastSyncAt,
    this.lastError,
    this.lastSummary = const {},
    required this.posted,
    required this.conflicts,
  });
  final bool enabled;
  final String url;
  final String linkId;
  final bool hasSecret;
  final int intervalMinutes;
  final int? postingUserId;
  final DateTime? lastSyncAt;
  final String? lastError;
  final Map<String, dynamic> lastSummary;
  final int posted;
  final List<CloudConflictView> conflicts;
}

/// UI-facing facade of the I-3 desktop ↔ cloud link (the presentation layer
/// must not reach `data/database` directly).
class CloudLinkController {
  /// [apiFactory] and [pushSoon] exist so tests can run the admin-phone
  /// watching without a network and count the immediate pushes.
  CloudLinkController(
    this._db,
    this._accounting,
    this._secure, {
    CloudLinkApi Function(CloudLinkCredentials credentials)? apiFactory,
    Future<void> Function()? pushSoon,
  }) : _apiFactory = apiFactory ?? CloudLinkApi.new,
       _pushSoon = pushSoon;

  final AppDatabase _db;
  final AccountingService _accounting;
  final SecureStorageService _secure;
  final CloudLinkApi Function(CloudLinkCredentials credentials) _apiFactory;
  final Future<void> Function()? _pushSoon;

  /// Admin phone ids the last listing saw; null until the first listing.
  Set<String>? _seenAdminDevices;

  late final CloudLinkConfigStore store = CloudLinkConfigStore(
    _db,
    readSecret: _secure.read,
    writeSecret: _secure.write,
  );

  /// Starts the background scheduler (no-op until the link is configured).
  Future<void> startScheduler() async {
    try {
      await CloudSyncScheduler.instance.start(_db, _accounting, store);
    } catch (_) {
      // Secure storage unavailable (tests / headless): stays unscheduled.
    }
  }

  /// [includeSecret] = false keeps secure storage untouched (status rows).
  Future<CloudLinkView> load({bool includeSecret = true}) async {
    final s = await cloudLinkSettings(_db);
    String v(String k) => s[k] ?? '';
    String? secret;
    try {
      if (includeSecret) {
        secret = await _secure.read(CloudLinkConfigStore.secretKey);
      }
    } catch (_) {
      secret = null;
    }
    final counts = await _db.cloudSyncCounts();
    final conflicts = await _db.listCloudSyncConflicts();
    Map<String, dynamic> summary = const {};
    try {
      final d = jsonDecode(v(CloudLinkKeys.lastSummary));
      if (d is Map) summary = d.cast<String, dynamic>();
    } catch (_) {}
    final last = int.tryParse(v(CloudLinkKeys.lastSyncAt));
    return CloudLinkView(
      enabled: v(CloudLinkKeys.enabled) == 'true',
      url: v(CloudLinkKeys.url),
      linkId: v(CloudLinkKeys.linkId),
      hasSecret: secret != null && secret.isNotEmpty,
      intervalMinutes: int.tryParse(v(CloudLinkKeys.intervalMinutes)) ?? 5,
      postingUserId: int.tryParse(v(CloudLinkKeys.postingUserId)),
      lastSyncAt: last == null ? null : DateTime.fromMillisecondsSinceEpoch(last),
      lastError: v(CloudLinkKeys.lastError).isEmpty ? null : v(CloudLinkKeys.lastError),
      lastSummary: summary,
      posted: counts.posted,
      conflicts: [
        for (final c in conflicts)
          CloudConflictView(
            globalId: c.globalId,
            kind: c.kind,
            cloudNumber: c.cloudNumber,
            reason: c.reason,
            attempts: c.attempts,
            retryRequested: c.retryRequested,
            updatedAt: c.updatedAt,
          ),
      ],
    );
  }

  /// Judges the form without storing anything (the screen shows the errors
  /// under their fields before it asks to save).
  Future<CloudLinkFormErrors> validate({
    required bool enabled,
    required String url,
    required String linkId,
    required String secret,
  }) async {
    String? stored;
    try {
      stored = await _secure.read(CloudLinkConfigStore.secretKey);
    } catch (_) {
      stored = null; // secure storage unavailable: no stored secret to keep
    }
    return validateCloudLinkForm(
      enabled: enabled,
      url: url,
      linkId: linkId,
      secret: secret,
      hasStoredSecret: stored != null && stored.isNotEmpty,
    );
  }

  /// Saves the link; an empty [secret] keeps the stored one. Nothing is
  /// stored when the form is wrong: throws [CloudLinkValidationException].
  Future<void> save({
    required bool enabled,
    required String url,
    required String linkId,
    required String secret,
    required int intervalMinutes,
    required int? postingUserId,
  }) async {
    final errors = await validate(
        enabled: enabled, url: url, linkId: linkId, secret: secret);
    if (!errors.isEmpty) throw CloudLinkValidationException(errors);
    await store.save(CloudLinkConfig(
      enabled: enabled,
      credentials: CloudLinkCredentials(
        baseUrl: sanitizeTechnicalInput(url),
        linkId: sanitizeTechnicalInput(linkId),
        secret: sanitizeTechnicalInput(secret),
      ),
      postingUserId: postingUserId,
      intervalMinutes: intervalMinutes.clamp(1, 1440),
    ));
    await startScheduler();
  }

  /// Test connection with the entered values (an empty [secret] uses the
  /// stored one). Returns the cloud's company name and pending counts.
  Future<Map<String, dynamic>> testConnection({
    required String url,
    required String linkId,
    required String secret,
  }) async {
    final stored = secret.trim().isNotEmpty
        ? secret
        : await _secure.read(CloudLinkConfigStore.secretKey) ?? '';
    final api = CloudLinkApi(
        CloudLinkCredentials(baseUrl: url, linkId: linkId, secret: stored),
        timeout: const Duration(seconds: 15));
    try {
      return await api.ping();
    } finally {
      api.close();
    }
  }

  /// Runs a sync now; null when the link is not configured (or one is
  /// already running).
  Future<CloudSyncRunResult?> syncNow({bool fullPush = false}) async {
    await startScheduler();
    return CloudSyncScheduler.instance.syncNow(fullPush: fullPush);
  }

  Future<void> retry(String globalId) => _db.requestCloudSyncRetry(globalId);

  /// REP-1: an authorised user approves a rep invoice held over the credit
  /// limit; it posts once on the next sync. Throws [CloudApprovalException].
  Future<void> approveCreditHold(String globalId, int approverUserId) =>
      CloudCreditApproval(_db).approve(globalId, approverUserId);

  Future<List<({String globalId, String name})>> adminUsers() async => [
        for (final entry in await _db.getAllUsersWithRoles())
          if ((entry.user.globalId ?? '').isNotEmpty)
            (globalId: entry.user.globalId!, name: entry.user.displayName),
      ];

  Future<void> setAdminMobilePassword(String userGlobalId, String password) async {
    await AdminUserMirror(_db).setMobilePassword(userGlobalId, password);
    await syncNow();
  }

  Future<void> disableAdminMobile(String userGlobalId) async {
    await AdminUserMirror(_db).disableMobile(userGlobalId);
    await syncNow();
  }

  Future<String> adminMobilePasswordHash(String userGlobalId) async =>
      await _db.getSettingValue('mobile_admin_user_$userGlobalId') ?? '';

  Future<void> restoreAdminMobilePasswordHash(String userGlobalId, String hash) async {
    await _db.saveSettings({'mobile_admin_user_$userGlobalId': hash});
    final config = await store.load();
    if (!config.enabled || !config.credentials.isComplete) {
      throw CloudLinkException(0, 'link_not_configured');
    }
    final api = _apiFactory(config.credentials);
    try {
      await AdminUserMirror(_db).push(api);
    } finally {
      api.close();
    }
  }

  Future<void> markAdminActivation(String userGlobalId) => _db.saveSettings({
    'mobile_admin_act_$userGlobalId': DateTime.now().toUtc().toIso8601String(),
  });

  Future<Map<String, dynamic>> issueAdminPairingCode(String userGlobalId) async {
    final config = await store.load();
    if (!config.enabled || !config.credentials.isComplete) {
      throw CloudLinkException(0, 'link_not_configured');
    }
    final api = _apiFactory(config.credentials);
    try {
      final signer = await AdminSigningKey(store).load();
      await api.pushAdminSigningKey(await signer.publicKeyBase64());
      await AdminUserMirror(_db).push(api);
      final code = await api.adminPairingCode(userGlobalId);
      // QR v2: a fresh `bind` stays on this desktop and goes into the QR only;
      // the cloud never receives it (admin_security_plan §5.1.1).
      final bind = await _binds.issue(code: '${code['code']}', userGlobalId: userGlobalId);
      return {
        ...code,
        'cloudUrl': config.credentials.baseUrl,
        'desktopSigningKey': await signer.publicKeyBase64(),
        'bind': bind,
      };
    } finally {
      api.close();
    }
  }

  AdminPairBindStore get _binds => AdminPairBindStore(readSecret: store.readSecret, writeSecret: store.writeSecret);

  /// The cloud's admin phones, judged by this desktop: each map gains
  /// `keyStatus` ([AdminKeyStatus] name), `keyFingerprint` and `keySource`.
  Future<List<Map<String, dynamic>>> listAdminDevices() async {
    final config = await store.load();
    if (!config.enabled || !config.credentials.isComplete) return [];
    final api = _apiFactory(config.credentials);
    try {
      final devices = await api.adminDevices();
      final keys = AdminDeviceKeys(_db);
      var trustedNow = false;
      try {
        final result = await keys.reconcile(devices, _binds);
        await keys.logAlerts(result.alerts);
        trustedNow = result.verified.isNotEmpty;
      } on Exception {
        // Judging is best effort here; unjudged keys simply stay unverified.
      }
      _pushIfPhonesChanged(devices, trustedNow: trustedNow);
      final rows = {for (final k in await keys.all()) k.deviceId: k};
      // The user's name comes from THIS desktop's database, never from the
      // cloud's list (review I2); null = no such local user.
      final localNames = {for (final u in await adminUsers()) u.globalId: u.name};
      return [
        for (final d in devices)
          {
            ...d,
            'localUserName': localNames['${d['userGlobalId']}'],
            'keyStatus': AdminDeviceKeys.statusOf(rows['${d['deviceId']}'], d).name,
            'keyFingerprint': await _fingerprintOf(d['devicePublicKey']),
            'keySource': rows['${d['deviceId']}']?.source?.name,
          },
      ];
    } finally {
      api.close();
    }
  }

  /// D04: a phone only learns it was verified from the next sync, so a NEW
  /// phone, or one this pass just trusted, starts a cycle at once. A listing
  /// that shows nothing new pushes nothing (the screen polls every few
  /// seconds); the first listing only records what already exists.
  void _pushIfPhonesChanged(
    List<Map<String, dynamic>> devices, {
    required bool trustedNow,
  }) {
    final ids = {
      for (final d in devices)
        if (d['deviceId'] is String && (d['deviceId'] as String).isNotEmpty)
          d['deviceId'] as String,
    };
    final before = _seenAdminDevices;
    _seenAdminDevices = ids;
    final discovered = before != null && ids.difference(before).isNotEmpty;
    if (!discovered && !trustedNow) return;
    pushSoon();
  }

  void pushSoon() {
    final push = _pushSoon ?? _defaultPushSoon;
    unawaited(push().catchError((Object _) {})); // best effort
  }

  Future<void> _defaultPushSoon() async {
    if (!CloudSyncScheduler.instance.isAttached) await startScheduler();
    await CloudSyncScheduler.instance.syncSoon();
  }

  static Future<String?> _fingerprintOf(Object? publicKey) async {
    if (publicKey is! String || publicKey.isEmpty) return null;
    try {
      return await signingKeyFingerprint(publicKey);
    } on FormatException {
      return null;
    }
  }

  /// Settings › Linked devices › «تأكيد البصمة»: trusts a manually paired
  /// phone after the user compared [fingerprint] with the phone's screen.
  /// [publicKey] must be the key the displayed fingerprint belongs to. The
  /// updated `admin.devices` snapshot is pushed right away.
  Future<void> confirmAdminDeviceFingerprint({
    required String deviceId,
    required String userGlobalId,
    required String publicKey,
    required String fingerprint,
  }) async {
    await AdminDeviceKeys(_db).confirmManually(
      deviceId: deviceId,
      userGlobalId: userGlobalId,
      publicKey: publicKey,
      shownFingerprint: fingerprint,
      binds: _binds, // the user must be one this desktop issued a code for
    );
    await syncNow();
  }

  /// SEC-017: rotates the desktop's Ed25519 signing key and revokes every paired
  /// admin phone (they must re-pair and pin the new key). Returns how many
  /// phones were revoked.
  Future<int> rotateAdminSigningKey() async {
    final config = await store.load();
    if (!config.enabled || !config.credentials.isComplete) {
      throw CloudLinkException(0, 'link_not_configured');
    }
    final api = CloudLinkApi(config.credentials);
    try {
      var revoked = 0;
      await AdminSigningKey(store).rotate(
        publish: (key) async => revoked = await api.rotateAdminSigningKey(key),
      );
      // Every phone is revoked and must re-pair: the pinned device keys and
      // the pending QR secrets of the old key are void (§5.1.7).
      await AdminDeviceKeys(_db).clearAll();
      await _binds.clear();
      return revoked;
    } finally {
      api.close();
    }
  }

  /// Kill switch (§4.4.4): whether this desktop executes commands relayed from
  /// admin phones. Local only; off ⇒ every command is refused with
  /// `remote_commands_disabled`.
  Future<bool> adminRemoteCommandsEnabled() => AdminRemoteCommandsSwitch.isEnabled(_db);

  /// Every real change is written to the audit log (review: the switch guards
  /// the emergency tool, so who flipped it must be traceable).
  Future<void> setAdminRemoteCommandsEnabled(bool enabled) async {
    final was = await AdminRemoteCommandsSwitch.isEnabled(_db);
    await AdminRemoteCommandsSwitch.setEnabled(_db, enabled);
    if (was == enabled) return;
    await AdminCommandAlerts.auditSwitchChange(_db, enabled: enabled);
  }

  /// Local first (§4.4): the desktop untrusts the device's key BEFORE asking
  /// the cloud, so the revocation holds even if the cloud is compromised,
  /// slow or unreachable. The updated `admin.devices` snapshot follows.
  Future<void> revokeAdminDevice(String deviceId) async {
    await AdminDeviceKeys(_db).revokeLocally(deviceId);
    final config = await store.load();
    if (!config.enabled || !config.credentials.isComplete) {
      throw CloudLinkException(0, 'link_not_configured');
    }
    final api = CloudLinkApi(config.credentials);
    try {
      await api.revokeAdminDevice(deviceId);
    } finally {
      api.close();
      unawaited(syncNow()); // best effort: publishes the shrunken device list
    }
  }

  /// J4 — issues a rep-app pairing code for the employee [employeeGlobalId]
  /// over the configured link (`POST /desktop/pairing-codes`). `null` when
  /// the link is not enabled/complete — the caller points to its settings.
  Future<Map<String, dynamic>?> issueRepPairingCode(String employeeGlobalId,
      {String? pin}) async {
    final config = await store.load();
    if (!config.enabled || !config.credentials.isComplete) return null;
    final api = CloudLinkApi(config.credentials,
        timeout: const Duration(seconds: 15));
    try {
      final issued = await api.pairingCode(employeeGlobalId, pin: pin);
      // The cloud address lets the dialog show the same QR the other apps get.
      return {...issued, 'cloudUrl': config.credentials.baseUrl};
    } finally {
      api.close();
    }
  }

  /// Settings › Linked devices — rep-app devices paired on the cloud for this
  /// company. `null` when the link is not enabled/complete.
  Future<List<CloudRepDeviceView>?> listRepDevices() async {
    final config = await store.load();
    if (!config.enabled || !config.credentials.isComplete) return null;
    final api = CloudLinkApi(config.credentials,
        timeout: const Duration(seconds: 15));
    try {
      return [
        for (final d in await api.devices()) CloudRepDeviceView.fromJson(d),
      ];
    } finally {
      api.close();
    }
  }

  /// Revokes a rep-app device on the cloud (the app is signed out and wipes
  /// its local data). Throws when the link is not configured.
  Future<void> revokeRepDevice(String deviceId) async {
    final config = await store.load();
    if (!config.enabled || !config.credentials.isComplete) {
      throw CloudLinkException(0, 'link_not_configured');
    }
    final api = CloudLinkApi(config.credentials,
        timeout: const Duration(seconds: 15));
    try {
      await api.revokeDevice(deviceId);
    } finally {
      api.close();
    }
  }
}

/// A rep-app device as listed by `GET /desktop/devices`.
class CloudRepDeviceView {
  const CloudRepDeviceView({
    required this.deviceId,
    this.deviceName,
    this.employeeName,
    this.pairedAt,
    this.lastSeenAt,
    required this.revoked,
  });

  factory CloudRepDeviceView.fromJson(Map<String, dynamic> j) {
    DateTime? at(Object? v) =>
        v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
    return CloudRepDeviceView(
      deviceId: '${j['deviceId'] ?? ''}',
      deviceName: j['deviceName'] as String?,
      employeeName: j['employeeName'] as String?,
      pairedAt: at(j['pairedAt']),
      lastSeenAt: at(j['lastSeenAt']),
      revoked: j['revoked'] == true,
    );
  }

  final String deviceId;
  final String? deviceName;
  final String? employeeName;
  final DateTime? pairedAt;
  final DateTime? lastSeenAt;
  final bool revoked;
}

final cloudLinkControllerProvider = Provider<CloudLinkController>((ref) =>
    CloudLinkController(
      ref.read(databaseProvider),
      ref.read(accountingServiceProvider),
      ref.read(secureStorageServiceProvider),
    ));
