// BLK-1 (م-4): what a failed outbox replay means when the main answers 409, or
// when the failure text speaks of a duplicate.
//
// The worker used to fold every 409 into "synced" unless its reason was on a
// list. A refused stock transfer and a refused shift close were not on it: the
// device showed them as delivered. The rule is now the other way round: a 409 is
// a REFUSAL unless its body says otherwise.
import 'dart:convert';

enum OutboxConflict {
  /// The main already holds this very operation: nothing is left to send.
  alreadyOnHost,

  /// The document it hangs on has not reached the main yet (`retry: true`).
  waitsForParent,

  /// The main takes it only from an upgraded device (426). Nothing is wrong with
  /// the row: it is kept as it is, and sent again after the upgrade.
  waitsForUpgrade,

  /// The main said no. Sending it again gets the same answer.
  refused,
}

final RegExp _serverError =
    RegExp(r'Server error(?: after \d+ attempts)? \((\d{3})\): ([\s\S]*)');

/// 409 codes that name the very state the operation asked for.
const _sameOutcome = {'already_reversed'};

/// `null` when [error] is not a conflict (its own branch decides).
OutboxConflict? outboxConflictOf(Object error) {
  final text = '$error';
  final match = _serverError.firstMatch(text);
  if (match == null) {
    // Not an HTTP answer: the wording of a unique index, or of an old client.
    return const ['409', 'Conflict', 'UNIQUE constraint', 'duplicate', 'already exists']
            .any(text.contains)
        ? OutboxConflict.alreadyOnHost
        : null;
  }
  if (match.group(1) == '426') return OutboxConflict.waitsForUpgrade;
  if (match.group(1) != '409') return null;
  final body = _json(match.group(2)!);
  if (body == null) {
    return const ['UNIQUE constraint', 'duplicate', 'already exists']
            .any(match.group(2)!.contains)
        ? OutboxConflict.alreadyOnHost
        : OutboxConflict.refused;
  }
  if (body['retry'] == true) return OutboxConflict.waitsForParent;
  if (body['duplicate'] == true ||
      body['dedup'] == true ||
      _sameOutcome.contains(body['code'])) {
    return OutboxConflict.alreadyOnHost;
  }
  return OutboxConflict.refused;
}

/// The main answered 5xx: it failed, and said nothing about the operation. A
/// 5xx that names its failure (a `code` other than `internal_error`) did say
/// something, so it counts as an attempt (ن4).
bool isServerFault(Object error) {
  final match = _serverError.firstMatch('$error');
  if (match == null || !match.group(1)!.startsWith('5')) return false;
  final code = _json(match.group(2)!)?['code'];
  return code is! String || code.isEmpty || code == 'internal_error';
}

Map<String, dynamic>? _json(String body) {
  try {
    final decoded = jsonDecode(body);
    return decoded is Map<String, dynamic> ? decoded : null;
  } on FormatException {
    return null;
  }
}
