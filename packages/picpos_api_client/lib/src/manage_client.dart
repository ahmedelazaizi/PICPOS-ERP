/// Cloud `/manage/*` client of «PicPos إدارة» — M-1 surface (pair, login,
/// signed snapshots). Queries/commands/step-up arrive with M-2/M-3.
library;

import 'dart:convert';

import 'api_error.dart';
import 'command_envelope.dart';
import 'contracts.dart';
import 'headers.dart';
import 'mobile_password.dart';
import 'signature.dart';
import 'transport.dart';

/// What a pairing QR (or the manual fallback) gives the phone (ADR-M3).
/// The QR carries the desktop signing key so the phone pins it without
/// trusting the cloud; manual entry (code + URL) pins the key returned by
/// `/manage/pair` (trust on first use) and shows its fingerprint.
class PairingOffer {
  const PairingOffer({
    required this.cloudUrl,
    required this.code,
    this.desktopSigningKey,
    this.company,
    this.bind,
    this.act,
  });
  final Uri cloudUrl;
  final String code;
  final String? desktopSigningKey;
  final String? company;

  /// QR v2 only: the desktop's pairing secret (unpadded base64url, 32 bytes)
  /// the phone uses to compute its `bindProof`. Null for v1 and manual entry.
  final String? bind;
  final String? act;

  static final _codeRe = RegExp(r'^[A-HJ-NP-Z2-9]{8}$');

  /// Normalizes a typed pairing code (upper case, spaces/dashes removed).
  static String normalizeCode(String raw) =>
      raw.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');

  static bool isValidCode(String raw) => _codeRe.hasMatch(normalizeCode(raw));

  /// Manual entry. Throws [FormatException] for a bad URL or code.
  factory PairingOffer.manual({required String url, required String code}) {
    final u = Uri.tryParse(url.trim());
    if (u == null ||
        !(u.isScheme('https') || u.isScheme('http')) ||
        u.host.isEmpty) {
      throw const FormatException('invalid_url');
    }
    final c = normalizeCode(code);
    if (!_codeRe.hasMatch(c)) throw const FormatException('invalid_code');
    return PairingOffer(cloudUrl: u, code: c);
  }

  /// QR JSON `{v:1, cloudUrl, cloudCode, desktopSigningKey, company}`, or v2
  /// with an extra `bind` (required and validated in v2).
  factory PairingOffer.fromQr(String text) {
    final Object? m;
    try {
      m = jsonDecode(text);
    } on FormatException {
      throw const FormatException('invalid_qr');
    }
    if (m is! Map || (m['v'] != 1 && m['v'] != 2)) {
      throw const FormatException('invalid_qr');
    }
    String? bind;
    if (m['v'] == 2) {
      final b = m['bind'];
      try {
        if (b is! String) throw const FormatException('invalid_qr');
        decodePairingBind(b);
      } on FormatException {
        throw const FormatException('invalid_qr');
      }
      bind = b;
    }
    String? act;
    if (m.containsKey('act')) {
      final rawAct = m['act'];
      if (rawAct is! String) throw const FormatException('invalid_qr');
      try {
        act = canonicalActivationCode(rawAct);
      } on ActivationCodeException {
        throw const FormatException('invalid_qr');
      }
    }
    final base = PairingOffer.manual(
      url: '${m['cloudUrl'] ?? ''}',
      code: '${m['cloudCode'] ?? ''}',
    );
    final key = m['desktopSigningKey'];
    if (key is! String) throw const FormatException('invalid_qr');
    PayloadVerifier.fromBase64(key); // validates the key encoding
    return PairingOffer(
      cloudUrl: base.cloudUrl,
      code: base.code,
      desktopSigningKey: key,
      company: m['company'] as String?,
      bind: bind,
      act: act,
    );
  }

  Map<String, Object?> toQrJson() => {
    'v': bind == null ? 1 : 2,
    'cloudUrl': cloudUrl.toString(),
    'cloudCode': code,
    'desktopSigningKey': desktopSigningKey,
    'company': company,
    if (bind != null) 'bind': bind,
    if (act != null) 'act': canonicalActivationCode(act!),
  };
}

class CompanyInfo {
  const CompanyInfo({
    required this.name,
    required this.currency,
    required this.decimals,
  });
  final String name;
  final String currency;
  final int decimals;

  factory CompanyInfo.fromJson(Map<String, Object?> m) => CompanyInfo(
    name: '${m['name'] ?? ''}',
    currency: '${m['currency'] ?? ''}',
    decimals: (m['decimals'] as num?)?.toInt() ?? 3,
  );
  Map<String, Object?> toJson() => {
    'name': name,
    'currency': currency,
    'decimals': decimals,
  };
}

/// `/manage/pair` result with the company block.
class AdminPairResult extends PairResult {
  const AdminPairResult({
    required super.deviceToken,
    required super.desktopSigningKey,
    required this.deviceId,
    required this.company,
    super.user,
  });
  final String deviceId;
  final CompanyInfo company;
}

MobileUser mobileUserFromJson(Map<String, Object?> m) => MobileUser(
  globalId: '${m['globalId'] ?? ''}',
  username: '${m['username'] ?? ''}',
  displayName: '${m['displayName'] ?? m['username'] ?? ''}',
  permissions: [for (final p in (m['permissions'] as List? ?? const [])) '$p'],
  branchScope: [
    for (final b in (m['branchScope'] as List? ?? const [])) (b as num).toInt(),
  ],
);

Map<String, Object?> mobileUserToJson(MobileUser u) => {
  'globalId': u.globalId,
  'username': u.username,
  'displayName': u.displayName,
  'permissions': u.permissions,
  'branchScope': u.branchScope,
};

/// Snapshots after verification against the pinned desktop key.
class VerifiedSnapshots {
  const VerifiedSnapshots({
    required this.items,
    required this.rejected,
    this.desktopLastSeenAt,
    this.serverTime,
  });

  /// Only items whose signature verifies and whose signed envelope
  /// (kind/scope/asOf inside the payload) matches the cloud's envelope.
  final List<SignedPayload> items;

  /// Count of items that failed verification (shown as
  /// «تعذّر التحقق من البيانات»; their figures are never displayed).
  final int rejected;
  final DateTime? desktopLastSeenAt;
  final DateTime? serverTime;

  SignedPayload? find(String kind, [String scope = 'all']) {
    for (final i in items) {
      if (i.kind == kind && i.scope == scope) return i;
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'items': [
      for (final i in items)
        {
          'kind': i.kind,
          'scope': i.scope,
          'asOf': i.asOf.toUtc().toIso8601String(),
          'payload': i.payload,
          'signature': i.signature,
        },
    ],
    'rejected': rejected,
    'desktopLastSeenAt': desktopLastSeenAt?.millisecondsSinceEpoch,
    'serverTime': serverTime?.millisecondsSinceEpoch,
  };

  factory VerifiedSnapshots.fromJson(Map<String, Object?> m) =>
      VerifiedSnapshots(
        items: [
          for (final i in (m['items'] as List? ?? const []))
            SignedPayload.fromJson((i as Map).cast()),
        ],
        rejected: (m['rejected'] as num?)?.toInt() ?? 0,
        desktopLastSeenAt: _ms(m['desktopLastSeenAt']),
        serverTime: _ms(m['serverTime']),
      );
}

DateTime? _ms(Object? v) => v is num
    ? DateTime.fromMillisecondsSinceEpoch(v.toInt(), isUtc: true)
    : null;

/// True when [item]'s signature verifies with [verifier] and the signed
/// payload names the same kind, scope and asOf as the envelope, so the relay
/// cannot replay a payload under another kind/branch or a newer time.
Future<bool> verifySnapshot(
  SignedPayload item,
  PayloadVerifier verifier,
) async {
  final p = item.payload;
  if (p is! Map) return false;
  if (p['kind'] != item.kind || p['scope'] != item.scope) return false;
  final signedAsOf = DateTime.tryParse('${p['asOf']}');
  if (signedAsOf == null || !signedAsOf.isAtSameMomentAs(item.asOf))
    return false;
  return verifier.verify(p, item.signature);
}

/// One row of the requester's command history (`GET /manage/commands`):
/// what the cloud returns about a command this user sent from this device.
/// `params` holds only the record reference and branch; `result` only its id.
class CommandHistoryEntry {
  const CommandHistoryEntry({
    required this.id,
    required this.type,
    required this.params,
    required this.status,
    required this.createdAt,
    this.deliveredAt,
    this.reason,
    this.result,
  });
  final String id;
  final String type;
  final Map<String, Object?> params;
  final RemoteStatus status;
  final DateTime createdAt;
  final DateTime? deliveredAt;
  final String? reason;
  final Map<String, Object?>? result;

  /// Null when the row is malformed or has a status this client does not know
  /// (never guessed as `queued`, which would offer a cancel button).
  static CommandHistoryEntry? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], type = raw['type'], created = raw['created_at'];
    if (id is! String || id.isEmpty || type is! String || created is! num) {
      return null;
    }
    final status = RemoteStatus.values
        .where((v) => v.name == raw['status'])
        .firstOrNull;
    if (status == null) return null;
    final params = raw['params'], result = raw['result'], reason = raw['reason'];
    return CommandHistoryEntry(
      id: id,
      type: type,
      params: params is Map ? params.cast<String, Object?>() : const {},
      status: status,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        created.toInt(),
        isUtc: true,
      ),
      deliveredAt: _ms(raw['delivered_at']),
      reason: reason is String && reason.isNotEmpty ? reason : null,
      result: result is Map ? result.cast<String, Object?>() : null,
    );
  }
}

/// A page of [CommandHistoryEntry], newest first.
class CommandHistoryPage {
  const CommandHistoryPage({
    required this.items,
    required this.hasMore,
    this.skipped = 0,
    this.serverTime,
  });
  final List<CommandHistoryEntry> items;

  /// More (older) rows exist: ask again with `before: nextBefore`.
  final bool hasMore;

  /// Rows of the reply this client could not read (malformed/unknown status).
  final int skipped;
  final DateTime? serverTime;

  /// The `before` cursor for the next page (the oldest `created_at` here).
  DateTime? get nextBefore => items.isEmpty ? null : items.last.createdAt;
}

/// One stored day of a daily snapshot kind with its signed snapshot. [day] is
/// the office-local day the office wrote inside the signed payload (`day`,
/// CON-AA) when it is valid, else the UTC date of the signed `asOf`; never an
/// unsigned server field. The snapshot is NOT verified yet: pass it to
/// [verifySnapshot].
class SnapshotDay {
  const SnapshotDay({required this.day, required this.snapshot});
  final String day;
  final SignedPayload snapshot;

  static final _dayRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// The day a daily snapshot belongs to: the payload `day` when it is a
  /// strict, real `YYYY-MM-DD` within 2 days of the signed `asOf` (UTC date);
  /// otherwise the UTC date of `asOf` (older offices write no `day`).
  static String dayOf(SignedPayload snapshot) {
    final utcDay = snapshot.asOf.toUtc().toIso8601String().substring(0, 10);
    final payload = snapshot.payload;
    final raw = payload is Map ? payload['day'] : null;
    if (raw is! String || !_dayRe.hasMatch(raw)) return utcDay;
    final parsed = DateTime.tryParse('${raw}T00:00:00Z');
    if (parsed == null || parsed.toIso8601String().substring(0, 10) != raw) {
      return utcDay;
    }
    final anchor = DateTime.parse('${utcDay}T00:00:00Z');
    return parsed.difference(anchor).inDays.abs() <= 2 ? raw : utcDay;
  }
}

/// Snapshot kinds of M-1 (desktop builder ↔ cloud filter ↔ app).
abstract final class SnapshotKinds {
  static const kpiToday = 'kpi.today';
  static const kpiMonth = 'kpi.month';
  static const profitToday = 'profit.today';
  static const profitMonth = 'profit.month';
  static const cash = 'cash.position';
  static const parties = 'parties.position';
  static const branches = 'branches.performance';
  static const reps = 'reps.performance';
  static const approvalsSalesReturns = 'approvals.sales_returns';
  static const approvalsPurchaseReturns = 'approvals.purchase_returns';
  static const approvalsLeave = 'approvals.leave';
  static const approvalsPayroll = 'approvals.payroll';
  static const approvalsJournals = 'approvals.journals';

  /// Signed list of devices the desktop has verified, plus `capabilities`
  /// (admin_security_plan §5.1). Not an approvals kind.
  static const adminDevices = 'admin.devices';

  /// Latest office operations (CON-W): signed rows of sales, returns, shifts,
  /// voids and expenses; latest snapshot only (not a daily kind). Parse the
  /// payload with [OpsRecentPayload.parse].
  static const opsRecent = 'ops.recent';

  static const approvals = [
    approvalsSalesReturns,
    approvalsPurchaseReturns,
    approvalsLeave,
    approvalsPayroll,
    approvalsJournals,
  ];

  static String branchScope(int branchId) => 'branch:$branchId';
}

/// Builds one signed snapshot item the way [verifySnapshot] expects: the
/// envelope (kind, scope, asOf) is repeated inside the signed payload.
Future<Map<String, Object?>> buildSignedSnapshot(
  PayloadSigner signer, {
  required String kind,
  required String scope,
  required DateTime asOf,
  required Map<String, Object?> data,
}) async {
  final at = DateTime.fromMillisecondsSinceEpoch(
    asOf.millisecondsSinceEpoch,
    isUtc: true,
  ).toIso8601String();
  final payload = {...data, 'kind': kind, 'scope': scope, 'asOf': at};
  return {
    'kind': kind,
    'scope': scope,
    'asOf': at,
    'payload': payload,
    'signature': await signer.sign(payload),
  };
}

/// [ManageApi] over a cloud [ApiTransport]. Holds the device credentials and
/// the session; [credentials] is updated by [pair] and [login].
class CloudManageClient implements ManageApi {
  CloudManageClient({
    required this.transport,
    required this.headers,
    this.credentials = const ApiCredentials(),
  });

  final ApiTransport transport;
  final ApiHeaderBuilder headers;
  ApiCredentials credentials;

  Map<String, Object?> _map(ApiResponse r) {
    final j = r.json;
    if (j is Map) return j.cast<String, Object?>();
    throw ApiError(
      kind: ApiErrorKind.unknown,
      code: 'invalid_response',
      status: r.status,
    );
  }

  @override
  Future<AdminPairResult> pair({
    required String code,
    required String deviceId,
    required String deviceName,
    required String appVersion,
    String? devicePublicKey,
    String? bindProof,
  }) async {
    final r = await transport.send(
      ApiRequest(
        'POST',
        ManageRoutes.pair,
        headers: headers.anonymous(),
        body: {
          'code': PairingOffer.normalizeCode(code),
          'deviceId': deviceId,
          'deviceName': deviceName,
          'appVersion': appVersion,
          // S3: the phone's Ed25519 public key (always, v2) and, for a QR v2
          // pairing only, the HMAC proof of the desktop's `bind` secret.
          'devicePublicKey': ?devicePublicKey,
          'bindProof': ?bindProof,
        },
      ),
    );
    final m = _map(r);
    final key = m['desktopSigningKey'];
    if (key is! String)
      throw ApiError(
        kind: ApiErrorKind.unknown,
        code: 'signing_key_missing',
        status: r.status,
      );
    final res = AdminPairResult(
      deviceToken: '${m['deviceToken']}',
      deviceId: '${m['deviceId'] ?? deviceId}',
      desktopSigningKey: key,
      user: m['user'] is Map
          ? mobileUserFromJson((m['user'] as Map).cast())
          : null,
      company: CompanyInfo.fromJson((m['company'] as Map? ?? const {}).cast()),
    );
    credentials = ApiCredentials(
      deviceId: res.deviceId,
      deviceToken: res.deviceToken,
    );
    return res;
  }

  @override
  Future<Session> login({
    required String username,
    required String password,
    String? totp,
  }) async {
    final r = await transport.send(
      ApiRequest(
        'POST',
        ManageRoutes.login,
        headers: headers.build(credentials, session: false),
        body: {
          'username': username,
          'password': normalizeCredential(password),
          if (totp != null) 'totp': totp,
        },
      ),
    );
    final m = _map(r);
    final s = Session(
      token: '${m['sessionToken']}',
      expiresAt: DateTime.parse('${m['expiresAt']}'),
      user: mobileUserFromJson((m['user'] as Map).cast()),
      serverTime: _ms(m['serverTime']),
    );
    credentials = credentials.copyWith(sessionToken: s.token);
    return s;
  }

  Future<void> logout() async {
    try {
      await transport.send(
        ApiRequest(
          'POST',
          ManageRoutes.logout,
          headers: headers.build(credentials),
        ),
      );
    } finally {
      credentials = credentials.signedOut();
    }
  }

  Future<void> unpair() async {
    await transport.send(
      ApiRequest(
        'POST',
        ManageRoutes.unpair,
        headers: headers.build(credentials, session: false),
      ),
    );
  }

  /// Raw `GET /manage/snapshots` (unverified; use [verifiedSnapshots]).
  Future<Map<String, Object?>> snapshotsEnvelope(
    List<String> kinds, {
    int? branchId,
  }) async {
    final r = await transport.send(
      ApiRequest(
        'GET',
        ManageRoutes.snapshots,
        headers: headers.build(credentials, json: false),
        query: {
          if (kinds.isNotEmpty) 'kinds': kinds.join(','),
          if (branchId != null) 'branch': '$branchId',
        },
      ),
    );
    return _map(r);
  }

  @override
  Future<List<SignedPayload>> snapshots(
    List<String> kinds, {
    int? branchId,
  }) async => [
    for (final i
        in (await snapshotsEnvelope(kinds, branchId: branchId))['items']
                as List? ??
            const [])
      SignedPayload.fromJson((i as Map).cast()),
  ];

  /// Fetches and verifies against the key pinned at pairing.
  Future<VerifiedSnapshots> verifiedSnapshots(
    PayloadVerifier verifier, {
    List<String> kinds = const [],
    int? branchId,
  }) async {
    final env = await snapshotsEnvelope(kinds, branchId: branchId);
    final ok = <SignedPayload>[];
    var bad = 0;
    for (final raw in env['items'] as List? ?? const []) {
      SignedPayload item;
      try {
        item = SignedPayload.fromJson((raw as Map).cast());
      } catch (_) {
        bad++;
        continue;
      }
      if (await verifySnapshot(item, verifier)) {
        ok.add(item);
      } else {
        bad++;
      }
    }
    return VerifiedSnapshots(
      items: ok,
      rejected: bad,
      desktopLastSeenAt: _ms((env['desktop'] as Map?)?['lastSeenAt']),
      serverTime: _ms(env['serverTime']),
    );
  }

  /// Daily history of one snapshot [kind] (`kpi.today`/`profit.today`) for one
  /// [branch] scope (`GET /manage/snapshots?history=1`): every stored day the
  /// cloud still has (≤ 35), oldest first, one entry per day, each still as
  /// the desktop signed it. Rows are unverified: check each with
  /// [verifySnapshot]. Does not touch [VerifiedSnapshots.find]. Against a
  /// cloud that predates `history`, the answer is just the latest row.
  ///
  /// Pass either [branch] (the `branch:N` scope) or [allBranches] `true` (the
  /// `all` scope, which the cloud gives only to users without a branch
  /// restriction; others get an empty list).
  Future<List<SnapshotDay>> snapshotHistory({
    required String kind,
    int? branch,
    bool allBranches = false,
  }) async {
    if (allBranches == (branch != null)) {
      throw ArgumentError('pass exactly one of branch or allBranches');
    }
    final r = await transport.send(
      ApiRequest(
        'GET',
        ManageRoutes.snapshots,
        headers: headers.build(credentials, json: false),
        query: {
          'history': '1',
          'kinds': kind,
          'branch': allBranches ? 'all' : '$branch',
        },
      ),
    );
    final env = _map(r);
    final scope = allBranches ? 'all' : SnapshotKinds.branchScope(branch!);
    final byDay = <String, SnapshotDay>{};
    for (final raw in env['items'] as List? ?? const []) {
      final SignedPayload item;
      try {
        item = SignedPayload.fromJson((raw as Map).cast());
      } catch (_) {
        continue;
      }
      if (item.kind != kind || item.scope != scope) continue;
      final day = SnapshotDay.dayOf(item);
      final prior = byDay[day];
      if (prior == null || item.asOf.isAfter(prior.snapshot.asOf)) {
        byDay[day] = SnapshotDay(day: day, snapshot: item);
      }
    }
    return byDay.values.toList()
      ..sort((a, b) => a.snapshot.asOf.compareTo(b.snapshot.asOf));
  }

  /// The caller's own command history, newest first (`GET /manage/commands`),
  /// at most [limit] rows (the cloud caps it at 50); [before] is the
  /// `createdAt` of the last row of the previous page ([CommandHistoryPage.nextBefore]).
  ///
  /// A cloud that predates this route answers 404, which surfaces as an
  /// [ApiError] of kind [ApiErrorKind.notFound]: the phone catches it and
  /// falls back to its local pending commands. Unreadable rows are skipped
  /// (counted in [CommandHistoryPage.skipped]); a reply without a `commands`
  /// list is an `invalid_response` [ApiError].
  Future<CommandHistoryPage> commandHistory({
    int limit = 50,
    DateTime? before,
  }) async {
    final r = await transport.send(
      ApiRequest(
        'GET',
        ManageRoutes.commandHistory,
        headers: headers.build(credentials, json: false),
        query: {
          'limit': '$limit',
          if (before != null) 'before': '${before.millisecondsSinceEpoch}',
        },
      ),
    );
    final m = _map(r);
    final list = m['commands'];
    if (list is! List) {
      throw ApiError(
        kind: ApiErrorKind.unknown,
        code: 'invalid_response',
        status: r.status,
      );
    }
    final items = <CommandHistoryEntry>[];
    var skipped = 0;
    for (final raw in list) {
      final e = CommandHistoryEntry.tryParse(raw);
      e == null ? skipped++ : items.add(e);
    }
    return CommandHistoryPage(
      items: items,
      hasMore: m['hasMore'] == true,
      skipped: skipped,
      serverTime: _ms(m['serverTime']),
    );
  }

  static Never _later(String what) => throw ApiError(
    kind: ApiErrorKind.notFound,
    code: 'not_available_in_m1',
    message: what,
  );

  @override
  Future<String> stepUp({String? password, String? totp}) async =>
      _later('step-up (M-3)');
  @override
  Future<RemoteResult> submitQuery(QueryRequest q) async =>
      _later('queries (M-2)');
  @override
  Future<RemoteResult> pollQuery(
    String queryId, {
    Duration wait = const Duration(seconds: 20),
  }) async => _later('queries (M-2)');
  RemoteResult _remoteResult(ApiResponse response) {
    final m = _map(response);
    final signed = m['payload'] is Map && m['asOf'] is String
        ? SignedPayload.fromJson({
            'kind': m['kind'],
            'scope': m['scope'],
            'asOf': m['asOf'],
            'payload': m['payload'],
            'signature': m['signature'],
          })
        : null;
    return RemoteResult(
      status: parseRemoteStatus(m['status']),
      result: m['result'] is Map
          ? (m['result'] as Map).cast<String, Object?>()
          : null,
      signed: signed,
      reason: m['reason']?.toString(),
      serverTime: _ms(m['serverTime']),
      expiresAt: DateTime.tryParse('${m['expiresAt'] ?? ''}'),
    );
  }

  /// Sends a device-signed command (POST /manage/commands {envelope, sig},
  /// admin_security_plan §5.2). The cloud only relays it; the desktop is the
  /// judge. Retrying the same [command] is idempotent (same bytes, same id).
  /// Throws [ArgumentError] for a malformed envelope or a financial type
  /// (not available in this client surface).
  Future<RemoteResult> submitSignedCommand(SignedCommand command) async {
    final CommandEnvelope env;
    try {
      env = CommandEnvelope.fromJson(command.envelope);
    } on FormatException catch (e) {
      throw ArgumentError('malformed command envelope: ${e.message}');
    }
    if (CommandTypes.needsStepUp(env.type)) {
      throw ArgumentError(
        'financial commands are not available in this client surface',
      );
    }
    final r = await transport.send(
      ApiRequest(
        'POST',
        ManageRoutes.commands,
        headers: headers.build(credentials, idempotencyKey: env.id),
        body: command.toJson(),
      ),
    );
    return _remoteResult(r);
  }

  /// Cancels a still-queued command of this device/user
  /// (POST /manage/commands/<id>/cancel). The answer is the command state
  /// (expired with reason cancelled). A command the desktop already took
  /// fails with a 409 command_not_cancellable [ApiError].
  Future<RemoteResult> cancelCommand(String commandId) async {
    final r = await transport.send(
      ApiRequest(
        'POST',
        ManageRoutes.commandCancel(commandId),
        headers: headers.build(credentials, json: false),
      ),
    );
    return _remoteResult(r);
  }

  /// Legacy unsigned v1 body. Since S4 the cloud refuses it with
  /// unsigned_command; use [submitSignedCommand].
  @override
  Future<RemoteResult> submitCommand(
    CommandRequest c, {
    String? stepUpToken,
  }) async {
    if (CommandTypes.needsStepUp(c.type)) {
      throw ArgumentError(
        'financial commands are not available in this client surface',
      );
    }
    final r = await transport.send(
      ApiRequest(
        'POST',
        ManageRoutes.commands,
        headers: headers.build(credentials, idempotencyKey: c.commandId),
        body: c.toJson(),
      ),
    );
    return _remoteResult(r);
  }

  @override
  Future<RemoteResult> pollCommand(
    String commandId, {
    Duration wait = const Duration(seconds: 20),
  }) async {
    final r = await transport.send(
      ApiRequest(
        'GET',
        ManageRoutes.command(commandId),
        headers: headers.build(credentials, json: false),
        query: {'waitMs': '${wait.inMilliseconds}'},
      ),
    );
    return _remoteResult(r);
  }
}
