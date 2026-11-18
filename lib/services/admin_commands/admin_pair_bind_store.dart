import 'dart:convert';

import 'package:picpos_api_client/picpos_api_client.dart';

/// A pairing secret the desktop issued with an Admin QR (v2) and still waits
/// for a phone to prove knowledge of.
class PendingBind {
  const PendingBind({
    required this.code,
    required this.bind,
    required this.userGlobalId,
    required this.createdAt,
  });

  /// The cloud pairing code the QR carried (an input of the `bindProof` HMAC).
  final String code;

  /// 32 random bytes, unpadded base64url. Never sent to the cloud.
  final String bind;

  /// The user the code was issued for (the authority for the device's user,
  /// not the cloud's list).
  final String userGlobalId;

  /// Epoch milliseconds.
  final int createdAt;

  Map<String, Object?> toJson() => {
    'code': code,
    'bind': bind,
    'userGlobalId': userGlobalId,
    'createdAt': createdAt,
  };
}

/// Pairing secrets of issued Admin QRs, kept in the desktop's secure storage
/// (admin_security_plan §5.1.1): a record lives until its phone is verified
/// or 24 hours pass. The bind is the one thing a compromised cloud never sees.
class AdminPairBindStore {
  AdminPairBindStore({
    required this.readSecret,
    required this.writeSecret,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const storageKey = 'admin_pair_binds';
  static const ttl = Duration(hours: 24);

  final Future<String?> Function(String key) readSecret;
  final Future<void> Function(String key, String value) writeSecret;
  final DateTime Function() _now;

  // The store is one JSON block: read-modify-write steps run one at a time
  // inside this process so concurrent issue/consume/reconcile cannot drop a
  // record (review M12). Static: every store instance shares the same block.
  static Future<void> _chain = Future.value();

  static Future<T> _serial<T>(Future<T> Function() step) {
    final next = _chain.then((_) => step());
    _chain = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  /// Creates and stores a fresh bind for [code]; returns it for the QR.
  Future<String> issue({
    required String code,
    required String userGlobalId,
  }) => _serial(() async {
    final bind = newPairingBind();
    final records = await _pending();
    await _save([
      ...records.where((r) => r.code != code),
      PendingBind(
        code: code,
        bind: bind,
        userGlobalId: userGlobalId,
        createdAt: _now().millisecondsSinceEpoch,
      ),
    ]);
    return bind;
  });

  /// Unexpired records (expired ones are dropped from storage).
  Future<List<PendingBind>> pending() => _serial(_pending);

  Future<List<PendingBind>> _pending() async {
    final raw = await readSecret(storageKey);
    final all = <PendingBind>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is! Map) continue;
            final code = item['code'];
            final bind = item['bind'];
            final user = item['userGlobalId'];
            final at = item['createdAt'];
            if (code is String && bind is String && user is String && at is int) {
              all.add(
                PendingBind(code: code, bind: bind, userGlobalId: user, createdAt: at),
              );
            }
          }
        }
      } on FormatException {
        // Unreadable store = no pending binds: nothing can be verified from it.
      }
    }
    final cutoff = _now().subtract(ttl).millisecondsSinceEpoch;
    final live = [for (final r in all) if (r.createdAt > cutoff) r];
    if (live.length != all.length) await _save(live);
    return live;
  }

  /// Removes the record issued for [code] (its phone was verified).
  Future<void> consume(String code) => _serial(() async {
    final records = await _pending();
    await _save([for (final r in records) if (r.code != code) r]);
  });

  Future<void> clear() => _serial(() => _save(const []));

  Future<void> _save(List<PendingBind> records) => writeSecret(
    storageKey,
    jsonEncode([for (final r in records) r.toJson()]),
  );
}
